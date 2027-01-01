import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:slipbook/widgets/markdown_view.dart';

Future<void> pumpMarkdown(
  WidgetTester tester,
  String data, {
  double width = 360,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: width,
            child: SingleChildScrollView(
              child: MarkdownView(data: data, selectable: false),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

String visibleText(WidgetTester tester) {
  final parts = <String>[];
  for (final widget in tester.widgetList<Text>(find.byType(Text))) {
    parts.add(widget.data ?? widget.textSpan?.toPlainText() ?? '');
  }
  for (final widget in tester.widgetList<RichText>(find.byType(RichText))) {
    parts.add(widget.text.toPlainText());
  }
  return parts.join('\n');
}

void main() {
  testWidgets('标题、强调、删除线、行内代码、链接与引用都能渲染', (tester) async {
    await pumpMarkdown(
      tester,
      '# 一级\n## 二级\n### 三级\n#### 四级\n##### 五级\n###### 六级\n\n'
      '**加粗** *斜体* ~~删除~~ `行内代码` [链接](https://example.com)\n\n'
      '> 引用内容\n\n---',
    );
    final text = visibleText(tester);
    for (final expected in [
      '一级',
      '二级',
      '三级',
      '四级',
      '五级',
      '六级',
      '加粗',
      '斜体',
      '删除',
      '行内代码',
      '链接',
      '引用内容',
    ]) {
      expect(text, contains(expected), reason: '缺少 $expected');
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('无序、有序、任务列表与代码块能渲染', (tester) async {
    await pumpMarkdown(
      tester,
      '- 项目甲\n- 项目乙\n\n1. 第一步\n2. 第二步\n\n- [ ] 待办\n- [x] 完成\n\n'
      '```dart\nvoid main() {}\n```',
    );
    final text = visibleText(tester);
    for (final expected in ['项目甲', '项目乙', '第一步', '第二步', '待办', '完成']) {
      expect(text, contains(expected), reason: '缺少 $expected');
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('表格在普通宽度下能渲染全部单元格', (tester) async {
    await pumpMarkdown(
      tester,
      '| 名称 | 数量 | 备注 |\n| --- | ---: | :--- |\n| 苹果 | 3 | 好吃 |\n| 香蕉 | 12 | 很甜 |',
    );
    final text = visibleText(tester);
    for (final expected in ['名称', '数量', '备注', '苹果', '香蕉', '好吃', '很甜']) {
      expect(text, contains(expected), reason: '缺少 $expected');
    }
    expect(find.byType(Table), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('图片占位语法不会导致渲染异常', (tester) async {
    await pumpMarkdown(tester, '![图片说明](https://)');
    expect(visibleText(tester), contains('图片：图片说明'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏多列表格不应溢出', (tester) async {
    await pumpMarkdown(
      tester,
      '| 第一列 | 第二列 | 第三列 | 第四列 | 第五列 | 第六列 |\n'
      '| --- | --- | --- | --- | --- | --- |\n'
      '| 内容一 | 内容二 | 内容三 | 内容四 | 内容五 | 内容六 |',
      width: 320,
    );
    final text = visibleText(tester);
    expect(text, contains('第六列'));
    expect(text, contains('内容六'));
    final horizontalScroll = tester
        .widgetList<SingleChildScrollView>(find.byType(SingleChildScrollView))
        .where((view) => view.scrollDirection == Axis.horizontal);
    expect(horizontalScroll, isNotEmpty, reason: '宽表格应放进横向滚动容器');
    expect(tester.takeException(), isNull);
  });
}
