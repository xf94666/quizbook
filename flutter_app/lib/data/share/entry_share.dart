import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../models/entry.dart';

/// 局域网发送应用内条目时使用的轻量交换格式。
///
/// 它不是数据库迁移包：只发送标题、正文、分类、标签和时间，
/// 关联资料需要作为单独的文件另行发送。
class EntrySharePayload {
  const EntrySharePayload({
    required this.title,
    required this.body,
    required this.category,
    required this.tags,
    required this.createdAt,
    required this.updatedAt,
    this.history = const [],
  });

  static const String format = 'slipbook.entry';
  static const int version = 1;
  static const String extension = '.slipbook-entry';

  final String title;
  final String body;
  final String category;
  final List<String> tags;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<EntryHistory> history;

  factory EntrySharePayload.fromEntry(Entry entry) => EntrySharePayload(
    title: entry.title,
    body: entry.body,
    category: entry.category,
    tags: [...entry.tags],
    createdAt: entry.createdAt,
    updatedAt: entry.updatedAt,
    history: [...entry.history],
  );

  Map<String, Object?> toJson() => {
    'format': format,
    'version': version,
    'title': title,
    'body': body,
    'category': category,
    'tags': tags,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'history': history.map((item) => item.toJson()).toList(),
  };

  static EntrySharePayload? tryParse(String source) {
    try {
      final decoded = jsonDecode(source);
      if (decoded is! Map) return null;
      if ('${decoded['format'] ?? ''}' != format) return null;
      if ((decoded['version'] as num?)?.toInt() != version) return null;
      final rawTags = decoded['tags'];
      final rawHistory = decoded['history'];
      final history = <EntryHistory>[];
      if (rawHistory is List) {
        for (final raw in rawHistory) {
          if (raw is Map) {
            try {
              history.add(EntryHistory.fromJson(Map<String, dynamic>.from(raw)));
            } catch (_) {
              // 单条历史损坏时跳过，不影响整个条目导入。
            }
          }
        }
      }
      return EntrySharePayload(
        title: '${decoded['title'] ?? ''}',
        body: '${decoded['body'] ?? ''}',
        category: '${decoded['category'] ?? ''}',
        tags: rawTags is List
            ? rawTags
                  .map((tag) => '$tag')
                  .where((tag) => tag.isNotEmpty)
                  .toList()
            : const [],
        createdAt:
            DateTime.tryParse('${decoded['createdAt'] ?? ''}') ??
            DateTime.now(),
        updatedAt:
            DateTime.tryParse('${decoded['updatedAt'] ?? ''}') ??
            DateTime.now(),
        history: history,
      );
    } catch (_) {
      return null;
    }
  }

  Entry toEntry({DateTime? now}) {
    return Entry(
      id: 'shared_${const Uuid().v4()}',
      title: title,
      body: body,
      category: category,
      tags: [...tags]..sort(),
      linkedFileIds: const [],
      createdAt: createdAt,
      updatedAt: updatedAt,
      history: [...history],
    );
  }

  static bool isEntryShareName(String name) =>
      name.toLowerCase().endsWith(extension);

  static Future<File> writeTempFile(Entry entry) async {
    final directory = await getTemporaryDirectory();
    final safeTitle = _safeName(entry.displayTitle);
    final file = File(
      p.join(
        directory.path,
        '$safeTitle-${DateTime.now().millisecondsSinceEpoch}$extension',
      ),
    );
    await file.writeAsString(
      jsonEncode(EntrySharePayload.fromEntry(entry).toJson()),
      flush: true,
    );
    return file;
  }

  static String _safeName(String value) {
    final clean = value.replaceAll(RegExp(r'[\\/:*?"<>|\r\n]'), '_').trim();
    return clean.isEmpty ? '未命名条目' : clean;
  }
}
