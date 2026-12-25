String _two(int n) => n.toString().padLeft(2, '0');

String dateKey(DateTime value) {
  final d = value.toLocal();
  return '${d.year}-${_two(d.month)}-${_two(d.day)}';
}

String formatTime(DateTime value) {
  final d = value.toLocal();
  return '${_two(d.hour)}:${_two(d.minute)}';
}

String formatDateLabel(DateTime value) {
  final d = value.toLocal();
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final date = DateTime(d.year, d.month, d.day);
  final diff = today.difference(date).inDays;
  if (diff == 0) return '今天';
  if (diff == 1) return '昨天';
  if (d.year == now.year) return '${d.month}月${d.day}日';
  return '${d.year}年${d.month}月${d.day}日';
}

String formatDateLabelFromKey(String key) {
  final parts = key.split('-');
  if (parts.length != 3) return key;
  final year = int.tryParse(parts[0]);
  final month = int.tryParse(parts[1]);
  final day = int.tryParse(parts[2]);
  if (year == null || month == null || day == null) return key;
  return formatDateLabel(DateTime(year, month, day));
}

String formatFullDate(DateTime value) {
  final d = value.toLocal();
  final now = DateTime.now();
  final time = '${_two(d.hour)}:${_two(d.minute)}';
  if (d.year == now.year) return '${d.month}月${d.day}日 $time';
  return '${d.year}年${d.month}月${d.day}日 $time';
}

/// 卡片摘要只取肉眼能读的纯文字，避免把 Markdown 符号带进列表。
String plainText(String markdown) {
  var text = markdown;
  text = text.replaceAll(RegExp(r'```[\s\S]*?```'), ' ');
  text = text.replaceAllMapped(RegExp(r'`([^`]*)`'), (m) => m.group(1) ?? '');
  text = text.replaceAllMapped(
    RegExp(r'!\[([^\]]*)\]\([^)]*\)'),
    (m) => m.group(1) ?? '',
  );
  text = text.replaceAllMapped(
    RegExp(r'\[([^\]]*)\]\([^)]*\)'),
    (m) => m.group(1) ?? '',
  );
  text = text.replaceAll(RegExp(r'^\s{0,3}#{1,6}\s*', multiLine: true), '');
  text = text.replaceAll(RegExp(r'^\s{0,3}>\s?', multiLine: true), '');
  text = text.replaceAll(
    RegExp(r'^\s{0,3}(?:[-*+]|\d+\.)\s+', multiLine: true),
    '',
  );
  text = text.replaceAll(
    RegExp(r'^\s{0,3}(?:---+|\*\*\*+)\s*$', multiLine: true),
    ' ',
  );
  text = text.replaceAll(RegExp(r'<[^>]+>'), ' ');
  text = text.replaceAll(RegExp(r'[*_~]{1,3}'), '');
  text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  return text;
}

String snippetOf(String markdown, {int max = 90}) {
  final text = plainText(markdown);
  if (text.length <= max) return text;
  return '${text.substring(0, max)}…';
}

String countLabel(int n, String unit) => '$n $unit';
