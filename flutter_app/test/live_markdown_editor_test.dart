import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shijian/features/editor/live_markdown_editor.dart';
import 'package:shijian/widgets/markdown_view.dart';

void main() {
  testWidgets('即时编辑器：未激活渲染、点击进入源码、任务可勾选、回车拆块', (tester) async {
    final controller = TextEditingController(
      text: '# 标题\n\n- [ ] 待办\n\n正文',
    );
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
    expect(controller.text, startsWith('# 改标题\n\n新段落'));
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
    expect(controller.text, '```\nvoid main() {}\n```');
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
    expect(controller.text, contains('| 名称 | 数量 | 新列 |'));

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
}
