import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:slipbook/features/editor/photo_preview_page.dart';

import 'photo_picker_test_helpers.dart';

Finder _pageViewer() => find.byKey(const Key('photo-preview-pager'));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PhotoPreviewPage 浏览与缩放', () {
    testWidgets('左右滑动切换图片，顶部序号与当前图片同步', (tester) async {
      final assets = [
        fakeAsset('wide', width: 1600, height: 400),
        fakeAsset('tall', width: 400, height: 1600),
        fakeAsset('square', width: 800, height: 800),
      ];
      await pumpPreview(
        tester,
        assets: assets,
        initialIndex: 1,
        size: const Size(360, 640),
      );

      expect(find.text('2/3'), findsOneWidget);
      expect(find.byKey(const ValueKey('photo-preview-image-tall')), findsOneWidget);
      expect(
        tester.widget<Image>(find.byKey(const ValueKey('photo-preview-image-tall'))).fit,
        BoxFit.contain,
      );

      await tester.fling(_pageViewer(), const Offset(-300, 0), 1000);
      await pumpFrames(tester);
      expect(find.text('3/3'), findsOneWidget);
      expect(find.byKey(const ValueKey('photo-preview-image-square')), findsOneWidget);

      await tester.fling(_pageViewer(), const Offset(300, 0), 1000);
      await pumpFrames(tester);
      expect(find.text('2/3'), findsOneWidget);
      await tester.fling(_pageViewer(), const Offset(300, 0), 1000);
      await pumpFrames(tester);
      expect(find.text('1/3'), findsOneWidget);
      expect(find.byKey(const ValueKey('photo-preview-image-wide')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('双指放大后锁定翻页，缩回 1 倍后恢复左右滑', (tester) async {
      final assets = [
        fakeAsset('wide', width: 1600, height: 400),
        fakeAsset('tall', width: 400, height: 1600),
      ];
      await pumpPreview(
        tester,
        assets: assets,
        initialIndex: 0,
        size: const Size(390, 844),
      );

      final center = tester.getCenter(_pageViewer());
      Future<void> pinch(Offset from, Offset to) async {
        final g1 = await tester.createGesture(pointer: 11);
        final g2 = await tester.createGesture(pointer: 12);
        await g1.down(center - from);
        await g2.down(center + from);
        await tester.pump(const Duration(milliseconds: 16));
        await g1.moveTo(center - to);
        await g2.moveTo(center + to);
        await tester.pump(const Duration(milliseconds: 16));
        await g1.up();
        await g2.up();
        await tester.pump(const Duration(milliseconds: 16));
      }

      // 双指分开 → 放大。
      await pinch(const Offset(20, 0), const Offset(100, 0));
      await tester.pump();
      final viewer = tester.widget<InteractiveViewer>(
        find.byKey(const ValueKey('photo-preview-viewer-wide')),
      );
      final scale = viewer.transformationController!.value.getMaxScaleOnAxis();
      expect(scale, greaterThan(1.05), reason: '双指张开应放大图片');
      expect(
        tester.widget<PageView>(_pageViewer()).physics,
        isA<NeverScrollableScrollPhysics>(),
        reason: '放大后横向拖动应平移图片而不是翻页',
      );

      // 双指捏合 → 缩回 1 倍，恢复翻页。
      await pinch(const Offset(100, 0), const Offset(8, 0));
      await tester.pump();
      expect(
        viewer.transformationController!.value.getMaxScaleOnAxis(),
        closeTo(1.0, 0.05),
      );
      expect(
        tester.widget<PageView>(_pageViewer()).physics,
        isA<PageScrollPhysics>(),
      );

      await tester.fling(_pageViewer(), const Offset(-300, 0), 1000);
      await pumpFrames(tester);
      expect(find.text('2/2'), findsOneWidget);
    });

    testWidgets('预览图片加载失败时显示不可读提示，不崩溃', (tester) async {
      final assets = [
        fakeAsset('nullPreview', previewNull: true),
        fakeAsset('throwPreview', previewThrows: true),
      ];
      await pumpPreview(tester, assets: assets);

      expect(find.text('无法读取这张图片'), findsOneWidget);
      expect(find.textContaining('系统相册索引'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.fling(_pageViewer(), const Offset(-300, 0), 1000);
      await pumpFrames(tester);
      expect(find.text('2/2'), findsOneWidget);
      // PageView 会缓存相邻页，两页的不可读提示可能同时挂在树上。
      expect(find.text('无法读取这张图片'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('没有图片时给出空态文案', (tester) async {
      await pumpPreview(tester, assets: const []);
      expect(find.text('没有可预览的图片'), findsOneWidget);
    });

    for (final size in const [Size(360, 640), Size(820, 1180)]) {
      testWidgets('宽图/长图在 ${size.width.toInt()}x${size.height.toInt()} 下都能完整显示', (tester) async {
        final assets = [
          fakeAsset('wide', width: 2400, height: 600),
          fakeAsset('tall', width: 600, height: 2400),
        ];
        await pumpPreview(tester, assets: assets, initialIndex: 0, size: size);
        expect(tester.takeException(), isNull);
        expect(
          tester.widget<Image>(find.byKey(const ValueKey('photo-preview-image-wide'))).fit,
          BoxFit.contain,
        );
        await tester.fling(_pageViewer(), const Offset(-300, 0), 1000);
        await pumpFrames(tester);
        expect(
          tester.widget<Image>(find.byKey(const ValueKey('photo-preview-image-tall'))).fit,
          BoxFit.contain,
        );
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('预览与选图网格双向同步', () {
    testWidgets('预览里选择/取消会立即反映到网格序号和添加按钮', (tester) async {
      final a = fakeAsset('a', width: 800, height: 400);
      final b = fakeAsset('b', width: 400, height: 800);
      final library = FakePhotoLibrary(
        albums: [
          FakeAlbum(id: 'all', name: 'Recent', isAll: true, assets: [a, b]),
        ],
      );
      await openPicker(tester, library: library);

      // 网格里先选中 a。
      await tester.tap(find.byKey(const ValueKey('photo-select-a')));
      await tester.pump();
      expect(find.text('添加（1）'), findsOneWidget);

      // 点 b 进预览：b 未选中，按钮显示「选择」，顶部显示已选 1。
      await tester.tap(find.byKey(const ValueKey('photo-tile-b')));
      await pumpFrames(tester);
      expect(find.text('2/2'), findsOneWidget);
      expect(find.text('已选 1'), findsOneWidget);
      expect(find.text('选择'), findsOneWidget);

      await tester.tap(find.byKey(const Key('photo-preview-toggle')));
      await tester.pump();
      expect(find.text('取消选择'), findsOneWidget);
      expect(find.text('已选 2'), findsOneWidget);

      await tester.tap(find.byKey(const Key('photo-preview-back')));
      await pumpFrames(tester);
      expect(find.text('添加（2）'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);

      // 再进 a 的预览：显示「取消选择」，取消后回到网格只剩 b（序号 1）。
      await tester.tap(find.byKey(const ValueKey('photo-tile-a')));
      await pumpFrames(tester);
      expect(find.text('1/2'), findsOneWidget);
      expect(find.text('取消选择'), findsOneWidget);
      await tester.tap(find.byKey(const Key('photo-preview-toggle')));
      await tester.pump();
      expect(find.text('选择'), findsOneWidget);
      expect(find.text('已选 1'), findsOneWidget);

      await tester.tap(find.byKey(const Key('photo-preview-back')));
      await pumpFrames(tester);
      expect(find.text('添加（1）'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('2'), findsNothing);
    });

    testWidgets('预览里选择超过上限时提示且不改变选中状态', (tester) async {
      final a = fakeAsset('a');
      final b = fakeAsset('b');
      final selection = PhotoSelection(limit: 1);
      addTearDown(selection.dispose);
      expect(selection.toggle(a), isTrue);

      await pumpPreview(
        tester,
        assets: [a, b],
        initialIndex: 1,
        selection: selection,
      );

      expect(find.text('2/2'), findsOneWidget);
      expect(find.text('已选 1'), findsOneWidget);
      expect(find.text('选择'), findsOneWidget);

      await tester.tap(find.byKey(const Key('photo-preview-toggle')));
      await pumpFrames(tester, frames: 4);
      expect(find.text('最多只能选 1 张'), findsOneWidget);
      expect(find.text('选择'), findsOneWidget);
      expect(selection.contains('b'), isFalse);
      expect(selection.contains('a'), isTrue);

      // 滑回已选的 a，按钮变成「取消选择」。
      await tester.fling(_pageViewer(), const Offset(300, 0), 1000);
      await pumpFrames(tester);
      expect(find.text('1/2'), findsOneWidget);
      expect(find.text('取消选择'), findsOneWidget);
    });
  });
}
