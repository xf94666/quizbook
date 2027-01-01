import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:slipbook/core/app_paths.dart';
import 'package:slipbook/main.dart' as app;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('SharedPreferences 插件不可用时退回内存存储，不阻断启动', () async {
    await expectLater(
      SharedPreferences.getInstance(),
      throwsA(isA<MissingPluginException>()),
    );

    final preferences = await app.loadAppPreferences();
    await preferences.setString('theme_mode', 'dark');
    expect(preferences.getString('theme_mode'), 'dark');
  });

  test('数据目录插件不可用时 Windows 退回 %APPDATA%\\com.slipbook\\slipbook', () async {
    final dir = await appSupportDirectory();
    final appData = Platform.environment['APPDATA'];
    expect(appData, isNotNull);
    expect(
      p.equals(dir.path, p.join(appData!, 'com.slipbook', 'slipbook')),
      isTrue,
      reason: '实际目录：${dir.path}',
    );
  }, skip: !Platform.isWindows);
}
