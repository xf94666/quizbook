import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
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

class LegacyInspection {
  const LegacyInspection({
    required this.records,
    required this.files,
    required this.originals,
    required this.categories,
    required this.accountName,
    required this.exportedAt,
    required this.warnings,
  });

  final int records;
  final int files;
  final int originals;
  final int categories;
  final String accountName;
  final String exportedAt;
  final List<String> warnings;

  bool get isEmpty => records == 0 && files == 0 && categories == 0;
}

class LegacyImportReport {
  const LegacyImportReport({
    required this.records,
    required this.files,
    required this.categories,
    required this.skipped,
    required this.failed,
    required this.backupPath,
    required this.missingFiles,
  });

  final int records;
  final int files;
  final int categories;
  final int skipped;
  final int failed;
  final String? backupPath;
  final List<String> missingFiles;
}

/// 读取旧版 0.7.2 导出的 `data.json + docs/` ZIP。
///
/// 只导入记录、分类、资料元数据和原件；旧批注、垃圾站和账号 token 暂不导入。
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
    ArchiveFile? dataFile;
    for (final file in archive.files) {
      if (file.name == 'data.json') {
        dataFile = file;
        break;
      }
    }
    if (dataFile == null) {
      throw const FormatException('ZIP 里没有 data.json，不是旧版导出的文件');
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

  Future<LegacyInspection> inspect(File zipFile) async {
    final read = await _read(zipFile);
    final payload = read.payload;
    final data = Map<String, dynamic>.from(payload['data'] as Map);
    final records = _list(data['records']);
    final files = _list(data['filesCache']);
    final categories = _strings(data['categories']);
    final docFiles = read.archive.files
        .where((file) => file.isFile && file.name.startsWith('docs/'))
        .length;
    final warnings = <String>[];
    if (records.isEmpty && files.isEmpty) {
      warnings.add('ZIP 里没有可导入的记录或资料');
    }
    if (docFiles < files.length) {
      warnings.add('有 ${files.length - docFiles} 份资料缺少原件，导入时会跳过');
    }
    final account = payload['account'];
    return LegacyInspection(
      records: records.length,
      files: files.length,
      originals: docFiles,
      categories: categories.length,
      accountName: account is Map ? '${account['name'] ?? '本机'}' : '本机',
      exportedAt: '${payload['exportedAt'] ?? ''}',
      warnings: warnings,
    );
  }

  Future<LegacyImportReport> import(File zipFile) async {
    final read = await _read(zipFile);
    final data = Map<String, dynamic>.from(read.payload['data'] as Map);
    final backupPath = await _backupDatabase();

    var importedRecords = 0;
    var importedFiles = 0;
    var importedCategories = 0;
    var skipped = 0;
    var failed = 0;
    final missing = <String>[];

    final categories = _strings(data['categories']);
    for (final category in categories) {
      final before = await entries.listCategories();
      if (!before.contains(category)) {
        await entries.saveCategory(category);
        importedCategories++;
      }
    }

    final templateList = _list(data['templates']);
    for (final raw in templateList) {
      final id = '${raw['id'] ?? ''}'.trim();
      if (id.isEmpty) continue;
      final createdAt =
          DateTime.tryParse('${raw['createdAt'] ?? ''}') ?? DateTime.now();
      final updatedAt =
          DateTime.tryParse('${raw['updatedAt'] ?? ''}') ?? createdAt;
      await templates?.save(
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
    }

    final records = _list(data['records']);
    for (final raw in records) {
      final id = '${raw['id'] ?? ''}'.trim();
      if (id.isEmpty) {
        failed++;
        continue;
      }
      if (await entries.getEntry(id) != null) {
        skipped++;
        continue;
      }
      final content = '${raw['content'] ?? raw['body'] ?? ''}';
      final title = '${raw['title'] ?? ''}'.trim().isEmpty
          ? snippetOf(content, max: 24)
          : '${raw['title']}'.trim();
      final paperId = '${raw['paperId'] ?? ''}'.trim();
      final paperName = '${raw['paperName'] ?? ''}'.trim();
      final history = <EntryHistory>[];
      final rawHistory = raw['history'];
      if (rawHistory is List) {
        for (final item in rawHistory) {
          if (item is Map) {
            history.add(EntryHistory.fromJson(Map<String, dynamic>.from(item)));
          }
        }
      }
      final createdAt =
          DateTime.tryParse('${raw['createdAt'] ?? ''}') ?? DateTime.now();
      final updatedAt =
          DateTime.tryParse('${raw['updatedAt'] ?? ''}') ?? createdAt;
      final category = '${raw['category'] ?? ''}'.trim();
      if (category.isNotEmpty) {
        final before = await entries.listCategories();
        if (!before.contains(category)) {
          await entries.saveCategory(category);
          importedCategories++;
        }
      }
      await entries.saveEntry(
        Entry(
          id: id,
          title: title,
          body: content,
          category: category,
          tags: _strings(raw['tags']),
          linkedFileIds: paperId.isEmpty ? const [] : [paperId],
          kind: paperId.isNotEmpty || paperName.isNotEmpty
              ? EntryKind.paper
              : EntryKind.note,
          createdAt: createdAt,
          updatedAt: updatedAt,
          history: history,
        ),
      );
      importedRecords++;
    }

    final fileList = _list(data['filesCache']);
    for (final raw in fileList) {
      final id = '${raw['id'] ?? ''}'.trim();
      if (id.isEmpty) {
        failed++;
        continue;
      }
      if (await files.getFile(id) != null) {
        skipped++;
        continue;
      }
      final oldName = '${raw['fileName'] ?? ''}'.trim();
      final entry = _findDoc(read.archive, oldName);
      if (entry == null) {
        missing.add('${raw['name'] ?? oldName}');
        failed++;
        continue;
      }
      final bytes = List<int>.from(entry.content);
      final base = p
          .basename(oldName)
          .replaceAll(RegExp(r'[\\/:*?"<>|\r\n]'), '_');
      final storedName = await store.writeBytes('${id}_$base', bytes);
      final createdAt =
          DateTime.tryParse('${raw['createdAt'] ?? ''}') ?? DateTime.now();
      final updatedAt =
          DateTime.tryParse('${raw['updatedAt'] ?? ''}') ?? createdAt;
      final category = '${raw['category'] ?? ''}'.trim();
      if (category.isNotEmpty) {
        final before = await entries.listCategories();
        if (!before.contains(category)) {
          await entries.saveCategory(category);
          importedCategories++;
        }
      }
      await files.saveFile(
        LibraryFile(
          id: id,
          name: '${raw['name'] ?? p.basenameWithoutExtension(oldName)}',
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
      if (await entries.getEntry(entryId) == null) {
        await entries.saveEntry(
          Entry(
            id: entryId,
            title: '${raw['name'] ?? p.basenameWithoutExtension(oldName)}',
            body: '${raw['note'] ?? ''}',
            category: category,
            tags: _strings(raw['tags']),
            linkedFileIds: [id],
            kind: EntryKind.file,
            createdAt: createdAt,
            updatedAt: updatedAt,
            history: const [],
          ),
        );
      }
      importedFiles++;
    }

    return LegacyImportReport(
      records: importedRecords,
      files: importedFiles,
      categories: importedCategories,
      skipped: skipped,
      failed: failed,
      backupPath: backupPath,
      missingFiles: missing,
    );
  }

  ArchiveFile? _findDoc(Archive archive, String fileName) {
    if (fileName.isEmpty) return null;
    for (final file in archive.files) {
      if (!file.isFile) continue;
      if (file.name == 'docs/$fileName' || file.name.endsWith('/$fileName')) {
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
