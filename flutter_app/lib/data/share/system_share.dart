import 'package:flutter/services.dart';

import '../models/entry.dart';

/// 调系统分享面板（Android 走 `ACTION_SEND` + chooser，可选飞书、微信、邮件等）。
///
/// 桌面端没有统一的系统分享面板，调用会返回 false，
/// 调用方应降级成「复制为 Markdown」或「导出文件」。
class SystemShare {
  static const MethodChannel _channel = MethodChannel('slipbook/share_out');

  static Future<bool> text(String text, {String? subject}) async {
    if (text.trim().isEmpty) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('shareText', {
        'text': text,
        'subject': subject,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 单条条目转 Markdown：标题作为一级标题，正文原样保留。
  static String entryToMarkdown(Entry entry) {
    final buffer = StringBuffer();
    final title = entry.title.trim();
    if (title.isNotEmpty) {
      buffer.writeln('# $title');
      buffer.writeln();
    }
    buffer.write(entry.body);
    final category = entry.category.trim();
    final tags = entry.tags.where((tag) => tag.trim().isNotEmpty).toList();
    if (category.isNotEmpty || tags.isNotEmpty) {
      buffer.writeln();
      buffer.writeln();
      if (category.isNotEmpty) buffer.write('分类：$category');
      if (category.isNotEmpty && tags.isNotEmpty) buffer.write('　');
      if (tags.isNotEmpty) buffer.write('标签：${tags.join(' ')}');
    }
    return buffer.toString().trimRight();
  }

  /// 多条条目用 `---` 分隔，方便整段粘进其他软件。
  static String entriesToMarkdown(List<Entry> entries) {
    if (entries.isEmpty) return '';
    return entries.map(entryToMarkdown).join('\n\n---\n\n');
  }
}