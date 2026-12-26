import 'dart:io';

import 'package:flutter/services.dart';

/// 自动备份文件记录（本地文件或安卓公共下载目录中的文件）。
class AutoBackupEntry {
  const AutoBackupEntry({
    required this.name,
    required this.location,
    required this.size,
    required this.modified,
  });

  final String name;
  final String location;
  final int size;
  final DateTime modified;
}

/// 安卓公共下载目录桥接：保存到「下载/拾笺备份」，卸载应用后仍保留。
class BackupBridge {
  const BackupBridge._();

  static const MethodChannel _channel = MethodChannel('shijian/backup');
  static const String androidPublicLocation = '下载/拾笺备份';

  static bool get supported => Platform.isAndroid;

  static Future<String?> publish({
    required String name,
    required Uint8List bytes,
  }) async {
    if (!supported) return null;
    try {
      return await _channel.invokeMethod<String>('saveBackup', {
        'name': name,
        'bytes': bytes,
      });
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  static Future<List<AutoBackupEntry>> list() async {
    if (!supported) return const [];
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('listBackups');
      if (raw == null) return const [];
      final result = <AutoBackupEntry>[];
      for (final item in raw) {
        if (item is! Map) continue;
        final name = '${item['name'] ?? ''}'.trim();
        if (name.isEmpty) continue;
        result.add(
          AutoBackupEntry(
            name: name,
            location: '${item['location'] ?? ''}',
            size: (item['size'] as num?)?.toInt() ?? 0,
            modified: DateTime.fromMillisecondsSinceEpoch(
              (item['modified'] as num?)?.toInt() ?? 0,
            ),
          ),
        );
      }
      return result;
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }
}
