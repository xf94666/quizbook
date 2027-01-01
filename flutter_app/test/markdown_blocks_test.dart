import 'package:flutter_test/flutter_test.dart';
import 'package:slipbook/features/editor/markdown_blocks.dart';

void main() {
  test('连续引用合并、列表项拆分并保留任务状态', () {
    final blocks = splitMarkdownBlocks(
      '# 标题\n\n> 第一行\n> 第二行\n\n- 项目\n- [x] 完成\n1. 编号',
    );
    final typed = blocks.where((block) => block.raw.isNotEmpty).toList();
    expect(typed.map((b) => b.type).toList(), [
      'heading',
      'quote',
      'bullet',
      'task',
      'ordered',
    ]);
    expect(typed[1].raw, '> 第一行\n> 第二行');
    expect(taskChecked(typed[3].raw), isTrue);
    expect(taskContent(typed[3].raw), '完成');
  });

  test('任务勾选与回车继承了列表前缀', () {
    expect(toggleTaskRaw('- [ ] 待办', true), '- [x] 待办');
    expect(toggleTaskRaw('- [x] 待办', false), '- [ ] 待办');
    expect(nextBlockPrefix('task'), '- [ ] ');
    expect(nextBlockPrefix('bullet'), '- ');
    expect(nextBlockPrefix('paragraph'), isNull);
  });

  test('Markdown 表格可编辑单元格并增删行列', () {
    final table = MarkdownTable.parse(
      '| 名称 | 数量 |\n| :--- | ---: |\n| 苹果 | 3 |\n| 梨 | 5 |',
    );
    expect(table.headers, ['名称', '数量']);
    expect(table.alignments, ['left', 'right']);
    expect(table.rows, [
      ['苹果', '3'],
      ['梨', '5'],
    ]);
    table.setHeader(1, '个数');
    table.setCell(0, 1, '6');
    expect(
      table.toMarkdown(),
      '| 名称 | 个数 |\n| --- | ---: |\n| 苹果 | 6 |\n| 梨 | 5 |',
    );

    table.addRow();
    expect(table.rows, hasLength(3));
    table.setCell(2, 0, '香蕉');
    table.setCell(2, 1, '2');
    table.addColumn();
    expect(table.headers, hasLength(3));
    expect(table.rows.every((row) => row.length == 3), isTrue);
    table.setHeader(2, '备注');
    table.setCell(0, 2, '有|竖线');
    expect(table.toMarkdown(), contains('| 名称 | 个数 | 备注 |'));
    expect(table.toMarkdown(), contains('| 苹果 | 6 | 有｜竖线 |'));
    expect(table.toMarkdown(), contains('| 香蕉 | 2 |  |'));

    expect(table.removeColumn(), isTrue);
    expect(table.headers, hasLength(2));
    expect(table.rows.every((row) => row.length == 2), isTrue);
    expect(table.removeRow(), isTrue);
    expect(table.rows, hasLength(2));
    expect(table.toMarkdown(), contains('| 苹果 | 6 |'));
    expect(table.toMarkdown(), isNot(contains('香蕉')));

    final empty = MarkdownTable.parse('');
    expect(empty.headers, hasLength(2));
    expect(empty.rows, hasLength(1));
    expect(empty.removeColumn(), isTrue);
    expect(empty.removeColumn(), isTrue);
    expect(empty.headers, isEmpty);
    expect(empty.toMarkdown(), '');
    expect(empty.removeColumn(), isFalse);
  });

  test('Markdown 表格支持按任意行列删除、插入与对齐', () {
    final table = MarkdownTable.parse(
      '| A | B | C |\n| --- | --- | --- |\n| 1 | 2 | 3 |\n| 4 | 5 | 6 |',
    );
    expect(table.removeRow(0), isTrue);
    expect(table.rows, [
      ['4', '5', '6'],
    ]);
    expect(table.removeRow(5), isFalse);
    table.insertRow(0);
    expect(table.rows.first, ['', '', '']);
    table.setCell(0, 0, '上');
    table.setCell(0, 1, '插入');
    table.setCell(0, 2, '行');

    expect(table.removeColumn(1), isTrue);
    expect(table.headers, ['A', 'C']);
    expect(table.alignments, ['left', 'left']);
    expect(table.rows.first, ['上', '行']);
    expect(table.rows.last, ['4', '6']);
    table.insertColumn(1);
    expect(table.headers, ['A', '新列', 'C']);
    table.setHeader(1, 'B');
    expect(table.rows.first, ['上', '', '行']);

    table.setAlignment(1, 'center');
    expect(table.alignments[1], 'center');
    expect(table.toMarkdown(), contains('| --- | :---: | --- |'));
    table.setAlignment(1, 'right');
    expect(table.toMarkdown(), contains('| --- | ---: | --- |'));
    table.setAlignment(1, 'unknown');
    expect(table.alignments[1], 'left');
    expect(table.removeColumn(99), isFalse);
    expect(table.removeRow(-1), isFalse);
  });

  test('表格单元格保留首尾空格，序列化后可往返', () {
    final table = MarkdownTable.parse('| A | B |\n| --- | --- |\n| 1 | 2 |');
    table.setCell(0, 0, ' 苹果 ');
    final markdown = table.toMarkdown();
    expect(markdown, contains('\u00A0苹果\u00A0'));

    final roundTrip = MarkdownTable.parse(markdown);
    expect(roundTrip.rows.single[0], ' 苹果 ');
    expect(roundTrip.rows.single[1], '2');
  });

  test('多个空行会保留为独立空块并可原样拼回', () {
    const source = '第一行\n\n\n第二行\n';
    final blocks = splitMarkdownBlocks(source);
    expect(blocks.map((block) => block.raw).toList(), [
      '第一行',
      '',
      '',
      '第二行',
      '',
    ]);
    expect(joinMarkdownBlocks(blocks), source);
  });

  test('纯空格行保留原样，不会被归一成空串', () {
    const source = '第一行\n   \n第二行';
    final blocks = splitMarkdownBlocks(source);
    expect(blocks.map((block) => block.raw).toList(), ['第一行', '   ', '第二行']);
    expect(joinMarkdownBlocks(blocks), source);
  });

  test('同类型连续列表行合并成一块，类型变化或空行才断开（B3）', () {
    final blocks = splitMarkdownBlocks(
      '- a\n- b\n  - c\n\n- [ ] 一\n- [x] 二\n1. 编号\n1. 二\n> 引用',
    );
    final typed = blocks.where((b) => b.raw.trim().isNotEmpty).toList();
    expect(typed.map((b) => b.type).toList(), [
      'bullet',
      'task',
      'ordered',
      'quote',
    ]);
    expect(typed[0].raw, '- a\n- b\n  - c');
    expect(typed[1].raw, '- [ ] 一\n- [x] 二');
    expect(typed[2].raw, '1. 编号\n1. 二');
    expect(joinMarkdownBlocks(blocks), contains('- a\n- b\n  - c'));
  });

  test('多行任务块按块内序号切换，只改对应的那一行', () {
    const raw = '- [ ] 一\n- [x] 二';
    expect(toggleTaskRawAt(raw, 0, true), '- [x] 一\n- [x] 二');
    expect(toggleTaskRawAt(raw, 1, false), '- [ ] 一\n- [ ] 二');
    expect(toggleTaskRawAt(raw, 2, false), raw);
    expect(toggleTaskRawAt(raw, -1, false), raw);
    expect(toggleTaskRawAt('- 普通列表', 0, true), '- 普通列表');
  });

  test('按出现顺序切换正文里的第 N 个任务项，代码块里的不算', () {
    const source = '- [ ] 一\n- [x] 二\n```\n- [ ] 代码里\n```\n- [ ] 三';
    expect(toggleTaskAtIndex(source, 0, true), contains('- [x] 一'));
    expect(toggleTaskAtIndex(source, 1, false), contains('- [ ] 二'));
    expect(
      toggleTaskAtIndex(source, 2, true),
      '- [ ] 一\n- [x] 二\n```\n- [ ] 代码里\n```\n- [x] 三',
    );
    expect(toggleTaskAtIndex(source, 3, true), isNull);
    expect(toggleTaskAtIndex('- 普通列表', 0, true), isNull);
  });

  test('extractHeadings 提取多级标题并清洗行内标记（B17）', () {
    const source =
        '# 一级标题\n\n正文\n\n'
        '## **加粗** 与 [链接](https://example.com)\n\n'
        '```\n# 代码里的井号\n```\n\n'
        '> # 引用里的井号\n\n'
        '### `代码` ~~删除~~ ##\n\n'
        '# ';
    final blocks = splitMarkdownBlocks(source);
    final headings = extractHeadings(source);
    expect(headings.map((h) => h.level).toList(), [1, 2, 3, 1]);
    expect(
      headings.map((h) => h.text).toList(),
      ['一级标题', '加粗 与 链接', '代码 删除', ''],
    );
    for (final heading in headings) {
      expect(blocks[heading.blockIndex].type, 'heading');
      expect(
        blocks[heading.blockIndex].raw,
        startsWith('${'#' * heading.level} '),
      );
    }
    expect(
      extractHeadings('只有正文\n\n> 引用里的 # 号\n\n```\n# 代码\n```'),
      isEmpty,
    );
    expect(extractHeadings(''), isEmpty);
  });

  test('extractHeadings 保留语言名里的井号并忽略重复/图片标题差异（B17）', () {
    const source =
        '# C# 入门\n\n'
        '## F# 与 .NET ##\n\n'
        '### ![图标](slipbook-file://icon) **同名标题**\n\n'
        '## 同名标题\n\n'
        '#### 没有闭合井号###\n\n'
        '~~~\n# 波浪线代码块里的井号\n~~~';
    final headings = extractHeadings(source);
    expect(
      headings.map((h) => h.text).toList(),
      ['C# 入门', 'F# 与 .NET', '图标 同名标题', '同名标题', '没有闭合井号###'],
    );
    expect(headings.map((h) => h.level).toList(), [1, 2, 3, 2, 4]);
    expect(
      headings.map((h) => h.blockIndex).toSet().length,
      headings.length,
      reason: '重复标题应各自保留独立块下标，目录点击才能跳到不同位置',
    );
  });
}
