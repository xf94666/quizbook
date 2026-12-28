import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/entry.dart';
import '../models/entry_template.dart';
import '../models/library_file.dart';
import '../storage/file_store.dart';
import 'backup_bridge.dart';
import 'data_exporter.dart';

export 'backup_bridge.dart' show AutoBackupEntry;

class AutoBackupResult {
  const AutoBackupResult({
    required this.path,
    required this.export,
    this.publicPath,
  });

  final String path;
  final ExportResult export;
  final String? publicPath;
}

/// 自动备份：生成带 manifest 校验的 ZIP，写入应用数据目录并只保留最近几份。
class AutoBackupService {
  const AutoBackupService._();

  static const int keepCount = 5;

  /// 周期越短，保留份数相应多一些，避免备份互相顶掉太快。
  /// 24h→5，12h→5，6h→5，3h→8，1h→10。
  static int keepCountFor(int intervalHours) {
    final hours = intervalHours <= 0 ? 24 : intervalHours;
    return (24 / hours).ceil().clamp(keepCount, 10);
  }

  static Future<AutoBackupResult> run({
    required Directory directory,
    required List<Entry> entries,
    required List<LibraryFile> files,
    required List<String> categories,
    required List<EntryTemplate> templates,
    required FileStore store,
    required String accountName,
    int? keepCount,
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
    String? publicPath;
    if (Platform.isAndroid) {
      publicPath = await BackupBridge.publish(
        name: p.basename(target.path),
        bytes: export.bytes,
      );
    }
    await _prune(directory, keepCount ?? AutoBackupService.keepCount);
    return AutoBackupResult(
      path: target.path,
      export: export,
      publicPath: publicPath,
    );
  }

  /// 按周期判断是否到下一次自动备份时间；从未备份过时立即算到期。
  static bool isDue(DateTime? last, DateTime now, int intervalHours) {
    if (last == null) return true;
    final hours = intervalHours <= 0 ? 24 : intervalHours;
    return now.difference(last) >= Duration(hours: hours);
  }

  /// 列出本地目录中的自动备份，按修改时间倒序。
  static Future<List<AutoBackupEntry>> list(Directory directory) async {
    if (!await directory.exists()) return const [];
    final files = await directory
        .list()
        .where((item) => item is File && p.basename(item.path).startsWith('auto-'))
        .cast<File>()
        .toList();
    final entries = <AutoBackupEntry>[];
    for (final file in files) {
      try {
        final stat = await file.stat();
        entries.add(
          AutoBackupEntry(
            name: p.basename(file.path),
            location: file.path,
            size: stat.size,
            modified: stat.modified,
          ),
        );
      } catch (_) {}
    }
    entries.sort((a, b) => b.modified.compareTo(a.modified));
    return entries;
  }

  static Future<void> _prune(Directory directory, int keep) async {
    final backups = await directory
        .list()
        .where((item) => item is File && p.basename(item.path).startsWith('auto-'))
        .cast<File>()
        .toList();
    backups.sort(
      (a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()),
    );
    for (final file in backups.skip(keep)) {
      try {
        await file.delete();
      } catch (_) {
        // 清理旧备份失败不影响本次备份结果。
      }
    }
  }
}
