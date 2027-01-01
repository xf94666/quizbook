import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../data/models/library_file.dart';
import '../data/models/picked_image.dart';
import '../data/repositories/file_repository.dart';
import '../data/storage/file_store.dart';
import '../data/storage/image_processor.dart';

class FilesController extends ChangeNotifier {
  FilesController(this._repository, {FileStore? store, ImageProcessor? images})
    : _store = store ?? FileStore.instance,
      _images = images ?? ImageProcessor();

  FilesController.empty()
    : _repository = _EmptyFileRepository(),
      _store = FileStore.instance,
      _images = ImageProcessor();

  final FileRepository _repository;
  final FileStore _store;
  final ImageProcessor _images;

  /// 上一次批量导入的压缩统计，供界面提示（null = 没有发生压缩）。
  ImportSummary? _lastSummary;
  ImportSummary? get lastSummary => _lastSummary;

  List<LibraryFile> _files = const [];
  bool _loading = true;
  String? _error;

  List<LibraryFile> get files => List.unmodifiable(_files);
  bool get loading => _loading;
  String? get error => _error;

  Future<void> load() async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _files = await _repository.listFiles();
    } catch (error) {
      _error = '$error';
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<List<LibraryFile>> importPaths(
    List<String> paths, {
    String category = '',
    ImageImportQuality imageQuality = ImageImportQuality.compress,
  }) {
    return importPickedImages(
      [
        for (final path in paths)
          PickedImage(
            path: path,
            original: imageQuality == ImageImportQuality.original,
          ),
      ],
      category: category,
    );
  }

  /// 按每张图片自己的「原图/压缩」选择导入（B7：逐张覆盖全局默认）。
  Future<List<LibraryFile>> importPickedImages(
    List<PickedImage> picks, {
    String category = '',
  }) async {
    final imported = <LibraryFile>[];
    final temporary = <String>[];
    var compressed = 0;
    var originalBytes = 0;
    var storedBytes = 0;
    for (final pick in picks) {
      final path = pick.path;
      try {
        final source = File(path);
        if (!await source.exists()) continue;
        final id = const Uuid().v4();
        var effectivePath = path;
        if (!pick.original) {
          final processed = await _images.compress(path);
          if (processed != null) {
            effectivePath = processed.path;
            temporary.add(processed.path);
            compressed += 1;
            originalBytes += await source.length();
            storedBytes += processed.bytes;
          }
        }
        final storedName = await _store.copyIn(effectivePath, id: id);
        final stored = await _store.fileFor(storedName);
        final name = p.basenameWithoutExtension(path);
        final now = DateTime.now();
        final file = LibraryFile(
          id: id,
          name: name,
          category: category,
          ext: p.extension(effectivePath).toLowerCase(),
          size: await stored.length(),
          storedName: storedName,
          tags: const [],
          note: '',
          createdAt: now,
          updatedAt: now,
        );
        await _repository.saveFile(file);
        imported.add(file);
      } catch (_) {}
    }
    await ImageProcessor.cleanup(temporary);
    _lastSummary = compressed == 0
        ? null
        : ImportSummary(
            compressed: compressed,
            originalBytes: originalBytes,
            storedBytes: storedBytes,
          );
    await load();
    return imported;
  }

  Future<void> delete(LibraryFile file) async {
    await _repository.deleteFile(file.id);
    await _store.delete(file.storedName);
    await load();
  }

  Future<void> open(LibraryFile file) async {
    final path = await _store.fileFor(file.storedName);
    if (!await path.exists()) {
      throw Exception('原件不存在，可能已被清理');
    }
    final result = await OpenFilex.open(path.path);
    if (result.type != ResultType.done) {
      throw Exception(result.message.isEmpty ? '没有能打开这种文件的应用' : result.message);
    }
  }

  /// 按资料 id 找到本机原件，供 Markdown 的 `slipbook-file://` 图片引用使用。
  Future<File?> localFile(String id) async {
    LibraryFile? match;
    for (final file in _files) {
      if (file.id == id) {
        match = file;
        break;
      }
    }
    if (match == null) {
      try {
        match = await _repository.getFile(id);
      } catch (_) {
        return null;
      }
    }
    if (match == null) return null;
    try {
      final path = await _store.fileFor(match.storedName);
      return await path.exists() ? path : null;
    } catch (_) {
      return null;
    }
  }

  int get totalSize => _files.fold(0, (sum, file) => sum + file.size);
}

/// 一次批量导入的压缩统计，用来在提示里告诉用户「刚才做了什么」。
class ImportSummary {
  const ImportSummary({
    required this.compressed,
    required this.originalBytes,
    required this.storedBytes,
  });

  final int compressed;
  final int originalBytes;
  final int storedBytes;

  String get label {
    final saved = originalBytes - storedBytes;
    final savedText = saved <= 0
        ? ''
        : '，省了 ${_size(saved)}';
    return '已按压缩导入 $compressed 张（长边 ${ImageProcessor.maxEdge}，'
        '${_size(originalBytes)} → ${_size(storedBytes)}$savedText）';
  }

  static String _size(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
    }
    return '${(bytes / 1024).round()} KB';
  }
}

class _EmptyFileRepository implements FileRepository {
  @override
  Future<void> deleteFile(String id) async {}

  @override
  Future<LibraryFile?> getFile(String id) async => null;

  @override
  Future<List<LibraryFile>> listFiles() async => const [];

  @override
  Future<void> saveFile(LibraryFile file) async {}
}
