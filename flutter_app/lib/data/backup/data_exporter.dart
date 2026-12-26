import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';

import '../models/entry.dart';
import '../models/entry_template.dart';
import '../models/library_file.dart';
import '../storage/file_store.dart';

/// 导出包内单个资料原件的校验信息。
class BackupDoc {
  const BackupDoc({
    required this.path,
    required this.name,
    required this.size,
    required this.sha256,
  });

  final String path;
  final String name;
  final int size;
  final String sha256;

  Map<String, Object?> toJson() => {
    'path': path,
    'name': name,
    'size': size,
    'sha256': sha256,
  };

  factory BackupDoc.fromJson(Map<String, dynamic> map) => BackupDoc(
    path: '${map['path'] ?? ''}',
    name: '${map['name'] ?? ''}',
    size: (map['size'] as num?)?.toInt() ?? 0,
    sha256: '${map['sha256'] ?? ''}',
  );
}

/// 导出清单：记录数量、原件清单与 data.json 校验和，供导入端核对。
class BackupManifest {
  const BackupManifest({
    required this.schema,
    required this.exportedAt,
    required this.entryCount,
    required this.recordCount,
    required this.fileCount,
    required this.originalCount,
    required this.categoryCount,
    required this.templateCount,
    required this.dataSha256,
    required this.docs,
  });

  final int schema;
  final String exportedAt;
  final int entryCount;
  final int recordCount;
  final int fileCount;
  final int originalCount;
  final int categoryCount;
  final int templateCount;
  final String dataSha256;
  final List<BackupDoc> docs;

  Map<String, Object?> toJson() => {
    'schema': schema,
    'exportedAt': exportedAt,
    'counts': {
      'entries': entryCount,
      'records': recordCount,
      'files': fileCount,
      'originals': originalCount,
      'categories': categoryCount,
      'templates': templateCount,
    },
    'dataSha256': dataSha256,
    'docs': docs.map((doc) => doc.toJson()).toList(),
  };

  factory BackupManifest.fromJson(Map<String, dynamic> map) {
    final counts = map['counts'] is Map
        ? Map<String, dynamic>.from(map['counts'] as Map)
        : const <String, dynamic>{};
    int count(String key) => (counts[key] as num?)?.toInt() ?? 0;
    final docs = <BackupDoc>[];
    if (map['docs'] is List) {
      for (final item in map['docs'] as List) {
        if (item is Map) {
          docs.add(BackupDoc.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }
    return BackupManifest(
      schema: (map['schema'] as num?)?.toInt() ?? 1,
      exportedAt: '${map['exportedAt'] ?? ''}',
      entryCount: count('entries'),
      recordCount: count('records'),
      fileCount: count('files'),
      originalCount: count('originals'),
      categoryCount: count('categories'),
      templateCount: count('templates'),
      dataSha256: '${map['dataSha256'] ?? ''}',
      docs: docs,
    );
  }
}

class ExportResult {
  const ExportResult({
    required this.bytes,
    required this.manifest,
    required this.fileName,
    required this.warnings,
  });

  final Uint8List bytes;
  final BackupManifest manifest;
  final String fileName;
  final List<String> warnings;

  bool get ok => warnings.isEmpty;
}

/// 生成与旧版 0.7.x 相同的 `data.json + docs/` ZIP，并附加 `manifest.json`
/// 记录统计与校验和；旧版导入器会忽略多出来的 manifest.json。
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

  Future<Uint8List> build() async => (await buildResult()).bytes;

  Future<ExportResult> buildResult() async {
    final filesById = {for (final file in files) file.id: file};
    final standaloneFileIds = <String>{};
    for (final entry in entries) {
      if (entry.id.startsWith('file_') &&
          entry.linkedFileIds.length == 1 &&
          entry.id == 'file_${entry.linkedFileIds.first}' &&
          filesById.containsKey(entry.linkedFileIds.first)) {
        standaloneFileIds.add(entry.linkedFileIds.first);
      }
    }
    final records = <Map<String, Object?>>[];
    final warnings = <String>[];
    for (final entry in entries) {
      // 资料对应的 file_* 条目会在导入时根据 filesCache 自动生成，避免重复。
      if (entry.id.startsWith('file_') &&
          entry.linkedFileIds.length == 1 &&
          entry.id == 'file_${entry.linkedFileIds.first}' &&
          filesById.containsKey(entry.linkedFileIds.first)) {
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
        'linkedFileIds': entry.linkedFileIds,
        'createdAt': entry.createdAt.toIso8601String(),
        'updatedAt': entry.updatedAt.toIso8601String(),
        'pinned': entry.pinned,
        'history': entry.history.map((item) => item.toJson()).toList(),
      });
    }

    final filesCache = <Map<String, Object?>>[];
    final docs = <BackupDoc>[];
    final archive = Archive();
    for (final file in files) {
      filesCache.add({
        'id': file.id,
        'name': file.name,
        'category': file.category,
        'ext': file.ext,
        'size': file.size,
        'fileName': file.storedName,
        'standalone': standaloneFileIds.contains(file.id),
        'tags': file.tags,
        'note': file.note,
        'createdAt': file.createdAt.toIso8601String(),
        'updatedAt': file.updatedAt.toIso8601String(),
      });
      try {
        final original = await store.fileFor(file.storedName);
        if (await original.exists()) {
          final bytes = await original.readAsBytes();
          final path = 'docs/${file.storedName}';
          archive.addFile(ArchiveFile(path, bytes.length, bytes));
          docs.add(
            BackupDoc(
              path: path,
              name: file.name,
              size: bytes.length,
              sha256: sha256.convert(bytes).toString(),
            ),
          );
        } else {
          warnings.add('缺少原件：${file.name}（导入后只保留资料信息）');
        }
      } catch (_) {
        warnings.add('原件读取失败：${file.name}（导入后只保留资料信息）');
      }
    }

    final exportedAt = DateTime.now().toIso8601String();
    final payload = {
      'schema': 1,
      'exportedAt': exportedAt,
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
    final manifest = BackupManifest(
      schema: 2,
      exportedAt: exportedAt,
      entryCount: entries.length,
      recordCount: records.length,
      fileCount: filesCache.length,
      originalCount: docs.length,
      categoryCount: categories.length,
      templateCount: templates.length,
      dataSha256: sha256.convert(dataBytes).toString(),
      docs: docs,
    );
    final manifestBytes = utf8.encode(jsonEncode(manifest.toJson()));
    archive.addFile(
      ArchiveFile('manifest.json', manifestBytes.length, manifestBytes),
    );
    if (archive.files.length != 2 + docs.length) {
      throw StateError('导出包内容数量不一致，已中止导出');
    }
    final encoded = Uint8List.fromList(ZipEncoder().encode(archive));

    // 编码后再解码核对一次，避免写出不完整或损坏的备份包。
    final check = ZipDecoder().decodeBytes(encoded, verify: true);
    final checkedData = _findFile(check, 'data.json');
    final checkedManifest = _findFile(check, 'manifest.json');
    if (checkedData == null || checkedManifest == null) {
      throw StateError('导出包校验失败：缺少 data.json 或 manifest.json');
    }
    final checkedDataHash = sha256
        .convert(List<int>.from(checkedData.content))
        .toString();
    if (checkedDataHash != manifest.dataSha256) {
      throw StateError('导出包校验失败：data.json 校验和不一致');
    }
    final checkedDocs = check.files
        .where((file) => file.isFile && file.name.startsWith('docs/'))
        .length;
    if (checkedDocs != manifest.originalCount) {
      throw StateError('导出包校验失败：原件数量不一致');
    }
    return ExportResult(
      bytes: encoded,
      manifest: manifest,
      fileName: fileName,
      warnings: warnings,
    );
  }

  ArchiveFile? _findFile(Archive archive, String name) {
    for (final file in archive.files) {
      if (file.isFile && file.name == name) return file;
    }
    return null;
  }
}
