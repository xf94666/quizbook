import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:slipbook/features/editor/photo_picker_page.dart';
import 'package:slipbook/features/editor/photo_preview_page.dart';

import 'photo_picker_test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PhotoPickerPage 相册列表与选择', () {
    testWidgets('列出多个相册（含空名相册显示「其他」），选择圈多选并遵守张数上限', (tester) async {
      final a1 = fakeAsset('a1', width: 400, height: 100);
      final a2 = fakeAsset('a2', width: 100, height: 400);
      final a3 = fakeAsset('a3');
      final s1 = fakeAsset('s1');
      final m1 = fakeAsset('m1');
      final b1 = fakeAsset('bili1', width: 1080, height: 2400);
      final b2 = fakeAsset('bili2', width: 2400, height: 1080);
      final library = FakePhotoLibrary(
        albums: [
          FakeAlbum(id: 'all', name: 'Recent', isAll: true, assets: [a1, a2, a3]),
          FakeAlbum(id: 'shots', name: 'Screenshots', assets: [s1]),
          FakeAlbum(id: 'misc', name: '   ', assets: [m1]),
          FakeAlbum(id: 'screenshot70', name: 'Screenshot_70', assets: [b1, b2]),
          FakeAlbum(id: 'empty', name: '空相册', assets: const []),
        ],
      );

      final harness = await openPicker(tester, library: library, limit: 2);

      expect(find.text('全部照片'), findsOneWidget);
      expect(find.text('共 3 张'), findsOneWidget);
      expect(find.byKey(const ValueKey('photo-tile-a1')), findsOneWidget);
      expect(find.byKey(const ValueKey('photo-tile-a2')), findsOneWidget);
      expect(find.byKey(const ValueKey('photo-tile-a3')), findsOneWidget);

      // 点选择圈：选中 a1、a2，序号依次为 1、2。
      await tester.tap(find.byKey(const ValueKey('photo-select-a1')));
      await tester.pump();
      expect(find.text('添加（1）'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('photo-select-a2')));
      await tester.pump();
      expect(find.text('添加（2）'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);

      // 达到上限后再点第三张：不选中，并给出可见提示。
      await tester.tap(find.byKey(const ValueKey('photo-select-a3')));
      await pumpFrames(tester, frames: 4);
      expect(find.text('添加（2）'), findsOneWidget);
      expect(find.text('最多只能选 2 张'), findsOneWidget);

      // 点缩略图本体进的是预览，而不是切换选中状态。
      await tester.tap(find.byKey(const ValueKey('photo-tile-a1')));
      await pumpFrames(tester);
      expect(find.byKey(const Key('photo-preview-pager')), findsOneWidget);
      expect(find.text('1/3'), findsOneWidget);
      expect(find.text('已选 2'), findsOneWidget);
      await tester.tap(find.byKey(const Key('photo-preview-back')));
      await pumpFrames(tester);
      expect(find.text('添加（2）'), findsOneWidget);

      // 相册弹层：列全部非空相册 + 数量，空目录名显示「其他」，并提供系统文件选择器兜底。
      await tester.tap(find.text('全部照片'));
      await pumpFrames(tester, frames: 6);
      expect(find.text('选择相册'), findsOneWidget);
      expect(find.text('共 4 个'), findsOneWidget);
      expect(find.text('Screenshots'), findsOneWidget);
      expect(find.text('其他'), findsOneWidget);
      expect(find.text('Screenshot_70'), findsOneWidget);
      expect(find.text('空相册'), findsNothing);
      expect(find.byKey(const Key('photo-albums-system-picker')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('photo-album-screenshot70')));
      await pumpFrames(tester);
      expect(find.text('Screenshot_70'), findsOneWidget);
      expect(find.text('共 2 张'), findsOneWidget);
      expect(find.byKey(const ValueKey('photo-tile-bili1')), findsOneWidget);
      expect(find.byKey(const ValueKey('photo-tile-bili2')), findsOneWidget);
      // 已选状态跨相册保留。
      expect(find.text('添加（2）'), findsOneWidget);
      expect(harness.closed, isFalse);
    });

    for (final size in const [Size(360, 640), Size(820, 1180)]) {
      testWidgets('不同宽高在 ${size.width.toInt()}x${size.height.toInt()} 屏幕上都能正常渲染并进入预览', (tester) async {
        final wide = fakeAsset('wide', width: 1600, height: 400);
        final tall = fakeAsset('tall', width: 400, height: 1600);
        final square = fakeAsset('square', width: 800, height: 800);
        final library = FakePhotoLibrary(
          albums: [
            FakeAlbum(id: 'all', name: 'Recent', isAll: true, assets: [wide, tall, square]),
          ],
        );

        await openPicker(tester, library: library, size: size);
        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('photo-tile-wide')), findsOneWidget);
        expect(find.byKey(const ValueKey('photo-tile-tall')), findsOneWidget);
        expect(find.byKey(const ValueKey('photo-tile-square')), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('photo-tile-tall')));
        await pumpFrames(tester);
        expect(find.text('2/3'), findsOneWidget);
        final image = tester.widget<Image>(
          find.byKey(const ValueKey('photo-preview-image-tall')),
        );
        expect(image.fit, BoxFit.contain);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('一张缩略图都读不出来时显示占位图，页面不崩且仍可进入预览看清晰提示', (tester) async {
      final broken = fakeAsset(
        'broken',
        thumbnailNull: true,
        previewNull: true,
      );
      final throwing = fakeAsset(
        'throwing',
        thumbnailThrows: true,
        previewThrows: true,
      );
      final library = FakePhotoLibrary(
        albums: [
          FakeAlbum(id: 'all', name: 'Recent', isAll: true, assets: [broken, throwing]),
        ],
      );

      await openPicker(tester, library: library);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('photo-tile-broken')), findsOneWidget);
      expect(find.byKey(const ValueKey('photo-tile-throwing')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('photo-tile-broken')));
      await pumpFrames(tester);
      expect(find.text('无法读取这张图片'), findsOneWidget);
      expect(find.textContaining('系统相册索引'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('B18 刷新 / 兜底入口 / 权限状态', () {
    testWidgets('手动刷新后新截图出现并提示；回到前台自动刷新但不弹刷新提示', (tester) async {
      final a1 = fakeAsset('a1');
      final a2 = fakeAsset('a2');
      final bili1 = fakeAsset('bili1', width: 1080, height: 2400);
      final bili2 = fakeAsset('bili2', width: 1080, height: 2400);
      final album = FakeAlbum(id: 'all', name: 'Recent', isAll: true, assets: [a1, a2]);
      final library = FakePhotoLibrary(albums: [album]);

      await openPicker(tester, library: library);
      expect(find.byKey(const ValueKey('photo-tile-bili1')), findsNothing);
      expect(library.loadAlbumsCount, 1);

      // 模拟媒体库收录了 Screenshot_70 里的新截图。
      album.pages = [
        [a1, a2, bili1],
      ];
      await tester.tap(find.byKey(const Key('photo-refresh')));
      await pumpFrames(tester);
      expect(library.loadAlbumsCount, 2);
      expect(find.byKey(const ValueKey('photo-tile-bili1')), findsOneWidget);
      expect(find.text('共 3 张'), findsOneWidget);
      expect(find.text('已刷新相册（当前 3 张）'), findsOneWidget);

      // 再从后台回到前台（例如去文件管理器看完回来）：自动再刷新一次。
      album.pages = [
        [a1, a2, bili1, bili2],
      ];
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await pumpFrames(tester);
      expect(library.loadAlbumsCount, 3);
      expect(find.byKey(const ValueKey('photo-tile-bili2')), findsOneWidget);
      expect(find.text('已刷新相册（当前 4 张）'), findsNothing);
    });

    testWidgets('刷新时保留当前选中的相册，不跳回「全部照片」', (tester) async {
      final b1 = fakeAsset('bili1');
      final b2 = fakeAsset('bili2');
      final shots = FakeAlbum(id: 'screenshot70', name: 'Screenshot_70', assets: [b1]);
      final library = FakePhotoLibrary(
        albums: [
          FakeAlbum(id: 'all', name: 'Recent', isAll: true, assets: [fakeAsset('a1')]),
          shots,
        ],
      );
      await openPicker(tester, library: library);

      await tester.tap(find.text('全部照片'));
      await pumpFrames(tester, frames: 6);
      await tester.tap(find.byKey(const ValueKey('photo-album-screenshot70')));
      await pumpFrames(tester);
      expect(find.text('Screenshot_70'), findsOneWidget);
      expect(find.byKey(const ValueKey('photo-tile-bili1')), findsOneWidget);

      shots.pages = [
        [b1, b2],
      ];
      await tester.tap(find.byKey(const Key('photo-refresh')));
      await pumpFrames(tester);
      expect(find.text('Screenshot_70'), findsOneWidget);
      expect(find.byKey(const ValueKey('photo-tile-bili1')), findsOneWidget);
      expect(find.byKey(const ValueKey('photo-tile-bili2')), findsOneWidget);
      expect(find.text('共 2 张'), findsOneWidget);
    });

    testWidgets('空相册显示 Screenshot_70 未索引提示，重新扫描后可恢复出图', (tester) async {
      final album = FakeAlbum(id: 'all', name: 'Recent', isAll: true, assets: const []);
      final library = FakePhotoLibrary(albums: [album]);

      await openPicker(tester, library: library);
      expect(find.text('这个相册里没有图片'), findsOneWidget);
      expect(find.textContaining('Screenshot_70'), findsOneWidget);
      expect(find.byKey(const Key('photo-empty-refresh')), findsOneWidget);
      expect(find.byKey(const Key('photo-empty-file-picker')), findsOneWidget);

      album.pages = [
        [fakeAsset('bili1')],
      ];
      await tester.tap(find.byKey(const Key('photo-empty-refresh')));
      await pumpFrames(tester);
      expect(find.byKey(const ValueKey('photo-tile-bili1')), findsOneWidget);
    });

    testWidgets('权限被拒时给出可见提示，可去设置、可用系统文件选择器兜底', (tester) async {
      final library = FakePhotoLibrary(
        access: PhotoAccess.denied,
        systemPickerPaths: ['/cache/system/bili_shot.png'],
      );

      final harness = await openPicker(tester, library: library);
      expect(find.text('没有相册访问权限'), findsOneWidget);
      expect(find.textContaining('系统文件选择器'), findsWidgets);
      expect(find.byKey(const Key('photo-open-settings')), findsOneWidget);
      expect(find.byKey(const Key('photo-empty-file-picker')), findsOneWidget);
      expect(library.loadAlbumsCount, 0);

      await tester.tap(find.byKey(const Key('photo-open-settings')));
      await tester.pump();
      expect(library.openSettingsCount, 1);

      await tester.tap(find.byKey(const Key('photo-empty-file-picker')));
      await pumpFrames(tester);
      expect(library.systemPickerCount, 1);
      expect(harness.closed, isTrue);
      expect(harness.result, ['/cache/system/bili_shot.png']);
    });

    testWidgets('去设置允许权限后回到前台：自动重新检查权限并加载相册', (tester) async {
      final library = FakePhotoLibrary(access: PhotoAccess.denied);
      await openPicker(tester, library: library);
      expect(find.text('没有相册访问权限'), findsOneWidget);

      library.access = PhotoAccess.full;
      library.albums = [
        FakeAlbum(id: 'all', name: 'Recent', isAll: true, assets: [fakeAsset('a1')]),
      ];
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await pumpFrames(tester);
      expect(library.requestCount, 2);
      expect(find.byKey(const ValueKey('photo-tile-a1')), findsOneWidget);
    });

    testWidgets('仅可选择部分照片（limited）时显示提示横幅并可去设置', (tester) async {
      final library = FakePhotoLibrary(
        access: PhotoAccess.limited,
        albums: [
          FakeAlbum(id: 'all', name: 'Recent', isAll: true, assets: [fakeAsset('a1')]),
        ],
      );
      await openPicker(tester, library: library);
      expect(find.textContaining('仅可访问部分照片'), findsOneWidget);
      expect(find.byKey(const ValueKey('photo-tile-a1')), findsOneWidget);

      await tester.tap(find.byKey(const Key('photo-limited-settings')));
      await tester.pump();
      expect(library.openSettingsCount, 1);
    });

    testWidgets('相册打开失败显示错误与重试；重试成功后恢复', (tester) async {
      final library = FakePhotoLibrary(albums: [
        FakeAlbum(id: 'all', name: 'Recent', isAll: true, assets: [fakeAsset('a1')]),
      ])
        ..throwOnLoadAlbums = true;

      await openPicker(tester, library: library);
      expect(find.text('打不开相册'), findsOneWidget);
      expect(find.textContaining('media store unavailable'), findsOneWidget);
      expect(find.byKey(const Key('photo-retry')), findsOneWidget);
      expect(find.byKey(const Key('photo-empty-file-picker')), findsOneWidget);

      library.throwOnLoadAlbums = false;
      await tester.tap(find.byKey(const Key('photo-retry')));
      await pumpFrames(tester);
      expect(find.byKey(const ValueKey('photo-tile-a1')), findsOneWidget);
    });

    testWidgets('相册弹层底部和更多菜单都能调起系统文件选择器，并受张数上限约束', (tester) async {
      final library = FakePhotoLibrary(
        albums: [
          FakeAlbum(id: 'all', name: 'Recent', isAll: true, assets: [fakeAsset('a1')]),
        ],
        systemPickerPaths: ['/cache/p1.png', '/cache/p2.png', '/cache/p3.png'],
      );

      final harness = await openPicker(tester, library: library, limit: 2);
      await tester.tap(find.text('全部照片'));
      await pumpFrames(tester, frames: 6);
      await tester.tap(find.byKey(const Key('photo-albums-system-picker')));
      await pumpFrames(tester);
      expect(library.systemPickerCount, 1);
      expect(harness.closed, isTrue);
      expect(harness.result, ['/cache/p1.png', '/cache/p2.png']);
      expect(find.text('最多只能选 2 张，已保留前 2 张'), findsOneWidget);
    });

    testWidgets('更多菜单里的系统文件选择器可用；选图器异常时给出可见错误且不退出页面', (tester) async {
      final library = FakePhotoLibrary(
        albums: [
          FakeAlbum(id: 'all', name: 'Recent', isAll: true, assets: [fakeAsset('a1')]),
        ],
      )..throwOnSystemPicker = true;
      final harness = await openPicker(tester, library: library);

      await tester.tap(find.byKey(const Key('photo-more')));
      await pumpFrames(tester, frames: 4);
      await tester.tap(find.text('用系统文件选择器选图'));
      await pumpFrames(tester, frames: 4);
      expect(library.systemPickerCount, 1);
      expect(find.textContaining('系统文件选择器打不开'), findsOneWidget);
      expect(harness.closed, isFalse);
      expect(find.byKey(const ValueKey('photo-tile-a1')), findsOneWidget);
    });
  });

  group('B18 取不到文件路径时的可见提示', () {
    testWidgets('部分图片读不到路径：跳过不可读的，返回可读路径并提示张数', (tester) async {
      final good = fakeAsset('good', path: '/cache/good.jpg');
      final missing = fakeAsset('missing', unreadable: true);
      final library = FakePhotoLibrary(
        albums: [
          FakeAlbum(id: 'all', name: 'Recent', isAll: true, assets: [good, missing]),
        ],
      );
      final harness = await openPicker(tester, library: library);

      await tester.tap(find.byKey(const ValueKey('photo-select-good')));
      await tester.tap(find.byKey(const ValueKey('photo-select-missing')));
      await tester.pump();
      expect(find.text('添加（2）'), findsOneWidget);

      await tester.tap(find.text('添加（2）'));
      await pumpFrames(tester);
      expect(harness.closed, isTrue);
      expect(harness.result, ['/cache/good.jpg']);
      expect(find.textContaining('有 1 张图片无法读取'), findsOneWidget);
    });

    testWidgets('全部图片都读不到路径：不退出页面、恢复按钮并提示', (tester) async {
      final missing = fakeAsset('missing', unreadable: true);
      final throwing = fakeAsset('throwing', resolveThrows: true);
      final library = FakePhotoLibrary(
        albums: [
          FakeAlbum(id: 'all', name: 'Recent', isAll: true, assets: [missing, throwing]),
        ],
      );
      final harness = await openPicker(tester, library: library);

      await tester.tap(find.byKey(const ValueKey('photo-select-missing')));
      await tester.tap(find.byKey(const ValueKey('photo-select-throwing')));
      await tester.pump();
      await tester.tap(find.text('添加（2）'));
      await pumpFrames(tester);
      expect(harness.closed, isFalse);
      expect(find.textContaining('所选的 2 张图片都无法读取'), findsOneWidget);
      expect(find.text('添加（2）'), findsOneWidget);
      expect(find.byKey(const ValueKey('photo-tile-missing')), findsOneWidget);
    });

    testWidgets('只选了一张且读不到路径：提示单张文案', (tester) async {
      final missing = fakeAsset('missing', unreadable: true);
      final library = FakePhotoLibrary(
        albums: [
          FakeAlbum(id: 'all', name: 'Recent', isAll: true, assets: [missing]),
        ],
      );
      final harness = await openPicker(tester, library: library);
      await tester.tap(find.byKey(const ValueKey('photo-select-missing')));
      await tester.pump();
      await tester.tap(find.text('添加（1）'));
      await pumpFrames(tester);
      expect(harness.closed, isFalse);
      expect(find.textContaining('这张图片无法读取'), findsOneWidget);
    });
  });

  group('分页加载', () {
    testWidgets('相册超过一页时滚动到底自动加载下一页，最后显示总数', (tester) async {
      final page0 = [for (var i = 0; i < 60; i++) fakeAsset('img$i', width: 300, height: 200)];
      final page1 = [for (var i = 60; i < 65; i++) fakeAsset('img$i', width: 300, height: 200)];
      final album = FakeAlbum(
        id: 'all',
        name: 'Recent',
        isAll: true,
        pages: [page0, page1],
      );
      final library = FakePhotoLibrary(albums: [album]);
      await openPicker(tester, library: library);

      expect(album.requestedPages, [0]);
      expect(find.text('共 65 张'), findsNothing);

      for (var i = 0; i < 6 && find.text('共 65 张').evaluate().isEmpty; i++) {
        await tester.fling(find.byType(GridView), const Offset(0, -3000), 4000);
        await pumpFrames(tester, frames: 4);
      }
      expect(album.requestedPages, containsAllInOrder([0, 1]));
      expect(find.text('共 65 张'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('PhotoSelection 单元行为', () {
    test('按选中顺序编号，取消后再选排到末尾，达到上限返回 false', () {
      final a = fakeAsset('a');
      final b = fakeAsset('b');
      final c = fakeAsset('c');
      final selection = PhotoSelection(limit: 2);

      expect(selection.toggle(a), isTrue);
      expect(selection.toggle(b), isTrue);
      expect(selection.toggle(c), isFalse);
      expect(selection.length, 2);
      expect(selection.orderOf('a'), 1);
      expect(selection.orderOf('b'), 2);

      expect(selection.toggle(a), isTrue);
      expect(selection.orderOf('b'), 1);
      expect(selection.orderOf('a'), 0);
      expect(selection.toggle(c), isTrue);
      expect(selection.orderOf('b'), 1);
      expect(selection.orderOf('c'), 2);
    });
  });

  group('B7 逐张选择原图/压缩', () {
    testWidgets('默认压缩，可单独把某一张切为原图并随结果返回', (tester) async {
      final a = fakeAsset('a', path: '/cache/a.jpg');
      final b = fakeAsset('b', path: '/cache/b.jpg');
      final library = FakePhotoLibrary(
        albums: [
          FakeAlbum(id: 'all', name: 'Recent', isAll: true, assets: [a, b]),
        ],
      );
      final harness = await openPicker(tester, library: library, limit: 5);
      await tester.tap(find.byKey(const ValueKey('photo-select-a')));
      await tester.tap(find.byKey(const ValueKey('photo-select-b')));
      await tester.pump();
      expect(find.byKey(const ValueKey('photo-original-a')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('photo-original-a')));
      await tester.pump();
      await tester.tap(find.text('添加（2）'));
      await pumpFrames(tester);
      expect(harness.closed, isTrue);
      expect(harness.result, ['/cache/a.jpg', '/cache/b.jpg']);
      expect(harness.originals, [true, false]);
    });

    test('PhotoSelection 的原图标记默认跟随全局，可逐张翻转，取消选中不影响其他张', () {
      final compressed = PhotoSelection(limit: 3, defaultOriginal: false);
      expect(compressed.isOriginal('a'), isFalse);
      compressed.toggleOriginal('a');
      expect(compressed.isOriginal('a'), isTrue);
      compressed.setOriginal('a', false);
      expect(compressed.isOriginal('a'), isFalse);

      final original = PhotoSelection(limit: 3, defaultOriginal: true);
      expect(original.isOriginal('a'), isTrue);
      original.setOriginal('a', false);
      expect(original.isOriginal('a'), isFalse);
      expect(original.isOriginal('b'), isTrue);
    });
  });
}
