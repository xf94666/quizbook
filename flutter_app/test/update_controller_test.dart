import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:slipbook/state/update_controller.dart';

void main() {
  test('版本号按段比较，并去掉 v 前缀', () {
    expect(compareVersions('v8.0.0', '8.0.0'), 0);
    expect(compareVersions('8.1.0', '8.0.9'), greaterThan(0));
    expect(compareVersions('8.0.0+80000', '8.0.0'), 0);
    expect(compareVersions('v8.0.0', '8.0.1'), lessThan(0));
  });

  test('从 Release JSON 里选出 Android APK、Windows 安装器和 ZIP', () {
    final release = AppRelease.fromJson({
      'tag_name': 'v8.1.0',
      'name': 'SlipBook 8.1.0',
      'body': '更新说明',
      'html_url': 'https://example.com/release',
      'assets': [
        {
          'name': 'SHA256SUMS.txt',
          'browser_download_url': 'https://example.com/sums',
          'size': 10,
        },
        {
          'name': 'SlipBook-8.1.0-Android.apk',
          'browser_download_url': 'https://example.com/app.apk',
          'size': 100,
        },
        {
          'name': 'SlipBook-8.1.0-Windows-x64.zip',
          'browser_download_url': 'https://example.com/app.zip',
          'size': 200,
        },
        {
          'name': 'SlipBook-8.1.0-Windows-Setup.exe',
          'browser_download_url': 'https://example.com/setup.exe',
          'size': 300,
        },
      ],
    });

    expect(release, isNotNull);
    expect(release!.version, '8.1.0');
    expect(release.androidAsset!.name, endsWith('.apk'));
    expect(release.windowsAsset!.name, contains('Windows'));
    expect(release.windowsInstallerAsset!.name, endsWith('Setup.exe'));
  });

  test('没有检查结果时浏览器地址回退到 releases/latest', () {
    final updates = UpdateController.forTest();
    expect(updates.releasePageUrl, UpdateController.fallbackReleasePageUrl);
    updates.latest = AppRelease.fromJson({
      'tag_name': 'v8.2.0',
      'html_url': 'https://github.com/xf94666/slipbook/releases/tag/v8.2.0',
      'assets': const [],
    });
    expect(
      updates.releasePageUrl,
      'https://github.com/xf94666/slipbook/releases/tag/v8.2.0',
    );
    updates.dispose();
  });

  test('Windows 更新优先使用安装器，没有安装器时回退 ZIP', () {
    final withInstaller = UpdateController.forTest();
    withInstaller.latest = AppRelease.fromJson({
      'tag_name': 'v8.2.0',
      'assets': [
        {
          'name': 'SlipBook-8.2.0-Windows-x64.zip',
          'browser_download_url': 'https://example.com/app.zip',
          'size': 200,
        },
        {
          'name': 'SlipBook-8.2.0-Windows-Setup.exe',
          'browser_download_url': 'https://example.com/setup.exe',
          'size': 300,
        },
      ],
    });
    expect(withInstaller.pendingAsset!.name, endsWith('Setup.exe'));
    withInstaller.dispose();

    final fallback = UpdateController.forTest();
    fallback.latest = AppRelease.fromJson({
      'tag_name': 'v8.1.0',
      'assets': [
        {
          'name': 'SlipBook-8.1.0-Windows-x64.zip',
          'browser_download_url': 'https://example.com/app.zip',
          'size': 200,
        },
      ],
    });
    expect(fallback.pendingAsset!.name, endsWith('.zip'));
    fallback.dispose();
  });

  test('检查更新能识别新版本并保留更新说明', () async {
    final client = MockClient((request) async {
      expect(request.url.toString(), contains('/releases/latest'));
      return http.Response(
        jsonEncode({
          'tag_name': 'v8.1.0',
          'name': 'SlipBook 8.1.0',
          'body': '- 新增日历\n- 修复筛选',
          'html_url': 'https://example.com/release',
          'assets': [
            {
              'name': 'SlipBook-8.1.0-Android.apk',
              'browser_download_url': 'https://example.com/app.apk',
              'size': 100,
            },
            {
              'name': 'SlipBook-8.1.0-Windows-x64.zip',
              'browser_download_url': 'https://example.com/app.zip',
              'size': 200,
            },
          ],
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final update = UpdateController(null, client: client);

    final found = await update.check();

    expect(found, isTrue);
    expect(update.hasUpdate, isTrue);
    expect(update.latest!.version, '8.1.0');
    expect(update.latest!.notes, contains('新增日历'));
    expect(update.error, isNull);
    update.dispose();
  });

  test('同版本不提示更新', () async {
    final client = MockClient(
      (_) async =>
          http.Response(jsonEncode({'tag_name': 'v8.0.0', 'assets': []}), 200),
    );
    final update = UpdateController(null, client: client);

    expect(await update.check(), isFalse);
    expect(update.hasUpdate, isFalse);
    update.dispose();
  });
}
