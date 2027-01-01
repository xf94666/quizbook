import 'package:flutter/widgets.dart';

/// 对 Markdown 源文本做“在光标处插入 / 包住选区”的小工具。
/// 所有方法都可单独测试，不依赖界面。
class MarkdownEditing {
  const MarkdownEditing._();

  static int _clamp(int value, int max) =>
      value < 0 ? 0 : (value > max ? max : value);

  static void _apply(
    TextEditingController controller,
    String text,
    int selectionBase,
    int selectionExtent,
  ) {
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection(
        baseOffset: _clamp(selectionBase, text.length),
        extentOffset: _clamp(selectionExtent, text.length),
      ),
      composing: TextRange.empty,
    );
  }

  static void wrap(
    TextEditingController controller,
    String before,
    String after, {
    String placeholder = '文字',
  }) {
    final value = controller.value;
    final text = value.text;
    final selection = value.selection;
    final start = selection.isValid
        ? _clamp(selection.start, text.length)
        : text.length;
    final end = selection.isValid
        ? _clamp(selection.end, text.length)
        : text.length;
    final selected = text.substring(start, end);
    final token = selected.isEmpty ? placeholder : selected;
    final replacement = '$before$token$after';
    final next = text.replaceRange(start, end, replacement);
    final tokenStart = start + before.length;
    _apply(controller, next, tokenStart, tokenStart + token.length);
  }

  static void insert(
    TextEditingController controller,
    String content, {
    int? selectionOffset,
  }) {
    final value = controller.value;
    final text = value.text;
    final selection = value.selection;
    final start = selection.isValid
        ? _clamp(selection.start, text.length)
        : text.length;
    final end = selection.isValid
        ? _clamp(selection.end, text.length)
        : text.length;
    final next = text.replaceRange(start, end, content);
    final offset = start + (selectionOffset ?? content.length);
    _apply(controller, next, offset, offset);
  }

  /// 在选区覆盖的每一行行首加前缀；选区为空时只处理当前行。
  static void prefixLines(
    TextEditingController controller,
    String prefix, {
    String Function(int index)? prefixBuilder,
  }) {
    final value = controller.value;
    final text = value.text;
    final selection = value.selection;
    final start = selection.isValid
        ? _clamp(selection.start, text.length)
        : text.length;
    final end = selection.isValid
        ? _clamp(selection.end, text.length)
        : text.length;
    final lineStart = start == 0 ? 0 : text.lastIndexOf('\n', start - 1) + 1;
    final nextBreak = text.indexOf('\n', end);
    final lineEnd = nextBreak == -1 ? text.length : nextBreak;
    final block = text.substring(lineStart, lineEnd);
    final lines = block.split('\n');
    final changed = <String>[];
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final marker = prefixBuilder?.call(i) ?? prefix;
      changed.add(line.startsWith(marker) ? line : '$marker$line');
    }
    final replacement = changed.join('\n');
    final next = text.replaceRange(lineStart, lineEnd, replacement);
    _apply(
      controller,
      next,
      lineStart + replacement.length,
      lineStart + replacement.length,
    );
  }

  static void block(
    TextEditingController controller,
    String content, {
    int? cursorOffset,
  }) {
    final value = controller.value;
    final text = value.text;
    final selection = value.selection;
    final start = selection.isValid
        ? _clamp(selection.start, text.length)
        : text.length;
    final end = selection.isValid
        ? _clamp(selection.end, text.length)
        : text.length;
    final needsLeading = start > 0 && text[start - 1] != '\n';
    final needsTrailing = end < text.length && text[end] != '\n';
    final prefix = needsLeading ? '\n' : '';
    final suffix = needsTrailing ? '\n' : '\n';
    final insertText = '$prefix$content$suffix';
    final next = text.replaceRange(start, end, insertText);
    final offset = start + prefix.length + (cursorOffset ?? content.length);
    _apply(controller, next, offset, offset);
  }

  static void heading(TextEditingController controller, int level) {
    prefixLines(controller, '${'#' * level} ');
  }

  /// 当前光标所在行的标题级别；普通正文返回 0。
  static int headingLevelAt(TextEditingController controller) {
    final value = controller.value;
    final text = value.text;
    final offset = value.selection.isValid
        ? _clamp(value.selection.start, text.length)
        : text.length;
    final lineStart = offset == 0 ? 0 : text.lastIndexOf('\n', offset - 1) + 1;
    final lineEnd = text.indexOf('\n', offset);
    final line = text.substring(
      lineStart,
      lineEnd == -1 ? text.length : lineEnd,
    );
    final match = RegExp(r'^(#{1,6})\s+').firstMatch(line);
    return match == null ? 0 : match.group(1)!.length;
  }

  /// 当前行按“正文 → H1 → … → H6 → 正文”循环。
  static void cycleHeading(TextEditingController controller) {
    final value = controller.value;
    final text = value.text;
    final selection = value.selection;
    final start = selection.isValid
        ? _clamp(selection.start, text.length)
        : text.length;
    final lineStart = start == 0 ? 0 : text.lastIndexOf('\n', start - 1) + 1;
    final lineEnd = text.indexOf('\n', start);
    final end = lineEnd == -1 ? text.length : lineEnd;
    final line = text.substring(lineStart, end);
    final match = RegExp(r'^(#{1,6})\s+').firstMatch(line);
    final oldLevel = match == null ? 0 : match.group(1)!.length;
    final nextLevel = oldLevel == 0 ? 1 : (oldLevel >= 6 ? 0 : oldLevel + 1);
    final oldPrefix = match?.group(0)!.length ?? 0;
    final newPrefix = nextLevel == 0 ? '' : '${'#' * nextLevel} ';
    final nextLine = '$newPrefix${line.substring(oldPrefix)}';
    final next = text.replaceRange(lineStart, end, nextLine);
    final caret =
        lineStart +
        newPrefix.length +
        (start - lineStart - oldPrefix)
            .clamp(0, line.length - oldPrefix)
            .toInt();
    _apply(controller, next, caret, caret);
  }

  static void bulletList(TextEditingController controller) {
    prefixLines(controller, '- ');
  }

  static void numberedList(TextEditingController controller) {
    prefixLines(controller, '1. ', prefixBuilder: (index) => '${index + 1}. ');
  }

  static void taskList(TextEditingController controller) {
    prefixLines(controller, '- [ ] ');
  }

  static void quote(TextEditingController controller) {
    prefixLines(controller, '> ');
  }

  static void bold(TextEditingController controller) {
    wrap(controller, '**', '**', placeholder: '重点');
  }

  static void italic(TextEditingController controller) {
    wrap(controller, '*', '*', placeholder: '强调');
  }

  static void strikethrough(TextEditingController controller) {
    wrap(controller, '~~', '~~', placeholder: '删除线');
  }

  static void inlineCode(TextEditingController controller) {
    wrap(controller, '`', '`', placeholder: 'code');
  }

  static void link(TextEditingController controller) {
    wrap(controller, '[', '](https://)', placeholder: '链接文字');
  }

  /// 插入指向本设备另一条文档的 Markdown 链接（#25）。
  static void documentLink(
    TextEditingController controller, {
    required String title,
    required String entryId,
  }) {
    final trimmed = title.trim();
    final label = (trimmed.isEmpty ? '无标题' : trimmed).replaceAllMapped(
      RegExp(r'([\\\[\]])'),
      (match) => '\\${match[0]}',
    );
    insert(controller, '[$label](slipbook-entry://$entryId)');
  }

  static void image(TextEditingController controller) {
    wrap(controller, '![', '](https://)', placeholder: '图片说明');
  }

  static void codeBlock(TextEditingController controller) {
    block(controller, '```\n\n```', cursorOffset: 4);
  }

  static void table(TextEditingController controller) {
    block(
      controller,
      '| 列 1 | 列 2 |\n| --- | --- |\n| 内容 | 内容 |',
      cursorOffset: 2,
    );
  }

  static void divider(TextEditingController controller) {
    block(controller, '---');
  }

  static void time(TextEditingController controller) {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    insert(
      controller,
      '${now.year}-${two(now.month)}-${two(now.day)} ${two(now.hour)}:${two(now.minute)}',
    );
  }
}
