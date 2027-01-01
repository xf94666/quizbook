import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

/// 图片导入质量档位。默认压缩，日查看足够了，也省空间。
enum ImageImportQuality {
  compress,
  original;

  String get label => switch (this) {
    ImageImportQuality.compress => '压缩',
    ImageImportQuality.original => '原图',
  };

  String get detail => switch (this) {
    ImageImportQuality.compress =>
      '长边压到 ${ImageProcessor.maxEdge}，JPEG 质量 ${ImageProcessor.jpegQuality}',
    ImageImportQuality.original => '保留原始画质与体积',
  };

  String get storageValue => switch (this) {
    ImageImportQuality.compress => 'compress',
    ImageImportQuality.original => 'original',
  };

  static ImageImportQuality parse(String? value) =>
      value == 'original' ? ImageImportQuality.original : ImageImportQuality.compress;

  static ImageImportQuality fromStorage(String? value) =>
      value == 'original' ? ImageImportQuality.original : ImageImportQuality.compress;
}

/// 压缩结果：临时文件路径 + 实际字节数 + 输出扩展名。
class ProcessedImage {
  const ProcessedImage({
    required this.path,
    required this.bytes,
    required this.ext,
  });

  final String path;
  final int bytes;
  final String ext;

  int get kb => (bytes / 1024).round();
}

/// 图片压缩。两端（Android / Windows）走同一套 Dart 实现，行为一致、可单测。
///
/// 规则：
/// - 只处理 jpg / jpeg / png / webp / bmp；
/// - 原图小于 200 KB 不动（再压也没意义，还可能变糊）；
/// - 长边超过 1600 才缩放，等比；
/// - 有 alpha 通道保留 PNG，否则重编码 JPEG 80；
/// - 压完比原图还大就放弃压缩，保留原图。
class ImageProcessor {
  ImageProcessor({this.temporaryRoot});

  static const int maxEdge = 1600;
  static const int jpegQuality = 80;
  static const int skipBelowBytes = 200 * 1024;

  static const Set<String> supportedExtensions = {
    '.jpg',
    '.jpeg',
    '.png',
    '.webp',
    '.bmp',
  };

  /// 仅测试用：指定临时目录。
  final String? temporaryRoot;

  static bool canProcess(String path) =>
      supportedExtensions.contains(p.extension(path).toLowerCase());

  /// 压缩到临时文件。返回 null = 不需要或不能压缩，调用方按原图导入。
  Future<ProcessedImage?> compress(
    String sourcePath, {
    int edge = maxEdge,
    int quality = jpegQuality,
  }) async {
    if (!canProcess(sourcePath)) return null;
    final source = File(sourcePath);
    if (!await source.exists()) return null;
    final originalBytes = await source.length();
    if (originalBytes <= skipBelowBytes) return null;

    final input = await source.readAsBytes();
    final result = await compute(
      _compressTask,
      _CompressTask(bytes: input, edge: edge, quality: quality),
    );
    if (result == null) return null;
    if (result.bytes.length >= originalBytes) return null;

    final dir = Directory(
      p.join(temporaryRoot ?? (await getTemporaryDirectory()).path,
          'slipbook_image_in'),
    );
    if (!await dir.exists()) await dir.create(recursive: true);
    final file = File(p.join(dir.path, '${const Uuid().v4()}${result.ext}'));
    await file.writeAsBytes(result.bytes, flush: true);
    return ProcessedImage(
      path: file.path,
      bytes: result.bytes.length,
      ext: result.ext,
    );
  }

  /// 删除临时文件（压缩产物导入后调用）。
  static Future<void> cleanup(Iterable<String> paths) async {
    for (final path in paths) {
      try {
        final file = File(path);
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
  }
}

class _CompressTask {
  const _CompressTask({
    required this.bytes,
    required this.edge,
    required this.quality,
  });

  final Uint8List bytes;
  final int edge;
  final int quality;
}

class _CompressResult {
  const _CompressResult({required this.bytes, required this.ext});

  final Uint8List bytes;
  final String ext;
}

_CompressResult? _compressTask(_CompressTask task) {
  final decoded = img.decodeImage(task.bytes);
  if (decoded == null) return null;
  final target = _resize(decoded, task.edge);
  if (decoded.numChannels == 4) {
    final png = Uint8List.fromList(img.encodePng(target, level: 6));
    if (png.length < task.bytes.length) {
      return _CompressResult(bytes: png, ext: '.png');
    }
    // 透明图 PNG 压不动（随机噪声、贴纸素材等），铺白底转 JPEG，保证「默认压缩」真能压下来。
    return _CompressResult(
      bytes: _encodeFlattenedJpeg(target, task.quality),
      ext: '.jpg',
    );
  }
  return _CompressResult(
    bytes: Uint8List.fromList(img.encodeJpg(target, quality: task.quality)),
    ext: '.jpg',
  );
}

img.Image _resize(img.Image source, int edge) {
  final longest = source.width > source.height ? source.width : source.height;
  if (longest <= edge) return source;
  final scale = edge / longest;
  final width = (source.width * scale).round().clamp(1, edge);
  final height = (source.height * scale).round().clamp(1, edge);
  return img.copyResize(
    source,
    width: width,
    height: height,
    interpolation: img.Interpolation.average,
  );
}

Uint8List _encodeFlattenedJpeg(img.Image source, int quality) {
  final flat = img.Image(width: source.width, height: source.height);
  for (final pixel in source) {
    final alpha = pixel.a / 255;
    final rest = 255 * (1 - alpha);
    flat.setPixelRgb(
      pixel.x,
      pixel.y,
      (pixel.r * alpha + rest).round(),
      (pixel.g * alpha + rest).round(),
      (pixel.b * alpha + rest).round(),
    );
  }
  return Uint8List.fromList(img.encodeJpg(flat, quality: quality));
}