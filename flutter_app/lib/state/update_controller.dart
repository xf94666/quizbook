import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/logging/run_log.dart';

class ReleaseAsset {
  const ReleaseAsset({
    required this.name,
    required this.url,
    required this.size,
  });

  final String name;
  final String url;
  final int size;

  static ReleaseAsset? fromJson(Object? value) {
    if (value is! Map) return null;
    final name = '${value['name'] ?? ''}';
    final url = '${value['browser_download_url'] ?? ''}';
    if (name.isEmpty || url.isEmpty) return null;
    return ReleaseAsset(
      name: name,
      url: url,
      size: (value['size'] as num?)?.toInt() ?? 0,
    );
  }
}

class AppRelease {
  const AppRelease({
    required this.tag,
    required this.version,
    required this.name,
    required this.notes,
    required this.pageUrl,
    required this.assets,
  });

  final String tag;
  final String version;
  final String name;
  final String notes;
  final String pageUrl;
  final List<ReleaseAsset> assets;

  static AppRelease? fromJson(Object? value) {
    if (value is! Map) return null;
    final tag = '${value['tag_name'] ?? ''}';
    if (tag.isEmpty) return null;
    final assets = value['assets'];
    return AppRelease(
      tag: tag,
      version: normalizeVersion(tag),
      name: '${value['name'] ?? tag}',
      notes: '${value['body'] ?? ''}'.trim(),
      pageUrl: '${value['html_url'] ?? ''}',
      assets: assets is List
          ? assets.map(ReleaseAsset.fromJson).whereType<ReleaseAsset>().toList()
          : const [],
    );
  }

  ReleaseAsset? get androidAsset {
    for (final asset in assets) {
      if (asset.name.toLowerCase().endsWith('.apk')) return asset;
    }
    return null;
  }

  ReleaseAsset? get windowsAsset {
    for (final asset in assets) {
      final name = asset.name.toLowerCase();
      if (name.contains('windows') && name.endsWith('.zip')) return asset;
    }
    for (final asset in assets) {
      if (asset.name.toLowerCase().endsWith('.zip')) return asset;
    }
    return null;
  }

  ReleaseAsset? get windowsInstallerAsset {
    for (final asset in assets) {
      final name = asset.name.toLowerCase();
      if (name.contains('windows') && name.endsWith('.exe')) return asset;
    }
    for (final asset in assets) {
      if (asset.name.toLowerCase().endsWith('.exe')) return asset;
    }
    return null;
  }
}

String normalizeVersion(String tag) {
  var value = tag.trim();
  if (value.startsWith('v') || value.startsWith('V')) {
    value = value.substring(1);
  }
  final plus = value.indexOf('+');
  if (plus >= 0) value = value.substring(0, plus);
  return value;
}

int compareVersions(String left, String right) {
  List<int> parts(String value) {
    final out = <int>[];
    for (final piece in normalizeVersion(value).split('.')) {
      final match = RegExp(r'^\d+').firstMatch(piece);
      out.add(match == null ? 0 : int.parse(match.group(0)!));
    }
    while (out.length < 3) {
      out.add(0);
    }
    return out;
  }

  final a = parts(left);
  final b = parts(right);
  for (var i = 0; i < 3; i++) {
    if (a[i] != b[i]) return a[i].compareTo(b[i]);
  }
  return 0;
}

class UpdateController extends ChangeNotifier {
  UpdateController(
    this._preferences, {
    http.Client? client,
    this.allowNetwork = true,
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null;

  UpdateController.forTest()
    : _preferences = null,
      _client = http.Client(),
      _ownsClient = false,
      allowNetwork = false,
      currentVersion = '8.0.0',
      currentBuild = '80000',
      initialized = true;

  static const String _latestCheckKey = 'update.last_check.v1';
  static const String _releaseApi =
      'https://api.github.com/repos/xf94666/slipbook/releases/latest';
  static const String fallbackReleasePageUrl =
      'https://github.com/xf94666/slipbook/releases/latest';

  final SharedPreferences? _preferences;
  final http.Client _client;
  final bool _ownsClient;
  final bool allowNetwork;

  String currentVersion = '8.0.0';
  String currentBuild = '80000';
  bool initialized = false;
  bool checking = false;
  bool downloading = false;
  double progress = 0;
  String? error;
  String? downloadedPath;
  AppRelease? latest;
  DateTime? lastChecked;

  bool get hasUpdate =>
      latest != null && compareVersions(latest!.version, currentVersion) > 0;

  String get releasePageUrl {
    final pageUrl = latest?.pageUrl.trim() ?? '';
    return pageUrl.isEmpty ? fallbackReleasePageUrl : pageUrl;
  }

  ReleaseAsset? get pendingAsset {
    if (latest == null) return null;
    if (Platform.isAndroid) return latest!.androidAsset;
    return latest!.windowsInstallerAsset ?? latest!.windowsAsset;
  }

  Future<void> init() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (info.version.isNotEmpty) currentVersion = info.version;
      if (info.buildNumber.isNotEmpty) currentBuild = info.buildNumber;
    } catch (error) {
      await RunLog.instance.info('读取版本信息失败：$error');
    }
    final stamp = _preferences?.getInt(_latestCheckKey);
    if (stamp != null) {
      lastChecked = DateTime.fromMillisecondsSinceEpoch(stamp);
    }
    initialized = true;
    notifyListeners();
  }

  Future<bool> checkIfDue() async {
    if (!initialized || !allowNetwork) return false;
    final previous = lastChecked;
    if (previous != null &&
        DateTime.now().difference(previous) < const Duration(hours: 24)) {
      return hasUpdate;
    }
    return check(silent: true);
  }

  Future<bool> check({bool silent = false}) async {
    if (!allowNetwork) {
      error = '当前环境不检查更新';
      notifyListeners();
      return false;
    }
    if (checking) return hasUpdate;
    checking = true;
    error = null;
    if (!silent) notifyListeners();
    try {
      final response = await _client
          .get(
            Uri.parse(_releaseApi),
            headers: const {
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'slipbook-app',
            },
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        throw StateError('HTTP ${response.statusCode}');
      }
      final decoded = jsonDecode(response.body);
      final release = AppRelease.fromJson(decoded);
      if (release == null) {
        throw const FormatException('版本信息不完整');
      }
      latest = release;
      lastChecked = DateTime.now();
      await _preferences?.setInt(
        _latestCheckKey,
        lastChecked!.millisecondsSinceEpoch,
      );
      await RunLog.instance.info(
        '检查更新：当前 $currentVersion，远端 ${release.version}',
      );
      return hasUpdate;
    } catch (error) {
      this.error = '检查更新失败：$error';
      return false;
    } finally {
      checking = false;
      notifyListeners();
    }
  }

  Future<void> download() async {
    if (downloading) return;
    final asset = pendingAsset;
    if (asset == null) {
      error = Platform.isAndroid ? '这个版本没有 APK' : '这个版本没有 Windows 安装包';
      notifyListeners();
      return;
    }
    downloading = true;
    progress = 0;
    error = null;
    downloadedPath = null;
    notifyListeners();
    try {
      final directory = await _downloadDirectory();
      final safeName = asset.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final file = File('${directory.path}${Platform.pathSeparator}$safeName');
      if (await file.exists()) await file.delete();
      final request = http.Request('GET', Uri.parse(asset.url));
      final response = await _client
          .send(request)
          .timeout(const Duration(seconds: 30));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw StateError('HTTP ${response.statusCode}');
      }
      final total = response.contentLength ?? asset.size;
      var received = 0;
      final sink = file.openWrite();
      try {
        await for (final chunk in response.stream) {
          sink.add(chunk);
          received += chunk.length;
          if (total > 0) {
            progress = (received / total).clamp(0, 1);
            notifyListeners();
          }
        }
      } finally {
        await sink.close();
      }
      downloadedPath = file.path;
      progress = 1;
      await RunLog.instance.info('更新包已下载：${file.path}');
    } catch (error) {
      this.error = '下载失败：$error';
    } finally {
      downloading = false;
      notifyListeners();
    }
  }

  Future<Directory> _downloadDirectory() async {
    final root = Platform.isAndroid
        ? await getTemporaryDirectory()
        : await getDownloadsDirectory() ??
              await getApplicationDocumentsDirectory();
    final directory = Directory(
      '${root.path}${Platform.pathSeparator}SlipBook',
    );
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return directory;
  }

  Future<void> openDownloaded() async {
    final path = downloadedPath;
    if (path == null) return;
    if (Platform.isWindows) {
      if (path.toLowerCase().endsWith('.exe')) {
        try {
          await Process.start(
            path,
            const [
              '/VERYSILENT',
              '/SUPPRESSMSGBOXES',
              '/NORESTART',
              '/CLOSEAPPLICATIONS',
              '/RESTARTAPPLICATIONS',
            ],
            mode: ProcessStartMode.detached,
          );
        } catch (error) {
          this.error = '启动安装程序失败：$error';
          notifyListeners();
        }
        return;
      }
      await Process.start('explorer.exe', [
        '/select,',
        path,
      ], mode: ProcessStartMode.detached);
      return;
    }
    final result = await OpenFilex.open(
      path,
      type: Platform.isAndroid
          ? 'application/vnd.android.package-archive'
          : null,
    );
    if (result.type != ResultType.done) {
      error = '打开更新包失败：${result.message}';
      notifyListeners();
    }
  }

  @override
  void dispose() {
    if (_ownsClient) _client.close();
    super.dispose();
  }
}
