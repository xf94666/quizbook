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

/// 安卓公共下载目录桥接：保存到「下载/SlipBook备份」，卸载应用后仍保留。
class BackupBridge {
  const BackupBridge._();

  static const MethodChannel _channel = MethodChannel('slipbook/backup');
  static const String androidPublicLocation = '下载/SlipBook备份';

  static bool get supported => Platform.isAndroid;

  /// [location] 是否指向安卓公共下载目录（MediaStore 相对路径或旧系统绝对路径）。
  static bool isPublicBackupLocation(String location) {
    final normalized = location.trim().replaceAll('\\', '/');
    if (normalized.isEmpty) return false;
    return normalized.startsWith('Download/SlipBook备份/') ||
        normalized.startsWith('$androidPublicLocation/') ||
        normalized.contains('/Download/SlipBook备份/');
  }

  /// 备份详情里的保存位置说明：公共目录可被文件管理找到且卸载通常保留；
  /// 回退到应用私有目录时卸载或清除数据会丢失，提示需要时先手动导出。
  static String backupLocationHint(String location) {
    if (isPublicBackupLocation(location)) {
      return '公共下载目录：可在手机「文件管理 → 下载 → SlipBook备份」中找到。'
          '卸载通常仍保留，但手动删除、系统清理或恢复出厂设置后不会保留。'
          '自动备份只保留最新 1 份。';
    }
    return '应用私有目录：仅本应用可用，卸载应用或清除数据后会丢失；'
        '需要保留请先手动导出。自动备份只保留最新 1 份。';
  }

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
