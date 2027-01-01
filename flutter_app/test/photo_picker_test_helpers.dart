import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:slipbook/core/theme/app_theme.dart';
import 'package:slipbook/data/models/picked_image.dart';
import 'package:slipbook/features/editor/photo_picker_page.dart';
import 'package:slipbook/features/editor/photo_preview_page.dart';

final Map<String, Uint8List> _pngCache = <String, Uint8List>{};

/// 生成一张真实可解码的 PNG（尺寸按原图比例缩到最长边 24px，测试跑得快）。
Uint8List pngBytes({
  required int width,
  required int height,
  int seed = 0,
}) {
  final key = '$width-$height-$seed';
  return _pngCache.putIfAbsent(key, () {
    final longest = width > height ? width : height;
    final scale = longest > 24 ? 24 / longest : 1.0;
    final w = (width * scale).round().clamp(1, 24);
    final h = (height * scale).round().clamp(1, 24);
    final image = img.Image(width: w, height: h);
    final r = 60 + (seed * 53) % 160;
    final g = 80 + (seed * 97) % 140;
    final b = 100 + (seed * 31) % 130;
    for (final pixel in image) {
      pixel.setRgb(r, g, b);
    }
    return img.encodePng(image);
  });
}

/// 构造一张假图片；可配置宽高、路径，以及各类读取失败场景。
PickerAsset fakeAsset(
  String id, {
  int width = 300,
  int height = 300,
  String? path,
  bool unreadable = false,
  bool resolveThrows = false,
  bool previewNull = false,
  bool previewThrows = false,
  bool thumbnailNull = false,
  bool thumbnailThrows = false,
}) {
  final seed = id.codeUnits.fold<int>(0, (sum, code) => sum + code);
  return PickerAsset(
    id: id,
    title: '$id.jpg',
    width: width,
    height: height,
    loadThumbnail: (size) async {
      if (thumbnailThrows) throw StateError('thumbnail failed: $id');
      if (thumbnailNull) return null;
      return pngBytes(width: width, height: height, seed: seed);
    },
    loadPreview: (maxSide) async {
      if (previewThrows) throw StateError('preview failed: $id');
      if (previewNull) return null;
      return pngBytes(width: width, height: height, seed: seed);
    },
    resolvePath: () async {
      if (resolveThrows) throw StateError('resolve failed: $id');
      if (unreadable) return null;
      return path ?? '/fake/$id.jpg';
    },
  );
}

/// 一个可变的假相册：测试中改 [pages] 就能模拟「媒体库刷新后新图出现」。
class FakeAlbum {
  FakeAlbum({
    required this.id,
    required this.name,
    this.isAll = false,
    List<PickerAsset> assets = const <PickerAsset>[],
    List<List<PickerAsset>>? pages,
    this.failOnLoad = false,
  }) : pages = pages ?? <List<PickerAsset>>[List<PickerAsset>.of(assets)];

  final String id;
  final String name;
  final bool isAll;
  List<List<PickerAsset>> pages;
  bool failOnLoad;
  final List<int> requestedPages = <int>[];

  int get count => pages.fold<int>(0, (sum, page) => sum + page.length);

  PickerAlbum build() {
    return PickerAlbum(
      id: id,
      name: name,
      count: count,
      isAll: isAll,
      loadPage: (page, size) async {
        requestedPages.add(page);
        if (failOnLoad) throw StateError('load page failed: $id');
        if (page >= pages.length) return const <PickerAsset>[];
        return List<PickerAsset>.of(pages[page]);
      },
    );
  }
}

/// 假的选图数据源：记录各类调用次数，并可随时改返回值模拟状态变化。
class FakePhotoLibrary implements PhotoLibrary {
  FakePhotoLibrary({
    this.access = PhotoAccess.full,
    List<FakeAlbum>? albums,
    List<String> systemPickerPaths = const <String>[],
  })  : albums = albums ?? <FakeAlbum>[],
        _systemPickerPaths = List<String>.of(systemPickerPaths);

  PhotoAccess access;
  List<FakeAlbum> albums;
  List<String> _systemPickerPaths;
  bool throwOnLoadAlbums = false;
  bool throwOnSystemPicker = false;

  int requestCount = 0;
  int loadAlbumsCount = 0;
  int openSettingsCount = 0;
  int systemPickerCount = 0;

  set systemPickerPaths(List<String> paths) =>
      _systemPickerPaths = List<String>.of(paths);

  @override
  Future<PhotoAccess> requestAccess() async {
    requestCount += 1;
    return access;
  }

  @override
  Future<List<PickerAlbum>> loadAlbums() async {
    loadAlbumsCount += 1;
    if (throwOnLoadAlbums) throw StateError('media store unavailable');
    return [for (final album in albums) album.build()];
  }

  @override
  Future<void> openSettings() async {
    openSettingsCount += 1;
  }

  @override
  Future<List<String>> pickWithSystemFilePicker() async {
    systemPickerCount += 1;
    if (throwOnSystemPicker) throw StateError('system picker failed');
    return List<String>.of(_systemPickerPaths);
  }
}

/// 推进几帧，等页面里的 Future / 路由动画解码完成。
Future<void> pumpFrames(WidgetTester tester, {int frames = 10}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void useViewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

class PickerHarness {
  List<String>? result;
  List<bool>? originals;
  bool closed = false;
}

/// 从一个宿主页面打开 [PhotoPickerPage]，并记录它 pop 回来的路径结果。
Future<PickerHarness> openPicker(
  WidgetTester tester, {
  required PhotoLibrary library,
  int limit = 0,
  Size size = const Size(390, 844),
}) async {
  useViewport(tester, size);
  final harness = PickerHarness();
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              key: const Key('open-picker'),
              onPressed: () async {
                final picked = await Navigator.of(context).push<List<PickedImage>>(
                  MaterialPageRoute<List<PickedImage>>(
                    builder: (_) => PhotoPickerPage(limit: limit, library: library),
                  ),
                );
                harness.result = picked?.map((image) => image.path).toList();
                harness.originals = picked?.map((image) => image.original).toList();
                harness.closed = true;
              },
              child: const Text('打开选图'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const Key('open-picker')));
  await pumpFrames(tester);
  return harness;
}

Future<PhotoSelection> pumpPreview(
  WidgetTester tester, {
  required List<PickerAsset> assets,
  int initialIndex = 0,
  PhotoSelection? selection,
  Size size = const Size(390, 844),
}) async {
  useViewport(tester, size);
  final owned = selection ?? PhotoSelection();
  if (selection == null) addTearDown(owned.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      home: PhotoPreviewPage(
        assets: assets,
        initialIndex: initialIndex,
        selection: owned,
      ),
    ),
  );
  await pumpFrames(tester);
  return owned;
}
