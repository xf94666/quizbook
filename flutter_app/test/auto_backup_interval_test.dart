import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:slipbook/data/backup/auto_backup.dart';
import 'package:slipbook/state/settings_controller.dart';

/// B9 自动备份周期可选：默认 24 小时，可切 1/3/6/12/24，跨启动保留。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('没设置过时默认 24 小时（保持原来的每天一次）', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsController(await SharedPreferences.getInstance());

    expect(settings.autoBackupIntervalHours, 24);
    expect(SettingsController.autoBackupIntervalLabel(24), '每天');
    expect(SettingsController.autoBackupIntervalLabel(3), '每 3 小时');
  });

  test('改成 3 小时后重新启动仍然读回 3 小时，Session 侧也读到同一个值', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final first = SettingsController(prefs);
    await first.setAutoBackupIntervalHours(3);

    final restartedPrefs = await SharedPreferences.getInstance();
    final second = SettingsController(restartedPrefs);
    expect(second.autoBackupIntervalHours, 3);
    expect(SettingsController.readAutoBackupInterval(restartedPrefs), 3);
  });

  test('非法值回退到 24，不会写坏或崩掉', () async {
    SharedPreferences.setMockInitialValues({
      SettingsController.autoBackupIntervalKey: '???',
    });
    expect(SettingsController.readAutoBackupInterval(
      await SharedPreferences.getInstance(),
    ), 24);

    SharedPreferences.setMockInitialValues({
      SettingsController.autoBackupIntervalKey: 7,
    });
    final prefs = await SharedPreferences.getInstance();
    final settings = SettingsController(prefs);
    expect(settings.autoBackupIntervalHours, 24);

    await settings.setAutoBackupIntervalHours(99);
    expect(settings.autoBackupIntervalHours, 24);
  });

  test('自动备份无论周期长短都只保留最新 1 份', () {
    expect(AutoBackupService.keepCountFor(24), 1);
    expect(AutoBackupService.keepCountFor(12), 1);
    expect(AutoBackupService.keepCountFor(6), 1);
    expect(AutoBackupService.keepCountFor(3), 1);
    expect(AutoBackupService.keepCountFor(1), 1);
  });

  test('到期判断按所选周期走', () {
    final now = DateTime(2026, 12, 28, 12);
    expect(AutoBackupService.isDue(null, now, 24), isTrue);
    expect(
      AutoBackupService.isDue(now.subtract(const Duration(hours: 23)), now, 24),
      isFalse,
    );
    expect(
      AutoBackupService.isDue(now.subtract(const Duration(hours: 25)), now, 24),
      isTrue,
    );
    expect(
      AutoBackupService.isDue(now.subtract(const Duration(minutes: 30)), now, 1),
      isFalse,
    );
    expect(
      AutoBackupService.isDue(now.subtract(const Duration(minutes: 61)), now, 1),
      isTrue,
    );
  });
}