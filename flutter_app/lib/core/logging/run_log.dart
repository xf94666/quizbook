import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 本机运行日志：只记步骤和报错，不记条目正文。
///
/// 单文件上限 512 KB，超出后只保留最新 384 KB；不做逐日归档，
/// 避免在 Android 私有目录里留下大量小文件。
class RunLog {
  RunLog._();

  static final RunLog instance = RunLog._();
  static const int _maxBytes = 512 * 1024;
  static const int _keepBytes = 384 * 1024;

  File? _file;
  bool _busy = false;

  Future<void> init() async {
    try {
      final support = await getApplicationSupportDirectory();
      final directory = Directory(p.join(support.path, 'logs'));
      if (!await directory.exists()) {
        await directory.create(recursive: true);
      }
      _file = File(p.join(directory.path, 'run.log'));
      if (!await _file!.exists()) {
        await _file!.create(recursive: true);
      }
    } catch (_) {
      _file = null;
    }
  }

  Future<void> info(String message) => _write('I', message);

  Future<void> error(String message) => _write('E', message);

  Future<void> _write(String level, String message) async {
    final file = _file;
    if (file == null || _busy) return;
    _busy = true;
    try {
      final now = DateTime.now();
      String two(int value) => value.toString().padLeft(2, '0');
      final stamp =
          '${now.year}-${two(now.month)}-${two(now.day)} '
          '${two(now.hour)}:${two(now.minute)}:${two(now.second)}';
      await file.writeAsString(
        '$stamp [$level] $message\n',
        mode: FileMode.append,
        flush: true,
      );
      if (await file.length() > _maxBytes) {
        final text = await file.readAsString();
        final tail = text.length > _keepBytes
            ? text.substring(text.length - _keepBytes)
            : text;
        final firstBreak = tail.indexOf('\n');
        await file.writeAsString(
          firstBreak >= 0 ? tail.substring(firstBreak + 1) : tail,
          flush: true,
        );
      }
    } catch (_) {
      // 日志失败不能影响主流程。
    } finally {
      _busy = false;
    }
  }

  Future<String> read() async {
    final file = _file;
    if (file == null || !await file.exists()) return '';
    try {
      return await file.readAsString();
    } catch (error) {
      return '读取日志失败：$error';
    }
  }

  Future<void> clear() async {
    final file = _file;
    if (file == null) return;
    try {
      await file.writeAsString('', flush: true);
    } catch (_) {}
  }
}
