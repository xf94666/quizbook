import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:slipbook/features/editor/markdown_editing.dart';

void main() {
  test('加粗包住选区并保留选区', () {
    final controller = TextEditingController(text: 'hello');
    controller.selection = const TextSelection(baseOffset: 0, extentOffset: 5);

    MarkdownEditing.bold(controller);

    expect(controller.text, '**hello**');
    expect(controller.selection.start, 2);
    expect(controller.selection.end, 7);
  });

  test('无序列表只给当前行加一次前缀', () {
    final controller = TextEditingController(text: '第一行\n第二行');
    controller.selection = const TextSelection.collapsed(offset: 1);

    MarkdownEditing.bulletList(controller);

    expect(controller.text, '- 第一行\n第二行');
  });

  test('有序列表按行编号', () {
    final controller = TextEditingController(text: '甲\n乙');
    controller.selection = const TextSelection(baseOffset: 0, extentOffset: 3);

    MarkdownEditing.numberedList(controller);

    expect(controller.text, '1. 甲\n2. 乙');
  });

  test('代码块把光标放进围栏内', () {
    final controller = TextEditingController(text: '开头');

    MarkdownEditing.codeBlock(controller);

    expect(controller.text, '开头\n```\n\n```\n');
    expect(controller.selection.baseOffset, 7);
  });

  test('链接使用选中的文字', () {
    final controller = TextEditingController(text: 'SlipBook');
    controller.selection = const TextSelection(baseOffset: 0, extentOffset: 8);

    MarkdownEditing.link(controller);

    expect(controller.text, '[SlipBook](https://)');
  });

  test('插入本设备文档链接时使用条目标题并转义方括号（#25）', () {
    final controller = TextEditingController(text: '开头');
    controller.selection = const TextSelection.collapsed(offset: 2);

    MarkdownEditing.documentLink(
      controller,
      title: '目标 [文档]',
      entryId: 'entry-1',
    );

    expect(controller.text, '开头[目标 \\[文档\\]](slipbook-entry://entry-1)');
    controller.dispose();
  });
}
