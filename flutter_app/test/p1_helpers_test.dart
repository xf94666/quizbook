import 'package:flutter_test/flutter_test.dart';
import 'package:slipbook/core/logging/run_log.dart';
import 'package:slipbook/data/backup/backup_bridge.dart';

void main() {
  group('#20 运行日志倒序展示', () {
    test('最新记录在最上面，堆栈行跟随所属记录一起移动', () {
      const raw =
          '2026-12-31 10:00:00 [I] 启动\n'
          '2026-12-31 10:01:00 [E] 打开失败\n'
          '#0 first\n'
          '#1 second\n'
          '2026-12-31 10:02:00 [I] 恢复\n';
      expect(
        reverseRunLogForDisplay(raw),
        '2026-12-31 10:02:00 [I] 恢复\n'
        '2026-12-31 10:01:00 [E] 打开失败\n'
        '#0 first\n'
        '#1 second\n'
        '2026-12-31 10:00:00 [I] 启动',
      );
    });

    test('保留记录里的空行且空日志仍为空串', () {
      const raw =
          '2026-12-31 10:00:00 [I] 第一条\n'
          '2026-12-31 10:01:00 [E] 第二条\n'
          '\n'
          '#0 stack\n'
          '2026-12-31 10:02:00 [I] 第三条\n';
      expect(
        reverseRunLogForDisplay(raw),
        '2026-12-31 10:02:00 [I] 第三条\n'
        '2026-12-31 10:01:00 [E] 第二条\n'
        '\n'
        '#0 stack\n'
        '2026-12-31 10:00:00 [I] 第一条',
      );
      expect(reverseRunLogForDisplay(''), '');
      expect(reverseRunLogForDisplay('  \n'), '');
    });
  });

  group('#22 备份位置说明区分公共目录和私有目录', () {
    test('MediaStore 相对路径和旧系统绝对路径都识别为公共下载目录', () {
      expect(
        BackupBridge.isPublicBackupLocation('Download/SlipBook备份/auto-1.zip'),
        isTrue,
      );
      expect(
        BackupBridge.isPublicBackupLocation(
          '/storage/emulated/0/Download/SlipBook备份/auto-1.zip',
        ),
        isTrue,
      );
      final publicHint = BackupBridge.backupLocationHint(
        'Download/SlipBook备份/auto-1.zip',
      );
      expect(publicHint, contains('公共下载目录'));
      expect(publicHint, contains('手动删除'));
      expect(publicHint, contains('最新 1 份'));
      expect(publicHint, isNot(contains('5 份')));
    });

    test('应用私有目录提示卸载或清除数据会丢失，不再误写卸载仍保留', () {
      const privateLocation =
          '/data/user/0/com.slipbook.app/app_flutter/backups/auto-1.zip';
      expect(BackupBridge.isPublicBackupLocation(privateLocation), isFalse);
      final privateHint = BackupBridge.backupLocationHint(privateLocation);
      expect(privateHint, contains('应用私有目录'));
      expect(privateHint, contains('卸载应用或清除数据后会丢失'));
      expect(privateHint, isNot(contains('卸载通常仍保留')));
      expect(privateHint, contains('最新 1 份'));
      expect(privateHint, isNot(contains('5 份')));
    });
  });
}
