import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../models/entry.dart';
import '../models/entry_template.dart';
import '../models/library_file.dart';
import '../storage/file_store.dart';

/// 生成与旧版 0.7.x 相同的 `data.json + docs/` ZIP，便于备份或再导入。
class DataExporter {
  DataExporter({
    required this.entries,
    required this.files,
    required this.categories,
    this.templates = const [],
    required this.store,
    required this.accountName,
  });

  final List<Entry> entries;
  final List<LibraryFile> files;
  final List<String> categories;
  final List<EntryTemplate> templates;
  final FileStore store;
  final String accountName;

  String get fileName {
    final now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    return 'QuizBook-export-${now.year}${two(now.month)}${two(now.day)}-'
        '${two(now.hour)}${two(now.minute)}.zip';
  }

  Future<Uint8List> build() async {
    final filesById = {for (final file in files) file.id: file};
    final records = <Map<String, Object?>>[];
    for (final entry in entries) {
      // 资料对应的 file_* 条目会在导入时根据 filesCache 自动生成，避免重复。
      if (entry.kind == EntryKind.file &&
          entry.id.startsWith('file_') &&
          entry.linkedFileIds.length == 1) {
        continue;
      }
      final linkedId = entry.linkedFileIds.isEmpty
          ? ''
          : entry.linkedFileIds.first;
      final linked = filesById[linkedId];
      records.add({
        'id': entry.id,
        'title': entry.title,
        'content': entry.body,
        'category': entry.category,
        'tags': entry.tags,
        'paperId': linkedId,
        'paperName': linked?.name ?? '',
        'createdAt': entry.createdAt.toIso8601String(),
        'updatedAt': entry.updatedAt.toIso8601String(),
        'pinned': entry.pinned,
        'history': entry.history.map((item) => item.toJson()).toList(),
      });
    }

    final filesCache = <Map<String, Object?>>[];
    final archive = Archive();
    for (final file in files) {
      filesCache.add({
        'id': file.id,
        'name': file.name,
        'category': file.category,
        'ext': file.ext,
        'size': file.size,
        'fileName': file.storedName,
        'tags': file.tags,
        'note': file.note,
        'createdAt': file.createdAt.toIso8601String(),
        'updatedAt': file.updatedAt.toIso8601String(),
      });
      try {
        final original = await store.fileFor(file.storedName);
        if (await original.exists()) {
          final bytes = await original.readAsBytes();
          archive.addFile(
            ArchiveFile('docs/${file.storedName}', bytes.length, bytes),
          );
        }
      } catch (_) {
        // 原件丢失不阻断导出，data.json 里仍保留资料元数据。
      }
    }

    final payload = {
      'schema': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'account': {
        'id': 'local',
        'name': accountName.isEmpty ? '本机' : accountName,
      },
      'data': {
        'records': records,
        'filesCache': filesCache,
        'categories': categories,
        'templates': templates.map((template) => template.toJson()).toList(),
      },
    };
    final dataBytes = utf8.encode(jsonEncode(payload));
    archive.addFile(ArchiveFile('data.json', dataBytes.length, dataBytes));
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }
}
