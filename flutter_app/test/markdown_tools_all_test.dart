import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:slipbook/features/editor/markdown_blocks.dart';
import 'package:slipbook/features/editor/markdown_editing.dart';

String apply(void Function(TextEditingController controller) tool) {
  final controller = TextEditingController();
  tool(controller);
  final result = controller.text;
  controller.dispose();
  return result;
}

void main() {
  test('工具栏所有工具生成的 Markdown 都能被分块解析', () {
    expect(apply(MarkdownEditing.bold), contains('**'));
    expect(apply(MarkdownEditing.italic), contains('*'));
    expect(apply(MarkdownEditing.strikethrough), contains('~~'));
    expect(apply(MarkdownEditing.inlineCode), contains('`'));
    expect(apply(MarkdownEditing.link), contains('](https://)'));
    expect(apply(MarkdownEditing.image), startsWith('!['));
    expect(apply((c) => MarkdownEditing.heading(c, 1)), startsWith('# '));
    expect(apply((c) => MarkdownEditing.heading(c, 2)), startsWith('## '));
    expect(apply(MarkdownEditing.bulletList), startsWith('- '));
    expect(apply(MarkdownEditing.taskList), startsWith('- [ ] '));
    expect(apply(MarkdownEditing.numberedList), startsWith('1. '));
    expect(apply(MarkdownEditing.quote), startsWith('> '));
    expect(apply(MarkdownEditing.divider), contains('---'));
    expect(
      apply(MarkdownEditing.time),
      matches(RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$')),
    );

    final table = apply(MarkdownEditing.table);
    final tableBlocks = splitMarkdownBlocks(table.trim());
    expect(tableBlocks.length, 1);
    expect(tableBlocks.single.type, 'table');
    expect(tableBlocks.single.raw, contains('| 列 1 | 列 2 |'));

    final code = apply(MarkdownEditing.codeBlock);
    final codeBlocks = splitMarkdownBlocks(code.trim());
    expect(codeBlocks.length, 1);
    expect(codeBlocks.single.type, 'code');
    expect(codeBlocks.single.raw, startsWith('```'));
  });

  test('工具栏插入表格和代码到已有段落时保持完整', () {
    final controller = TextEditingController(text: '开头');
    controller.selection = const TextSelection.collapsed(offset: 2);
    MarkdownEditing.table(controller);
    final blocks = splitMarkdownBlocks(controller.text)
        .where((block) => block.raw.isNotEmpty)
        .toList();
    expect(blocks.map((b) => b.type).toList(), ['paragraph', 'table']);
    expect(blocks.last.raw, contains('| 内容 | 内容 |'));

    final codeController = TextEditingController(text: '开头');
    codeController.selection = const TextSelection.collapsed(offset: 2);
    MarkdownEditing.codeBlock(codeController);
    final codeBlocks = splitMarkdownBlocks(codeController.text)
        .where((block) => block.raw.isNotEmpty)
        .toList();
    expect(codeBlocks.map((b) => b.type).toList(), ['paragraph', 'code']);
  });

  test('本地图片语法作为独立图片块插入并能被解析', () {
    final controller = TextEditingController(text: '开头');
    controller.selection = const TextSelection.collapsed(offset: 2);
    MarkdownEditing.block(controller, '![参考图](slipbook-file://file-1)');
    final blocks = splitMarkdownBlocks(controller.text)
        .where((block) => block.raw.isNotEmpty)
        .toList();
    expect(blocks.map((b) => b.type).toList(), ['paragraph', 'image']);
    expect(blocks.last.raw, '![参考图](slipbook-file://file-1)');
    controller.dispose();
  });

  test('标题工具在正文与 H1–H6 之间循环，并保留光标', () {
    final controller = TextEditingController(text: '小标题');
    controller.selection = const TextSelection.collapsed(offset: 2);

    MarkdownEditing.cycleHeading(controller);
    expect(controller.text, '# 小标题');
    expect(MarkdownEditing.headingLevelAt(controller), 1);
    expect(controller.selection.baseOffset, 4);

    for (var level = 2; level <= 6; level++) {
      MarkdownEditing.cycleHeading(controller);
      expect(
        MarkdownEditing.headingLevelAt(controller),
        level,
        reason: '第 $level 次点击应升到 H$level',
      );
    }
    expect(controller.text, '${'#' * 6} 小标题');

    MarkdownEditing.cycleHeading(controller);
    expect(controller.text, '小标题');
    expect(MarkdownEditing.headingLevelAt(controller), 0);
    controller.dispose();
  });
}
