import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shijian/features/editor/live_markdown_editor.dart';
import 'package:shijian/features/editor/markdown_blocks.dart';
import 'package:shijian/widgets/markdown_view.dart';

TextField _cellField(WidgetTester tester, String key) {
  return tester.widget<TextField>(
    find.descendant(
      of: find.byKey(ValueKey('cell:$key')),
      matching: find.byType(TextField),
    ),
  );
}

void main() {
  testWidgets('即时编辑器：未激活渲染、点击进入源码、任务可勾选、回车拆块', (tester) async {
    final controller = TextEditingController(text: '# 标题\n\n- [ ] 待办\n\n正文');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: LiveMarkdownEditor(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsNothing);
    expect(find.byType(Checkbox), findsOneWidget);
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    expect(controller.text, contains('- [x] 待办'));

    await tester.tap(find.byType(MarkdownView).first, warnIfMissed: false);
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), '# 改标题\n新段落');
    await tester.pump();
    expect(controller.text, startsWith('# 改标题\n新段落'));
    expect(controller.text, contains('- [x] 待办'));
  });

  testWidgets('即时编辑器：粘贴或工具栏插入表格不会被按行拆碎，并能重新渲染', (tester) async {
    final controller = TextEditingController(text: '# 标题\n\n- [ ] 待办');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: LiveMarkdownEditor(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MarkdownView).first, warnIfMissed: false);
    await tester.pump();
    const table = '| 名称 | 数量 |\n| --- | --- |\n| 苹果 | 3 |';
    await tester.enterText(find.byType(TextField), table);
    await tester.pump();
    expect(
      controller.text,
      '$table\n\n- [ ] 待办',
      reason: '表格应保持为一个块，不能被拆成逐行段落',
    );
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    expect(controller.text, contains('- [x] 待办'));
    await tester.tap(find.byType(MarkdownView).last, warnIfMissed: false);
    await tester.pump();
    expect(find.byType(Table), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('即时编辑器：长按渲染块把该块在整篇里的区间交给宿主', (tester) async {
    final controller = TextEditingController(text: '# aaa\n- bbb\n> ccc');
    addTearDown(controller.dispose);
    final ranges = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LiveMarkdownEditor(
            controller: controller,
            onSelectRange: (start, end) => ranges.add('$start-$end'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);

    await tester.longPress(find.byType(MarkdownView).at(1));
    await tester.pump();
    expect(ranges, ['6-11'], reason: '`- bbb` 在整篇正文里的区间');

    await tester.longPress(find.byType(MarkdownView).at(0));
    await tester.pump();
    expect(ranges.last, '0-5', reason: '`# aaa` 在整篇正文里的区间');
  });

  testWidgets('即时编辑器：代码块插入后不会丢围栏或额外拆块', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: LiveMarkdownEditor(controller: controller)),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('用 Markdown 写点什么…'));
    await tester.pump();
    await tester.enterText(
      find.byType(TextField),
      '```\nvoid main() {}\n```\n',
    );
    await tester.pump();
    expect(controller.text, '```\nvoid main() {}\n```\n');
    expect(tester.takeException(), isNull);
  });

  testWidgets('即时编辑器：表格激活后可直接编辑单元格并增删行列', (tester) async {
    final controller = TextEditingController(
      text: '| 名称 | 数量 |\n| --- | --- |\n| 苹果 | 3 |',
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: LiveMarkdownEditor(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Table), findsOneWidget);

    await tester.tap(find.byType(MarkdownView).first, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNWidgets(4));
    expect(find.text('添加行'), findsOneWidget);
    expect(find.text('添加列'), findsOneWidget);
    expect(find.text('删除行'), findsOneWidget);
    expect(find.text('删除列'), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(2), '香蕉');
    await tester.pump();
    expect(controller.text, contains('| 香蕉 | 3 |'));

    await tester.tap(find.text('添加行'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNWidgets(6));
    expect(controller.text, contains('| 香蕉 | 3 |\n|  |  |'));

    await tester.tap(find.text('添加列'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNWidgets(9));
    expect(controller.text, contains('| 名称 | 新列 | 数量 |'));

    await tester.tap(find.text('删除行'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNWidgets(6));
    expect(controller.text, isNot(contains('|  |  |  |')));

    await tester.tap(find.text('删除列'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNWidgets(4));
    expect(controller.text, contains('| 名称 | 数量 |'));
    expect(controller.text, isNot(contains('新列')));
    expect(tester.takeException(), isNull);
  });

  testWidgets('表格可选择任意行列删除，最后一列删除后整张表格移除且焦点保持', (tester) async {
    final controller = TextEditingController(
      text: '| A | B |\n| --- | --- |\n| 1 | 2 |\n| 3 | 4 |\n| 5 | 6 |',
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: LiveMarkdownEditor(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MarkdownView).first, warnIfMissed: false);
    await tester.pumpAndSettle();

    expect(find.byType(Scrollbar), findsOneWidget);
    final cellFields = tester.widgetList<TextField>(find.byType(TextField));
    expect(
      cellFields.every((field) => field.enableInteractiveSelection),
      isTrue,
    );

    await tester.tap(find.byKey(const ValueKey('row-select:2')));
    await tester.pump();
    await tester.tap(find.text('删除行'));
    await tester.pumpAndSettle();
    expect(controller.text, isNot(contains('| 5 | 6 |')));
    expect(controller.text, contains('| 1 | 2 |'));
    final focusAfterRow = _cellField(tester, 'r:1:0').focusNode!.hasFocus;
    expect(focusAfterRow, isTrue);

    await tester.tap(find.byKey(const ValueKey('col-select:0')));
    await tester.pump();
    await tester.tap(find.text('删除列'));
    await tester.pumpAndSettle();
    expect(controller.text, contains('| B |'));
    expect(controller.text, isNot(contains('| A |')));
    expect(controller.text, contains('| 2 |'));
    expect(controller.text, contains('| 4 |'));
    final focusAfterColumn = _cellField(tester, 'h:0').focusNode!.hasFocus;
    expect(focusAfterColumn, isTrue);

    await tester.tap(find.byKey(const ValueKey('col-select:0')));
    await tester.pump();
    await tester.tap(find.text('删除列'));
    await tester.pumpAndSettle();
    expect(controller.text, '');
    expect(find.byType(Table), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('表格对齐可用，结构变更回调触发且连续编辑不会丢焦点', (tester) async {
    final controller = TextEditingController(
      text: '| 名称 | 数量 |\n| --- | --- |\n| 苹果 | 3 |',
    );
    addTearDown(controller.dispose);
    var structureBreak = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LiveMarkdownEditor(
            controller: controller,
            onBeforeStructureChange: () => structureBreak++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MarkdownView).first, warnIfMissed: false);
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const ValueKey('cell:r:0:0')), '橘子');
    await tester.pump();
    expect(controller.text, contains('| 橘子 | 3 |'));
    expect(_cellField(tester, 'r:0:0').focusNode!.hasFocus, isTrue);

    await tester.tap(find.byKey(const ValueKey('col-select:1')));
    await tester.pump();
    await tester.tap(find.text('居中'));
    await tester.pumpAndSettle();
    expect(controller.text, contains('| --- | :---: |'));
    expect(structureBreak, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('已有正文时，新建空块不再显示整页占位提示', (tester) async {
    final controller = TextEditingController(text: '已有正文');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: LiveMarkdownEditor(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MarkdownView).first, warnIfMissed: false);
    await tester.pump();
    await tester.showKeyboard(find.byType(TextField));
    await tester.pump();

    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '已有正文\n',
        selection: TextSelection.collapsed(offset: 5),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    expect(controller.text, '已有正文\n');
    expect(find.text('用 Markdown 写点什么…'), findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
  });

  testWidgets('只有标记的空标题在渲染态不显示 #，占位仍可点击回到编辑', (tester) async {
    final controller = TextEditingController(text: '# \n\n正文');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: LiveMarkdownEditor(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('#'), findsNothing, reason: 'B11：渲染态不再显示残留标记');
    final placeholder = find.byKey(const ValueKey('marker-placeholder:0'));
    expect(placeholder, findsOneWidget);
    await tester.tap(placeholder);
    await tester.pump();
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, '# ');
    expect(controller.text, '# \n\n正文');
  });

  testWidgets('连续任务项合并成一块渲染，点文字区可编辑整块', (tester) async {
    final controller = TextEditingController(text: '- [ ] \n- [ ] 待办');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: LiveMarkdownEditor(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
    final views = find.byType(MarkdownView);
    expect(views, findsOneWidget, reason: '同类型连续列表行合成一块（B3）');
    expect(find.byType(Checkbox), findsNWidgets(2));
    await tester.tap(views.first, warnIfMissed: false);
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '- [ ] \n- [ ] 待办',
    );
  });

  testWidgets('其它只有标记的块（## / 引用 / 有序 / 无序）也不显示残留标记但可点击', (tester) async {
    final controller = TextEditingController(text: '## \n\n> \n\n1. \n\n- ');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: LiveMarkdownEditor(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('##'), findsNothing);
    expect(find.text('>'), findsNothing);
    expect(find.text('1.'), findsNothing);
    expect(find.text('-'), findsNothing);
    for (final index in [0, 2, 4, 6]) {
      expect(
        find.byKey(ValueKey('marker-placeholder:$index')),
        findsOneWidget,
        reason: '第 $index 块仍保留可点占位',
      );
    }
    await tester.tap(find.byKey(const ValueKey('marker-placeholder:2')));
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '> ',
    );
    expect(controller.text, '## \n\n> \n\n1. \n\n- ');
  });

  testWidgets('连续空行/空格行逐个保留一行高度、不折叠，原文本不变（B11）', (
    tester,
  ) async {
    final controller = TextEditingController(text: '第一段\n\n\n   \n第二段');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: LiveMarkdownEditor(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(MarkdownView), findsNWidgets(2));
    for (final index in [1, 2, 3]) {
      final blank = find.byKey(ValueKey('blank-block:$index'));
      expect(blank, findsOneWidget, reason: '第 $index 个空白行仍单独渲染');
      expect(tester.getSize(blank).height, markdownBlankLineHeight);
    }
    await tester.tap(find.byKey(const ValueKey('blank-block:3')));
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '   ',
    );
    expect(controller.text, '第一段\n\n\n   \n第二段');
  });

  testWidgets('只有标记的空块按对应样式留空行高度，不显示残留字符（B11）', (tester) async {
    final controller = TextEditingController(text: '# \n\n> \n\n- ');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: LiveMarkdownEditor(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('#'), findsNothing);
    expect(find.text('>'), findsNothing);
    expect(find.text('-'), findsNothing);
    expect(
      tester
          .getSize(find.byKey(const ValueKey('marker-placeholder:0')))
          .height,
      markerOnlyBlockHeight(MarkdownBlock.fromRaw('# ')),
    );
    expect(
      tester
          .getSize(find.byKey(const ValueKey('marker-placeholder:2')))
          .height,
      markerOnlyBlockHeight(MarkdownBlock.fromRaw('> ')),
    );
    expect(controller.text, '# \n\n> \n\n- ');
  });

  testWidgets('按 initialScrollFraction 首次进入时定位到正文对应位置（B13）', (
    tester,
  ) async {
    final controller = TextEditingController(
      text: List.generate(40, (i) => '第 $i 段').join('\n\n'),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LiveMarkdownEditor(
            controller: controller,
            initialScrollFraction: 0.5,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    final scrollable = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    final position = scrollable.position;
    expect(position.maxScrollExtent, greaterThan(0));
    expect(
      position.pixels,
      closeTo(position.maxScrollExtent * 0.5, 20),
    );
  });

  testWidgets('按正文块锚点定位到目标块与块内比例（B13）', (tester) async {
    final parts = <String>[
      '# 开头标题',
      for (var i = 0; i < 10; i++) '开头段落 $i',
      '```\n${List.generate(14, (i) => '代码行 $i').join('\n')}\n```',
      for (var i = 0; i < 26; i++) '中间段落 $i',
      '目标段落',
      for (var i = 0; i < 20; i++) '结尾段落 $i',
    ];
    final body = parts.join('\n\n');
    final blocks = splitMarkdownBlocks(body);
    final targetIndex = blocks.indexWhere((block) => block.raw == '目标段落');
    expect(targetIndex, greaterThan(0));
    final controller = TextEditingController(text: body);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LiveMarkdownEditor(
            controller: controller,
            initialScrollAnchor: MarkdownScrollAnchor(
              blockIndex: targetIndex,
              blockRaw: '目标段落',
              blockOffset: 0.25,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final target = find.byWidgetPredicate(
      (widget) => widget is MarkdownView && widget.data == '目标段落',
    );
    expect(target, findsOneWidget);
    final targetTop = tester.getTopLeft(target).dy;
    final targetHeight = tester.getSize(target).height;
    final viewportTop = tester.getTopLeft(find.byType(LiveMarkdownEditor)).dy;
    expect(
      targetTop,
      closeTo(viewportTop - targetHeight * 0.25, 1.5),
      reason: '目标块应按块内比例对齐到编辑页视口顶部，不受前面长代码块高度影响',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('回车后只有空格的行保留空格', (tester) async {
    final controller = TextEditingController(text: '第一行');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: LiveMarkdownEditor(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MarkdownView).first, warnIfMissed: false);
    await tester.pump();
    await tester.showKeyboard(find.byType(TextField));
    await tester.pump();
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '第一行\n   ',
        selection: TextSelection.collapsed(offset: 7),
      ),
    );
    await tester.pump();
    expect(controller.text, '第一行\n   ');
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '   ',
    );
  });

  testWidgets('多行任务块逐个勾选只改对应那一行，且用与详情页相同的勾选框（B3）', (
    tester,
  ) async {
    final controller = TextEditingController(text: '- [ ] 一\n- [x] 二\n- [ ] 三');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: LiveMarkdownEditor(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(MarkdownView), findsOneWidget);
    final boxes = find.byType(Checkbox);
    expect(boxes, findsNWidgets(3));

    await tester.tap(boxes.at(1));
    await tester.pump();
    expect(controller.text, '- [ ] 一\n- [ ] 二\n- [ ] 三');

    await tester.tap(boxes.at(2));
    await tester.pump();
    expect(controller.text, '- [ ] 一\n- [ ] 二\n- [x] 三');
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('列表块回车新增一项，离开编辑后重新合并为一块渲染（B3）', (tester) async {
    final controller = TextEditingController(text: '- 第一项');
    addTearDown(controller.dispose);
    final editorKey = GlobalKey<LiveMarkdownEditorState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LiveMarkdownEditor(key: editorKey, controller: controller),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MarkdownView).first, warnIfMissed: false);
    await tester.pump();
    await tester.enterText(find.byType(TextField), '- 第一项\n- 第二项\n');
    await tester.pump();
    expect(controller.text, '- 第一项\n- 第二项\n- ');

    editorKey.currentState!.finishEditing();
    await tester.pumpAndSettle();
    expect(find.byType(MarkdownView), findsOneWidget);
    expect(find.byType(Checkbox), findsNothing);
  });

  testWidgets('按块锚点恢复图文混排长文，图片异步加载后保持对齐（B13）', (
    tester,
  ) async {
    late Directory tempDir;
    late File imageFile;
    await tester.runAsync(() async {
      tempDir = await Directory.systemTemp.createTemp('qb_b13_img_');
      imageFile = File('${tempDir.path}/wide.png');
      await imageFile.writeAsBytes(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAIAAAB7QOjdAAAAD0lEQVR4nGOUqzjBwMAAAAY6AWAMrjEnAAAAAElFTkSuQmCC',
        ),
      );
    });
    addTearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });
    final imageGate = Completer<File?>();
    final parts = <String>[
      '# 图文混排长文',
      for (var i = 0; i < 5; i++) '开头段落 $i',
      '```dart\nvoid main() {\n  print("hi");\n}\n```',
      '| 名称 | 数量 |\n| --- | --- |\n| 苹果 | 3 |',
      '- 列表一\n- 列表二',
      '![图 A](shijian-file://img-a)',
      '![图 B](shijian-file://img-b)',
      '目标段落',
      for (var i = 0; i < 28; i++) '结尾段落 $i',
    ];
    final body = parts.join('\n\n');
    final blocks = splitMarkdownBlocks(body);
    final targetRaw = '![图 B](shijian-file://img-b)';
    final targetIndex = blocks.indexWhere((block) => block.raw == targetRaw);
    expect(targetIndex, greaterThan(0));
    final controller = TextEditingController(text: body);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LiveMarkdownEditor(
            controller: controller,
            resolveLocalImage: (_) => imageGate.future,
            initialScrollAnchor: MarkdownScrollAnchor(
              blockIndex: targetIndex,
              blockRaw: targetRaw,
              blockOffset: 0.25,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final target = find.byWidgetPredicate(
      (widget) => widget is MarkdownView && widget.data == targetRaw,
    );
    expect(target, findsOneWidget);
    final viewportTop = tester.getTopLeft(find.byType(LiveMarkdownEditor)).dy;
    void expectAligned(String stage) {
      final targetTop = tester.getTopLeft(target).dy;
      final targetHeight = tester.getSize(target).height;
      expect(
        targetTop,
        closeTo(viewportTop - targetHeight * 0.25, 1.5),
        reason: '$stage 应按块内比例对齐，不能因图片/代码/表格高度不同而偏移',
      );
    }

    expectAligned('占位图阶段');

    imageGate.complete(imageFile);
    await tester.pump();
    final targetContext = tester.element(target);
    await tester.runAsync(() async {
      await precacheImage(FileImage(imageFile), targetContext);
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpAndSettle();
    final image = find.descendant(
      of: target,
      matching: find.byType(Image),
    );
    expect(image, findsOneWidget);
    expect(
      tester.getSize(target).height,
      greaterThan(100),
      reason: '2:1 测试图加载后应撑开为宽高比 2:1 的大图',
    );
    expectAligned('图片加载完成后');
    expect(tester.takeException(), isNull);
  });

  testWidgets('按块锚点恢复后用户手动滚动，不被自动拉回（B13）', (tester) async {
    final parts = <String>[
      '# 开头',
      for (var i = 0; i < 12; i++) '开头段落 $i',
      '目标段落',
      for (var i = 0; i < 40; i++) '结尾段落 $i',
    ];
    final body = parts.join('\n\n');
    final blocks = splitMarkdownBlocks(body);
    final targetIndex = blocks.indexWhere((block) => block.raw == '目标段落');
    final controller = TextEditingController(text: body);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LiveMarkdownEditor(
            controller: controller,
            initialScrollAnchor: MarkdownScrollAnchor(
              blockIndex: targetIndex,
              blockRaw: '目标段落',
              blockOffset: 0.1,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final scrollable = find.descendant(
      of: find.byType(LiveMarkdownEditor),
      matching: find.byType(Scrollable),
    );
    final position = tester.state<ScrollableState>(scrollable).position;
    final before = position.pixels;
    expect(before, greaterThan(0));

    await tester.drag(find.byType(LiveMarkdownEditor), const Offset(0, -220));
    await tester.pumpAndSettle();
    final after = position.pixels;
    expect(after, greaterThan(before + 80));

    await tester.binding.setSurfaceSize(const Size(860, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpAndSettle();
    expect(
      position.pixels,
      closeTo(after, 8),
      reason: '用户已经主动滚动，后续尺寸变化不应把视图拉回原锚点',
    );
    expect(tester.takeException(), isNull);
  });
}
