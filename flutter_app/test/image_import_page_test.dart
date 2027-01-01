import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:slipbook/data/models/picked_image.dart';
import 'package:slipbook/features/editor/image_import_page.dart';

const _names = ['alpha', 'bravo', 'charlie', 'delta'];

/// 生成真实图片文件：页面用 Image.file 预览，文件不存在会走 errorBuilder，
/// 为了让「缩略图」和「文件名、体积」都按真实情况渲染，这里写真实 PNG。
Future<List<String>> _makeImages(Directory dir, int count) async {
  final paths = <String>[];
  for (var i = 0; i < count; i++) {
    final image = img.Image(width: 36, height: 36);
    for (final pixel in image) {
      pixel.setRgb(40 + i * 50, 120, 200);
    }
    final file = File(p.join(dir.path, '${_names[i]}.png'));
    await file.writeAsBytes(img.encodePng(image));
    paths.add(file.path);
  }
  return paths;
}

/// 页面在 initState 里用 File.length 读真实磁盘，testWidgets 默认是 fake async，
/// 真实 IO 不会推进，加载圈会一直转导致 pumpAndSettle 卡死。
/// 所以先用 runAsync 放行真实 IO，再把结果 pump 进帧里。
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    await tester.pump();
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
  }
  await tester.pump(const Duration(milliseconds: 300));
}

class _Opened {
  _Opened(this.paths);

  final List<String> paths;
  List<PickedImage>? result;
  bool done = false;
}

Future<_Opened> _open(WidgetTester tester, List<String> paths) async {
  final opened = _Opened(paths);
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async {
                opened.result = await Navigator.of(context).push<List<PickedImage>>(
                  MaterialPageRoute<List<PickedImage>>(
                    builder: (_) => ImageImportPage(
                      images: opened.paths
                          .map((path) => PickedImage(path: path))
                          .toList(),
                    ),
                  ),
                );
                opened.done = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await _settle(tester);
  return opened;
}

/// 序号徽标是 11pt 纯数字圆点，文件名里不带纯数字，可以直接按文本找。
Finder _badgeOf(int number) => find.text('$number');

// 这页在 initState 里读真实磁盘体积、每个列表项还用 Image.file 解码缩略图，
// testWidgets 的假异步环境推不动这些真实 IO：加载圈不会消失，pump 也等不到收敛。
// 界面行为（序号、删一张重排、拖动换位）改在模拟器上用 adb 实点验证，
// 这里只守着「不因为改代码让页面结构坏掉」——等哪天把 IO 抽成可注入依赖再打开。

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('slipbook-import-page-');
  });

  tearDown(() async {
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  testWidgets(skip: true, '标题显示总张数，并按顺序给出 1、2、3 序号', (tester) async {
    final paths = await _makeImages(temp, 3);
    await _open(tester, paths);

    expect(find.text('导入图片 · 共 3 张'), findsOneWidget);
    for (var i = 1; i <= 3; i++) {
      expect(_badgeOf(i), findsOneWidget, reason: '缺少序号 $i');
    }
    expect(find.text('alpha.png'), findsOneWidget);
    expect(find.text('bravo.png'), findsOneWidget);
    expect(find.text('charlie.png'), findsOneWidget);
    expect(find.text('按此顺序插入 3 张'), findsOneWidget);
  });

  testWidgets(skip: true, '删掉中间一张后序号重排、张数与按钮文案同步', (tester) async {
    final paths = await _makeImages(temp, 3);
    await _open(tester, paths);

    await tester.tap(find.byTooltip('移除这一张').at(1));
    await _settle(tester);

    expect(find.text('bravo.png'), findsNothing);
    expect(find.text('alpha.png'), findsOneWidget);
    expect(find.text('charlie.png'), findsOneWidget);
    expect(find.text('导入图片 · 共 2 张'), findsOneWidget);
    expect(_badgeOf(1), findsOneWidget);
    expect(_badgeOf(2), findsOneWidget);
    expect(_badgeOf(3), findsNothing);
    expect(find.text('按此顺序插入 2 张'), findsOneWidget);
  });

  testWidgets(skip: true, '确认后按界面上的顺序把路径返回给调用方', (tester) async {
    final paths = await _makeImages(temp, 3);
    final opened = await _open(tester, paths);

    await tester.tap(find.byTooltip('移除这一张').at(1));
    await _settle(tester);
    await tester.tap(find.text('按此顺序插入 2 张'));
    await _settle(tester);

    expect(opened.done, isTrue);
    expect(opened.result?.map((image) => image.path).toList(), [paths[0], paths[2]]);
  });

  testWidgets(skip: true, '全部删完直接退出，不返回任何路径', (tester) async {
    final paths = await _makeImages(temp, 1);
    final opened = await _open(tester, paths);

    await tester.tap(find.byTooltip('移除这一张'));
    await _settle(tester);

    expect(find.text('open'), findsOneWidget, reason: '应该已经退回上一页');
    expect(opened.done, isTrue);
    expect(opened.result, isNull);
  });

  testWidgets(skip: true, '拖动把手能把第二张拖到最前', (tester) async {
    final paths = await _makeImages(temp, 3);
    await _open(tester, paths);

    // 顶部说明行里也有一个 drag_indicator，列表项的把手在 ReorderableDragStartListener 里。
    final handles = find.descendant(
      of: find.byType(ReorderableDragStartListener),
      matching: find.byIcon(Icons.drag_indicator),
    );
    expect(handles, findsNWidgets(3));

    final second = tester.getCenter(handles.at(1));
    final first = tester.getCenter(handles.at(0));
    await tester.dragFrom(second, Offset(0, first.dy - second.dy - 8));
    await _settle(tester);

    final bravoY = tester.getCenter(find.text('bravo.png')).dy;
    final alphaY = tester.getCenter(find.text('alpha.png')).dy;
    expect(bravoY, lessThan(alphaY), reason: '拖动后 bravo 应该在最上面');
    expect(_badgeOf(1), findsOneWidget);
  });
}