/// 把 Markdown 正文拆成可独立渲染、独立编辑的块。
///
/// 块类型只用于编辑器内部的光标/工具栏行为，不进入数据模型。
class MarkdownBlock {
  const MarkdownBlock({required this.raw, required this.type});

  final String raw;
  final String type;

  bool get isTask => type == 'task';
  bool get isList => type == 'bullet' || type == 'task' || type == 'ordered';
  bool get isAtomic =>
      type == 'code' || type == 'table' || type == 'image' || type == 'hr';

  factory MarkdownBlock.fromRaw(String raw) =>
      MarkdownBlock(raw: raw, type: parseBlockType(raw));
}

/// 从详情页预览恢复编辑页滚动位置时的正文块锚点（B13）。
class MarkdownScrollAnchor {
  const MarkdownScrollAnchor({
    required this.blockIndex,
    required this.blockRaw,
    this.blockOffset = 0,
  });

  /// splitMarkdownBlocks 的下标。
  final int blockIndex;

  /// 该块原文，草稿改写后用于兜底匹配。
  final String blockRaw;

  /// 0..1，视口顶部落在该块内的比例。
  final double blockOffset;
}

/// 大纲目录里的一个标题条目（B17）。
class MarkdownHeading {
  const MarkdownHeading({
    required this.blockIndex,
    required this.level,
    required this.text,
  });

  final int blockIndex;
  final int level;
  final String text;
}

/// 提取正文中的 Markdown 标题，生成可折叠大纲目录（B17）。
/// [MarkdownHeading.blockIndex] 与 splitMarkdownBlocks 的下标对齐。
List<MarkdownHeading> extractHeadings(String source) {
  final blocks = splitMarkdownBlocks(source);
  final headings = <MarkdownHeading>[];
  final headingRe = RegExp(r'^ {0,3}(#{1,6})\s+(.*)$');
  for (var i = 0; i < blocks.length; i++) {
    final block = blocks[i];
    if (block.type != 'heading') continue;
    final match = headingRe.firstMatch(block.raw);
    if (match == null) continue;
    final level = match.group(1)!.length;
    final text = _cleanHeadingText(match.group(2) ?? '');
    headings.add(MarkdownHeading(blockIndex: i, level: level, text: text));
  }
  return headings;
}

/// 清洗标题里的行内标记：图片取 alt、链接取文本，去掉加粗/斜体/代码/删除线/尾部 #。
String _cleanHeadingText(String raw) {
  var text = raw;
  text = text.replaceAllMapped(
    RegExp(r'!\[([^\]]*)\]\([^)]*\)'),
    (match) => match.group(1) ?? '',
  );
  text = text.replaceAllMapped(
    RegExp(r'\[([^\]]*)\]\([^)]*\)'),
    (match) => match.group(1) ?? '',
  );
  text = text
      .replaceAll('**', '')
      .replaceAll('__', '')
      .replaceAll('~~', '')
      .replaceAll('`', '')
      .replaceAll('*', '');
  // CommonMark 的 ATX 闭合井号前必须有空白，避免把 “C#” / “F#” 误删成 “C” / “F”。
  text = text.replaceAll(RegExp(r'\s+#+\s*$'), '');
  return text.trim();
}

bool isMarkdownBlockStart(List<String> lines, int index) {
  final line = lines[index];
  if (line.trim().isEmpty) return true;
  if (RegExp(r'^ {0,3}(```+|~~~+)').hasMatch(line)) return true;
  if (RegExp(r'^#{1,6}\s+').hasMatch(line)) return true;
  if (RegExp(r'^\s{0,3}([-*_])(?:\s*\1){2,}\s*$').hasMatch(line)) return true;
  if (RegExp(r'^\s{0,3}>\s?').hasMatch(line)) return true;
  if (RegExp(r'^\s*(?:[-*+]|\d+\.)\s+').hasMatch(line)) return true;
  if (RegExp(r'^!\[[^\]]*\]\([^)\s]+\)\s*$').hasMatch(line.trim())) return true;
  if (line.contains('|') &&
      index + 1 < lines.length &&
      RegExp(r'^\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)+\|?\s*$')
          .hasMatch(lines[index + 1])) {
    return true;
  }
  return false;
}

/// 正文统一字号与行距：详情页渲染、原文视图、编辑页逐块排版共用，
/// 保证预览与编辑一致（B15 收紧行距，1.75 → 1.6）。
const double markdownBodyFontSize = 16;
const double markdownBodyLineHeight = 1.6;

/// 渲染页里一个空行/空格行占用的高度（与正文 16px × 1.6 行高一致）。
const double markdownBlankLineHeight =
    markdownBodyFontSize * markdownBodyLineHeight;

/// 去掉块首的 Markdown 标记，只留下可见正文（用于判断是否只有标记）。
String plainMarkdownContent(String type, String raw) {
  if (type == 'task') return taskContent(raw);
  if (type == 'heading') {
    return raw.replaceFirst(RegExp(r'^\s{0,3}#{1,6}\s*'), '');
  }
  if (type == 'bullet') return raw.replaceFirst(RegExp(r'^\s*[-*+]\s+'), '');
  if (type == 'ordered') return raw.replaceFirst(RegExp(r'^\s*\d+\.\s+'), '');
  if (type == 'quote') return raw.replaceFirst(RegExp(r'^\s{0,3}>\s?'), '');
  return raw;
}

/// 只有标记没有正文的块（如 `# `、`## `、`- `、`1. `、`> `）。
bool isMarkerOnlyBlock(MarkdownBlock block) {
  if (block.isAtomic) return false;
  if (block.type == 'paragraph' || block.type == 'task') return false;
  if (block.raw.trim().isEmpty) return false;
  return plainMarkdownContent(block.type, block.raw).trim().isEmpty;
}

/// 只有标记的块在渲染态按对应样式留出空行高度，不显示标记字符。
double markerOnlyBlockHeight(MarkdownBlock block) {
  if (block.type == 'heading') {
    final level =
        RegExp(r'^\s{0,3}(#{1,6})').firstMatch(block.raw)?.group(1)?.length ?? 1;
    final size = switch (level) {
      1 => 25.0,
      2 => 21.0,
      3 => 18.0,
      4 => 16.0,
      5 => 15.0,
      _ => 14.0,
    };
    final height = switch (level) {
      1 => 1.35,
      2 => 1.4,
      3 => 1.45,
      _ => 1.5,
    };
    return size * height;
  }
  if (block.type == 'quote') return 16 * 1.65;
  return markdownBlankLineHeight;
}

String parseBlockType(String raw) {
  final s = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final lines = s.split('\n');
  final first = lines.isEmpty ? '' : lines.first;
  if (RegExp(r'^ {0,3}(```+|~~~+)').hasMatch(first)) return 'code';
  if (RegExp(r'^#{1,6}\s+').hasMatch(first)) return 'heading';
  final listType = listLineType(first);
  if (listType.isNotEmpty) return listType;
  if (RegExp(r'^\s{0,3}>\s?').hasMatch(first)) return 'quote';
  if (RegExp(r'^\s{0,3}([-*_])(?:\s*\1){2,}\s*$').hasMatch(first)) {
    return 'hr';
  }
  if (first.contains('|') &&
      lines.length > 1 &&
      RegExp(r'^\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)+\|?\s*$')
          .hasMatch(lines[1])) {
    return 'table';
  }
  if (RegExp(r'^!\[[^\]]*\]\([^)\s]+\)\s*$').hasMatch(s.trim())) return 'image';
  return 'paragraph';
}

/// 单行列表项的类型：`task`（任务）/ `bullet`（无序）/ `ordered`（有序）；
/// 不是列表行返回空串。注意任务项本身也符合无序列表的写法，必须先判任务。
String listLineType(String line) {
  if (RegExp(r'^\s*[-*+]\s+\[[ xX]\]\s+').hasMatch(line)) return 'task';
  if (RegExp(r'^\s*[-*+]\s+').hasMatch(line)) return 'bullet';
  if (RegExp(r'^\s*\d+\.\s+').hasMatch(line)) return 'ordered';
  return '';
}

List<MarkdownBlock> splitMarkdownBlocks(String source) {
  if (source.isEmpty) return <MarkdownBlock>[];
  final lines = source
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .split('\n');
  final blocks = <MarkdownBlock>[];
  var i = 0;
  while (i < lines.length) {
    final line = lines[i];
    if (line.trim().isEmpty) {
      // 纯空白行原样保留（只有真正空行才是空串），否则用空格排版的缩进/空行会被吞掉。
      blocks.add(MarkdownBlock(raw: line, type: 'paragraph'));
      i++;
      continue;
    }
    final fence = RegExp(r'^ {0,3}(```+|~~~+)').firstMatch(line);
    if (fence != null) {
      final marker = fence.group(1)!;
      final arr = <String>[line];
      final closeRe = RegExp(
        '^ {0,3}${RegExp.escape(marker[0])}{${marker.length},}[ \\t]*\$',
      );
      i++;
      while (i < lines.length && !closeRe.hasMatch(lines[i])) {
        arr.add(lines[i]);
        i++;
      }
      if (i < lines.length) {
        arr.add(lines[i]);
        i++;
      }
      blocks.add(MarkdownBlock(raw: arr.join('\n'), type: 'code'));
      continue;
    }
    if (RegExp(r'^#{1,6}\s+').hasMatch(line)) {
      blocks.add(MarkdownBlock(raw: line, type: 'heading'));
      i++;
      continue;
    }
    if (RegExp(r'^\s{0,3}([-*_])(?:\s*\1){2,}\s*$').hasMatch(line)) {
      blocks.add(MarkdownBlock(raw: line, type: 'hr'));
      i++;
      continue;
    }
    if (line.contains('|') &&
        i + 1 < lines.length &&
        RegExp(r'^\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)+\|?\s*$')
            .hasMatch(lines[i + 1])) {
      final table = <String>[line, lines[i + 1]];
      i += 2;
      while (i < lines.length &&
          lines[i].trim().isNotEmpty &&
          lines[i].contains('|')) {
        table.add(lines[i]);
        i++;
      }
      blocks.add(MarkdownBlock(raw: table.join('\n'), type: 'table'));
      continue;
    }
    if (RegExp(r'^\s{0,3}>\s?').hasMatch(line)) {
      final quote = <String>[line];
      i++;
      while (i < lines.length && RegExp(r'^\s{0,3}>\s?').hasMatch(lines[i])) {
        quote.add(lines[i]);
        i++;
      }
      blocks.add(MarkdownBlock(raw: quote.join('\n'), type: 'quote'));
      continue;
    }
    // 同类型连续的列表行合成一块（与整篇渲染时同属一个 <ul>/<ol> 的结构一致）：
    // `- a\n- b` 一块、`- [ ] a\n- [x] b` 一块；类型变了或遇到空行才断开。
    final listType = listLineType(line);
    if (listType.isNotEmpty) {
      final arr = <String>[line];
      i++;
      while (i < lines.length && listLineType(lines[i]) == listType) {
        arr.add(lines[i]);
        i++;
      }
      blocks.add(MarkdownBlock(raw: arr.join('\n'), type: listType));
      continue;
    }
    final para = <String>[line];
    i++;
    while (i < lines.length &&
        lines[i].trim().isNotEmpty &&
        !isMarkdownBlockStart(lines, i)) {
      para.add(lines[i]);
      i++;
    }
    final raw = para.join('\n');
    blocks.add(MarkdownBlock.fromRaw(raw));
  }
  return blocks;
}

String joinMarkdownBlocks(List<MarkdownBlock> blocks) =>
    blocks.map((block) => block.raw).join('\n');

String taskContent(String raw) =>
    raw.replaceFirst(RegExp(r'^\s*[-*+]\s+\[[ xX]\]\s+'), '');

bool taskChecked(String raw) =>
    RegExp(r'^\s*[-*+]\s+\[[xX]\]\s+').hasMatch(raw);

String toggleTaskRaw(String raw, bool checked) {
  final match = RegExp(r'^(\s*[-*+]\s+\[)[ xX](\])').firstMatch(raw);
  if (match == null) return raw;
  return raw.replaceRange(
    match.start,
    match.end,
    '${match.group(1)}${checked ? 'x' : ' '}]',
  );
}

/// 切换一个（可能多行的）任务块里第 [taskIndex] 个任务项；找不到返回原样。
String toggleTaskRawAt(String raw, int taskIndex, bool checked) {
  if (taskIndex < 0) return raw;
  final lines = raw.split('\n');
  var seen = 0;
  for (var i = 0; i < lines.length; i++) {
    if (listLineType(lines[i]) != 'task') continue;
    if (seen == taskIndex) {
      lines[i] = toggleTaskRaw(lines[i], checked);
      return lines.join('\n');
    }
    seen++;
  }
  return raw;
}

/// 切换正文里第 [index] 个任务项（按渲染顺序）的勾选状态；找不到返回 null。
String? toggleTaskAtIndex(String source, int index, bool checked) {
  if (index < 0) return null;
  final blocks = splitMarkdownBlocks(source);
  var seen = 0;
  for (var i = 0; i < blocks.length; i++) {
    final block = blocks[i];
    if (block.type != 'task') continue;
    final lines = block.raw.split('\n');
    for (var j = 0; j < lines.length; j++) {
      if (listLineType(lines[j]) != 'task') continue;
      if (seen == index) {
        lines[j] = toggleTaskRaw(lines[j], checked);
        blocks[i] = MarkdownBlock(raw: lines.join('\n'), type: 'task');
        return joinMarkdownBlocks(blocks);
      }
      seen++;
    }
  }
  return null;
}

/// 当前块按回车后，新块应继承的前缀。
String? nextBlockPrefix(String type) {
  return switch (type) {
    'bullet' => '- ',
    'task' => '- [ ] ',
    'ordered' => '1. ',
    'quote' => '> ',
    _ => null,
  };
}

/// 结构化表格：用于编辑表格块，最终仍序列化为标准 Markdown 表格。
class MarkdownTable {
  MarkdownTable({
    required this.headers,
    required this.alignments,
    required this.rows,
  });

  /// Markdown 表格单元格两端的普通空格用不换行空格暂存，
  /// 避免序列化时被 `trim()` 吞掉，再次解析时再还原。
  static const String _edgeSpace = '\u00A0';

  final List<String> headers;
  final List<String> alignments;
  final List<List<String>> rows;

  static List<String> _splitRow(String line) {
    var text = line.trim();
    if (text.startsWith('|')) text = text.substring(1);
    if (text.endsWith('|')) text = text.substring(0, text.length - 1);
    return text
        .split('|')
        .map((cell) => _trimCellPadding(cell).replaceAll(_edgeSpace, ' '))
        .toList();
  }

  static String _trimCellPadding(String value) => value
      .replaceFirst(RegExp(r'^[ \t]+'), '')
      .replaceFirst(RegExp(r'[ \t]+$'), '');

  static bool _isSeparator(String line) {
    final trimmed = line.trim();
    if (!trimmed.contains('-')) return false;
    return RegExp(r'^\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)+\|?\s*$')
        .hasMatch(trimmed);
  }

  factory MarkdownTable.parse(String raw) {
    final lines = raw
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty && line.contains('|'))
        .toList();
    if (lines.isEmpty) {
      return MarkdownTable(
        headers: ['列 1', '列 2'],
        alignments: ['left', 'left'],
        rows: [
          ['', ''],
        ],
      );
    }
    var headers = _splitRow(lines.first);
    var start = 1;
    var alignments = List<String>.filled(headers.length, 'left');
    if (lines.length > 1 && _isSeparator(lines[1])) {
      final sep = _splitRow(lines[1]);
      alignments = List.generate(headers.length, (index) {
        final cell = index < sep.length ? sep[index] : '---';
        final left = cell.startsWith(':');
        final right = cell.endsWith(':');
        if (left && right) return 'center';
        if (right) return 'right';
        return 'left';
      });
      start = 2;
    }
    final dataRows = <List<String>>[];
    for (var i = start; i < lines.length; i++) {
      if (_isSeparator(lines[i])) continue;
      final cells = _splitRow(lines[i]);
      while (cells.length < headers.length) {
        cells.add('');
      }
      if (cells.length > headers.length) {
        cells.removeRange(headers.length, cells.length);
      }
      dataRows.add(List<String>.of(cells));
    }
    if (headers.isEmpty) headers = ['列 1'];
    if (alignments.length < headers.length) {
      alignments = [
        ...alignments,
        ...List<String>.filled(headers.length - alignments.length, 'left'),
      ];
    }
    return MarkdownTable(
      headers: headers,
      alignments: alignments,
      rows: dataRows,
    );
  }

  static String _clean(String value) {
    final flat = value.replaceAll('|', '｜').replaceAll('\n', ' ');
    var start = 0;
    while (start < flat.length && flat.codeUnitAt(start) == 0x20) {
      start++;
    }
    var end = flat.length;
    while (end > start && flat.codeUnitAt(end - 1) == 0x20) {
      end--;
    }
    String encodeEdge(String text) => text.replaceAll(' ', _edgeSpace);
    return '${encodeEdge(flat.substring(0, start))}'
        '${flat.substring(start, end)}'
        '${encodeEdge(flat.substring(end))}';
  }

  String toMarkdown() {
    if (headers.isEmpty) return '';
    String marker(String alignment) => switch (alignment) {
      'center' => ':---:',
      'right' => '---:',
      _ => '---',
    };
    final buffer = StringBuffer();
    buffer.writeln('| ${headers.map(_clean).join(' | ')} |');
    buffer.writeln(
      '| ${List.generate(headers.length, (i) => marker(alignments[i])).join(' | ')} |',
    );
    for (final row in rows) {
      final cells = List.generate(
        headers.length,
        (i) => _clean(i < row.length ? row[i] : ''),
      );
      buffer.writeln('| ${cells.join(' | ')} |');
    }
    return buffer.toString().trimRight();
  }

  void addRow() {
    insertRow(rows.length);
  }

  void insertRow(int index) {
    final at = index.clamp(0, rows.length);
    rows.insert(at, List<String>.filled(headers.length, '', growable: true));
  }

  bool removeRow([int? index]) {
    final at = index ?? rows.length - 1;
    if (at < 0 || at >= rows.length) return false;
    rows.removeAt(at);
    return true;
  }

  void addColumn() {
    insertColumn(headers.length);
  }

  void insertColumn(int index) {
    final at = index.clamp(0, headers.length);
    headers.insert(at, '新列');
    alignments.insert(at, 'left');
    for (final row in rows) {
      row.insert(at, '');
    }
  }

  bool removeColumn([int? index]) {
    final at = index ?? headers.length - 1;
    if (at < 0 || at >= headers.length) return false;
    headers.removeAt(at);
    alignments.removeAt(at);
    for (final row in rows) {
      if (at < row.length) row.removeAt(at);
    }
    return true;
  }

  void setAlignment(int column, String alignment) {
    if (column < 0 || column >= alignments.length) return;
    alignments[column] = switch (alignment) {
      'center' || 'right' => alignment,
      _ => 'left',
    };
  }

  void setHeader(int column, String value) {
    if (column < 0 || column >= headers.length) return;
    headers[column] = value;
  }

  void setCell(int row, int column, String value) {
    if (row < 0 || row >= rows.length) return;
    if (column < 0 || column >= headers.length) return;
    rows[row][column] = value;
  }
}
