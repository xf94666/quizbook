import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 应用数据目录（数据库、日志、资料原件等）。
///
/// 正常情况下走 path_provider；插件不可用时在 Windows 上退回 Windows
/// 约定的 `%APPDATA%\com.slipbook\SlipBook`（与 Runner.rc 的 CompanyName /
/// ProductName 和 path_provider_windows 的返回值一致），避免整应用启动失败。
Future<Directory> appSupportDirectory() async {
  try {
    return await getApplicationSupportDirectory();
  } catch (_) {
    if (Platform.isWindows) {
      final appData = Platform.environment['APPDATA'];
      if (appData != null && appData.trim().isNotEmpty) {
        final dir = Directory(p.join(appData, 'com.slipbook', 'SlipBook'));
        if (!await dir.exists()) {
          await dir.create(recursive: true);
        }
        return dir;
      }
    }
    rethrow;
  }
}
