import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../../core/utils/formatters.dart';
import '../db/app_database.dart';
import '../models/entry.dart';
import '../models/entry_template.dart';
import '../models/library_file.dart';
import '../repositories/entry_repository.dart';
import '../repositories/file_repository.dart';
import '../storage/file_store.dart';
import '../../state/templates_controller.dart';
import '../backup/data_exporter.dart';

class LegacyInspection {
  const LegacyInspection({
    required this.records,
    required this.files,
    required this.originals,
    required this.categories,
    required this.templates,
    required this.accountName,
    required this.exportedAt,
    required this.hasManifest,
    required this.integrityOk,
    required this.warnings,
    required this.issues,
  });

  final int records;
  final int files;
  final int originals;
  final int categories;
  final int templates;
  final String accountName;
  final String exportedAt;
  final bool hasManifest;
  final bool integrityOk;
  final List<String> warnings;
  final List<String> issues;

  bool get isEmpty => records == 0 && files == 0 && categories == 0;
}

class LegacyImportReport {
  const LegacyImportReport({
    required this.records,
    required this.files,
    required this.templates,
    required this.categories,
    required this.expectedRecords,
    required this.expectedFiles,
    required this.skipped,
    required this.failed,
    required this.verified,
    required this.backupPath,
    required this.missingFiles,
    required this.issues,
  });

  final int records;
  final int files;
  final int templates;
  final int categories;
  final int expectedRecords;
  final int expectedFiles;
  final int skipped;
  final int failed;
  final bool verified;
  final String? backupPath;
  final List<String> missingFiles;
  final List<String> issues;
}

/// 读取旧版 0.7.2 或新版导出的 `data.json + docs/ (+ manifest.json)` ZIP。
///
/// 只导入记录、分类、模板、资料元数据和原件；旧批注、垃圾站和账号 token 暂不导入。
class LegacyImporter {
  LegacyImporter({
    required this.entries,
    required this.files,
    required this.store,
    required this.database,
    this.templates,
  });

  final EntryRepository entries;
  final FileRepository files;
  final FileStore store;
  final AppDatabase database;
  final TemplatesController? templates;

  Future<({Archive archive, Map<String, dynamic> payload})> _read(
    File zipFile,
  ) async {
    final bytes = await zipFile.readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes, verify: true);
    final dataFile = _findFile(archive, 'data.json');
    if (dataFile == null) {
      throw const FormatException('ZIP 里没有 data.json，不是导出文件');
    }
    final text = utf8.decode(List<int>.from(dataFile.content));
    final decoded = jsonDecode(text);
    if (decoded is! Map) {
      throw const FormatException('data.json 格式不对');
    }
    final map = Map<String, dynamic>.from(decoded);
    final data = map['data'];
    if (data is! Map) {
      throw const FormatException('data.json 缺少 data 字段');
    }
    return (archive: archive, payload: map);
  }

  ArchiveFile? _findFile(Archive archive, String name) {
    for (final file in archive.files) {
      if (file.isFile && file.name == name) return file;
    }
    return null;
  }

  BackupManifest? _manifest(Archive archive) {
    final file = _findFile(archive, 'manifest.json');
    if (file == null) return null;
    try {
      final decoded = jsonDecode(utf8.decode(List<int>.from(file.content)));
      if (decoded is Map) {
        return BackupManifest.fromJson(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  List<String> _verifyArchive(
    Archive archive,
    Map<String, dynamic> payload,
    List<int> dataBytes,
  ) {
    final issues = <String>[];
    final manifest = _manifest(archive);
    if (manifest == null) return issues;
    final data = Map<String, dynamic>.from(payload['data'] as Map);
    final records = _list(data['records']);
    final fileList = _list(data['filesCache']);
    final categories = _strings(data['categories']);
    final templateList = _list(data['templates']);
    final docsInArchive = archive.files
        .where((file) => file.isFile && file.name.startsWith('docs/'))
        .length;
    final actualDataHash = sha256.convert(dataBytes).toString();
    if (manifest.dataSha256.isNotEmpty &&
        manifest.dataSha256 != actualDataHash) {
      issues.add('data.json 校验和不一致，压缩包可能损坏');
    }
    if (manifest.recordCount != records.length) {
      issues.add(
        '记录数量不一致：清单 ${manifest.recordCount}，实际 ${records.length}',
      );
    }
    if (manifest.fileCount != fileList.length) {
      issues.add(
        '资料数量不一致：清单 ${manifest.fileCount}，实际 ${fileList.length}',
      );
    }
    if (manifest.categoryCount != categories.length) {
      issues.add(
        '分类数量不一致：清单 ${manifest.categoryCount}，实际 ${categories.length}',
      );
    }
    if (manifest.templateCount != templateList.length) {
      issues.add(
        '模板数量不一致：清单 ${manifest.templateCount}，实际 ${templateList.length}',
      );
    }
    if (manifest.originalCount != docsInArchive) {
      issues.add(
        '原件数量不一致：清单 ${manifest.originalCount}，包内 $docsInArchive',
      );
    }
    for (final doc in manifest.docs) {
      final file = _findFile(archive, doc.path);
      if (file == null) {
        issues.add('缺少原件：${doc.name}');
        continue;
      }
      final bytes = List<int>.from(file.content);
      if (bytes.length != doc.size ||
          (doc.sha256.isNotEmpty &&
              sha256.convert(bytes).toString() != doc.sha256)) {
        issues.add('原件校验失败：${doc.name}');
      }
    }
    return issues;
  }

  Future<LegacyInspection> inspect(File zipFile) async {
    final read = await _read(zipFile);
    final payload = read.payload;
    final data = Map<String, dynamic>.from(payload['data'] as Map);
    final records = _list(data['records']);
    final files = _list(data['filesCache']);
    final categories = _strings(data['categories']);
    final templateList = _list(data['templates']);
    final dataFile = _findFile(read.archive, 'data.json');
    final dataBytes = dataFile == null
        ? const <int>[]
        : List<int>.from(dataFile.content);
    final manifest = _manifest(read.archive);
    final issues = _verifyArchive(read.archive, payload, dataBytes);
    final docFiles = read.archive.files
        .where((file) => file.isFile && file.name.startsWith('docs/'))
        .length;
    final warnings = <String>[];
    if (records.isEmpty && files.isEmpty) {
      warnings.add('ZIP 里没有可导入的记录或资料');
    }
    if (manifest == null) {
      warnings.add('旧版导出没有 manifest 校验清单，将按当前内容核对');
    }
    if (docFiles < files.length) {
      warnings.add('有 ${files.length - docFiles} 份资料缺少原件，导入时会记录失败项');
    }
    for (final issue in issues) {
      if (!warnings.contains(issue)) warnings.add(issue);
    }
    final account = payload['account'];
    return LegacyInspection(
      records: records.length,
      files: files.length,
      originals: docFiles,
      categories: categories.length,
      templates: templateList.length,
      accountName: account is Map ? '${account['name'] ?? '本机'}' : '本机',
      exportedAt: '${payload['exportedAt'] ?? ''}',
      hasManifest: manifest != null,
      integrityOk: issues.isEmpty,
      warnings: warnings,
      issues: issues,
    );
  }

  Future<LegacyImportReport> import(File zipFile) async {
    final read = await _read(zipFile);
    final data = Map<String, dynamic>.from(read.payload['data'] as Map);
    final dataFile = _findFile(read.archive, 'data.json');
    final dataBytes = dataFile == null
        ? const <int>[]
        : List<int>.from(dataFile.content);
    final manifest = _manifest(read.archive);
    final archiveIssues = _verifyArchive(read.archive, read.payload, dataBytes);
    if (archiveIssues.any((issue) => issue.contains('data.json 校验和'))) {
      throw FormatException(archiveIssues.first);
    }
    final backupPath = await _backupDatabase();

    var importedRecords = 0;
    var importedFiles = 0;
    var importedTemplates = 0;
    var importedCategories = 0;
    var skipped = 0;
    var failed = 0;
    final missing = <String>[];
    final issues = <String>[...archiveIssues];
    final failedRecordIds = <String>{};
    final failedFileIds = <String>{};
    final manifestDocs = {
      for (final doc in manifest?.docs ?? const <BackupDoc>[]) doc.path: doc,
    };

    Future<void> ensureCategory(String category) async {
      final value = category.trim();
      if (value.isEmpty) return;
      final before = await entries.listCategories();
      if (!before.contains(value)) {
        await entries.saveCategory(value);
        importedCategories++;
      }
    }

    final categories = _strings(data['categories']);
    for (final category in categories) {
      try {
        await ensureCategory(category);
      } catch (error) {
        failed++;
        issues.add('分类「$category」导入失败：$error');
      }
    }

    final templateList = _list(data['templates']);
    for (final raw in templateList) {
      final id = '${raw['id'] ?? ''}'.trim();
      if (id.isEmpty) {
        issues.add('模板缺少 id，已跳过');
        continue;
      }
      try {
        final templateSink = templates;
        if (templateSink == null) {
          failed++;
          issues.add('模板「${raw['name'] ?? id}」未导入：当前没有模板存储');
          continue;
        }
        final createdAt =
            DateTime.tryParse('${raw['createdAt'] ?? ''}') ?? DateTime.now();
        final updatedAt =
            DateTime.tryParse('${raw['updatedAt'] ?? ''}') ?? createdAt;
        await templateSink.save(
          EntryTemplate(
            id: id,
            name: '${raw['name'] ?? ''}'.trim(),
            title: '${raw['title'] ?? ''}',
            body: '${raw['body'] ?? ''}',
            category: '${raw['category'] ?? ''}'.trim(),
            tags: _strings(raw['tags']),
            createdAt: createdAt,
            updatedAt: updatedAt,
          ),
        );
        importedTemplates++;
      } catch (error) {
        failed++;
        issues.add('模板「${raw['name'] ?? id}」导入失败：$error');
      }
    }

    final records = _list(data['records']);
    for (final raw in records) {
      final id = '${raw['id'] ?? ''}'.trim();
      if (id.isEmpty) {
        failed++;
        issues.add('有一条记录缺少 id，无法导入');
        continue;
      }
      try {
        if (await entries.getEntry(id) != null) {
          skipped++;
          continue;
        }
        final content = '${raw['content'] ?? raw['body'] ?? ''}';
        final title = '${raw['title'] ?? ''}'.trim().isEmpty
            ? snippetOf(content, max: 24)
            : '${raw['title']}'.trim();
        final linkedFileIds = <String>[];
        for (final item in _strings(raw['linkedFileIds'])) {
          final fileId = item.trim();
          if (fileId.isNotEmpty && !linkedFileIds.contains(fileId)) {
            linkedFileIds.add(fileId);
          }
        }
        if (linkedFileIds.isEmpty) {
          final paperId = '${raw['paperId'] ?? ''}'.trim();
          if (paperId.isNotEmpty) linkedFileIds.add(paperId);
        }
        final history = <EntryHistory>[];
        final rawHistory = raw['history'];
        if (rawHistory is List) {
          for (final item in rawHistory) {
            if (item is Map) {
              history.add(
                EntryHistory.fromJson(Map<String, dynamic>.from(item)),
              );
            }
          }
        }
        final createdAt =
            DateTime.tryParse('${raw['createdAt'] ?? ''}') ?? DateTime.now();
        final updatedAt =
            DateTime.tryParse('${raw['updatedAt'] ?? ''}') ?? createdAt;
        final category = '${raw['category'] ?? ''}'.trim();
        await ensureCategory(category);
        await entries.saveEntry(
          Entry(
            id: id,
            title: title,
            body: content,
            category: category,
            tags: _strings(raw['tags']),
            linkedFileIds: linkedFileIds,
            createdAt: createdAt,
            updatedAt: updatedAt,
            history: history,
          ),
        );
        importedRecords++;
      } catch (error) {
        failed++;
        failedRecordIds.add(id);
        issues.add('记录「${raw['title'] ?? id}」导入失败：$error');
      }
    }

    final fileList = _list(data['filesCache']);
    for (final raw in fileList) {
      final id = '${raw['id'] ?? ''}'.trim();
      if (id.isEmpty) {
        failed++;
        issues.add('有一份资料缺少 id，无法导入');
        continue;
      }
      final displayName = '${raw['name'] ?? raw['fileName'] ?? id}';
      try {
        if (await files.getFile(id) != null) {
          skipped++;
          continue;
        }
        final oldName = '${raw['fileName'] ?? ''}'.trim();
        final entry = _findDoc(read.archive, oldName);
        if (entry == null) {
          missing.add(displayName);
          failed++;
          failedFileIds.add(id);
          issues.add('资料「$displayName」缺少原件');
          continue;
        }
        final bytes = List<int>.from(entry.content);
        final docPath = entry.name;
        final expectedDoc = manifestDocs[docPath];
        if (expectedDoc != null &&
            (expectedDoc.size != bytes.length ||
                (expectedDoc.sha256.isNotEmpty &&
                    sha256.convert(bytes).toString() != expectedDoc.sha256))) {
          failed++;
          failedFileIds.add(id);
          issues.add('资料「$displayName」原件校验失败');
          continue;
        }
        final base = p
            .basename(oldName)
            .replaceAll(RegExp(r'[\\/:*?"<>|\r\n]'), '_');
        final storedName = await store.writeBytes('${id}_$base', bytes);
        final createdAt =
            DateTime.tryParse('${raw['createdAt'] ?? ''}') ?? DateTime.now();
        final updatedAt =
            DateTime.tryParse('${raw['updatedAt'] ?? ''}') ?? createdAt;
        final category = '${raw['category'] ?? ''}'.trim();
        await ensureCategory(category);
        await files.saveFile(
          LibraryFile(
            id: id,
            name:
                '${raw['name'] ?? p.basenameWithoutExtension(oldName)}',
            category: category,
            ext: '${raw['ext'] ?? p.extension(oldName)}',
            size: bytes.length,
            storedName: storedName,
            tags: _strings(raw['tags']),
            note: '${raw['note'] ?? ''}',
            createdAt: createdAt,
            updatedAt: updatedAt,
          ),
        );
        final entryId = 'file_$id';
        final standalone = raw['standalone'] != false;
        if (standalone && await entries.getEntry(entryId) == null) {
          await entries.saveEntry(
            Entry(
              id: entryId,
              title: '${raw['name'] ?? p.basenameWithoutExtension(oldName)}',
              body: '${raw['note'] ?? ''}',
              category: category,
              tags: _strings(raw['tags']),
              linkedFileIds: [id],
              createdAt: createdAt,
              updatedAt: updatedAt,
              history: const [],
            ),
          );
        }
        importedFiles++;
      } catch (error) {
        failed++;
        failedFileIds.add(id);
        issues.add('资料「$displayName」导入失败：$error');
      }
    }

    // 写入后再按压缩包清单逐项核对是否真的存在。
    for (final raw in records) {
      final id = '${raw['id'] ?? ''}'.trim();
      if (id.isEmpty) continue;
      if (failedRecordIds.contains(id)) continue;
      if (await entries.getEntry(id) == null) {
        issues.add('记录「${raw['title'] ?? id}」写入后未在数据库中找到');
      }
    }
    for (final raw in fileList) {
      final id = '${raw['id'] ?? ''}'.trim();
      if (id.isEmpty) continue;
      if (failedFileIds.contains(id)) continue;
      final stored = await files.getFile(id);
      if (stored == null) {
        issues.add('资料「${raw['name'] ?? id}」写入后未在数据库中找到');
        continue;
      }
      final original = await store.fileFor(stored.storedName);
      if (!await original.exists() ||
          await original.length() != stored.size) {
        issues.add('资料「${stored.name}」原件写入不完整');
      }
    }
    final uniqueIssues = issues.toSet().toList();
    return LegacyImportReport(
      records: importedRecords,
      files: importedFiles,
      templates: importedTemplates,
      categories: importedCategories,
      expectedRecords: records.length,
      expectedFiles: fileList.length,
      skipped: skipped,
      failed: failed,
      verified: uniqueIssues.isEmpty,
      backupPath: backupPath,
      missingFiles: missing,
      issues: uniqueIssues,
    );
  }

  ArchiveFile? _findDoc(Archive archive, String fileName) {
    if (fileName.isEmpty) return null;
    for (final file in archive.files) {
      if (!file.isFile) continue;
      if (file.name == 'docs/$fileName' ||
          file.name.endsWith('/$fileName')) {
        return file;
      }
    }
    return null;
  }

  List<Map<String, dynamic>> _list(Object? value) {
    if (value is! List) return const [];
    return value
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  List<String> _strings(Object? value) {
    if (value is! List) return const [];
    return value.map((e) => '$e'.trim()).where((e) => e.isNotEmpty).toList();
  }

  Future<String?> _backupDatabase() async {
    final path = database.path;
    if (path == null) return null;
    final source = File(path);
    if (!await source.exists()) return null;
    final dir = Directory(p.join(p.dirname(path), 'backups'));
    if (!await dir.exists()) await dir.create(recursive: true);
    final stamp = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '')
        .replaceAll('.', '-');
    final target = File(p.join(dir.path, 'before-legacy-$stamp.db'));
    await source.copy(target.path);
    return target.path;
  }
}
