import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/entry.dart';
import '../models/entry_template.dart';
import '../models/library_file.dart';
import '../storage/file_store.dart';
import 'data_exporter.dart';

class AutoBackupResult {
  const AutoBackupResult({
    required this.path,
    required this.export,
  });

  final String path;
  final ExportResult export;
}

/// 自动备份：生成带 manifest 校验的 ZIP，写入应用数据目录并只保留最近几份。
class AutoBackupService {
  const AutoBackupService._();

  static const int keepCount = 5;

  static Future<AutoBackupResult> run({
    required Directory directory,
    required List<Entry> entries,
    required List<LibraryFile> files,
    required List<String> categories,
    required List<EntryTemplate> templates,
    required FileStore store,
    required String accountName,
  }) async {
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    final export = await DataExporter(
      entries: entries,
      files: files,
      categories: categories,
      templates: templates,
      store: store,
      accountName: accountName,
    ).buildResult();
    final now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    final stamp =
        '${now.year}${two(now.month)}${two(now.day)}-'
        '${two(now.hour)}${two(now.minute)}${two(now.second)}';
    final target = File(p.join(directory.path, 'auto-$stamp.zip'));
    await target.writeAsBytes(export.bytes, flush: true);
    if (await target.length() != export.bytes.length) {
      await target.delete();
      throw StateError('自动备份写入不完整，已删除损坏文件');
    }
    await _prune(directory);
    return AutoBackupResult(path: target.path, export: export);
  }

  static Future<void> _prune(Directory directory) async {
    final backups = await directory
        .list()
        .where((item) => item is File && p.basename(item.path).startsWith('auto-'))
        .cast<File>()
        .toList();
    backups.sort(
      (a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()),
    );
    for (final file in backups.skip(keepCount)) {
      try {
        await file.delete();
      } catch (_) {
        // 清理旧备份失败不影响本次备份结果。
      }
    }
  }
}
