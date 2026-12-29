// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../core/logging/run_log.dart';
import '../data/api/api_client.dart';
import '../data/backup/auto_backup.dart';
import '../data/backup/backup_bridge.dart';
import '../data/db/app_database.dart';
import '../data/legacy/legacy_importer.dart';
import '../data/models/account.dart';
import '../data/models/entry.dart';
import '../data/models/library_file.dart';
import '../data/repositories/entry_repository.dart';
import '../data/repositories/file_repository.dart';
import '../data/repositories/template_repository.dart';
import '../data/share/entry_share.dart';
import '../data/storage/file_store.dart';
import 'entries_controller.dart';
import 'files_controller.dart';
import 'inbox_controller.dart';
import 'settings_controller.dart';
import 'templates_controller.dart';

class SessionController extends ChangeNotifier {
  SessionController._({
    required SharedPreferences preferences,
    required AppDatabase database,
    required EntryRepository repository,
    required EntriesController entries,
    required FilesController files,
    required InboxController inbox,
    required TemplatesController templates,
  }) : _preferences = preferences,
       _database = database,
       _repository = repository,
       _entries = entries,
       _files = files,
       _inbox = inbox,
       _templates = templates;

  SessionController.test({
    required SharedPreferences preferences,
    required EntriesController entries,
    required EntryRepository repository,
    FilesController? files,
    InboxController? inbox,
    TemplatesController? templates,
  }) : _preferences = preferences,
       _database = null,
       _repository = repository,
       _entries = entries,
       _files = files ?? FilesController.empty(),
       _inbox = inbox ?? InboxController.empty(),
       _templates = templates ?? TemplatesController.empty();

  static const String _accountKey = 'account.v1';
  static const String _deviceKey = 'device.v1';
  static const String _autoBackupKey = 'auto_backup.v1.last';
  static const String _autoBackupLocationKey = 'auto_backup.v1.location';

  final SharedPreferences _preferences;
  AppDatabase? _database;
  EntryRepository _repository;
  EntriesController _entries;
  FilesController _files;
  final InboxController _inbox;
  final TemplatesController _templates;
  Account? _account;
  SyncState _sync = const SyncState();
  bool _syncBusy = false;
  String _syncError = '';
  Timer? _autoBackupTimer;
  bool _autoBackupRunning = false;
  bool _disposed = false;
  DateTime? _lastAutoBackupAt;
  String? _autoBackupLocation;

  static Future<SessionController> create(SharedPreferences preferences) async {
    final database = await AppDatabase.open();
    final repository = SqliteEntryRepository(database);
    final entries = EntriesController(repository);
    await entries.load();
    final fileRepository = SqliteFileRepository(database);
    final files = FilesController(fileRepository);
    await files.load();
    final inbox = InboxController();
    await inbox.load();
    final templateRepository = SqliteTemplateRepository(database);
    final templates = TemplatesController(templateRepository);
    await templates.load();
    final controller = SessionController._(
      preferences: preferences,
      database: database,
      repository: repository,
      entries: entries,
      files: files,
      inbox: inbox,
      templates: templates,
    );
    await controller._restoreAccount();
    controller._lastAutoBackupAt = DateTime.tryParse(
      preferences.getString(_autoBackupKey) ?? '',
    );
    controller._autoBackupLocation = preferences.getString(
      _autoBackupLocationKey,
    );
    controller._startAutoBackup();
    return controller;
  }

  Account? get account => _account;
  bool get loggedIn => _account != null;
  EntriesController get entries => _entries;
  FilesController get files => _files;
  InboxController get inbox => _inbox;
  TemplatesController get templates => _templates;
  EntryRepository get repository => _repository;
  SyncState get sync => _sync;
  bool get syncBusy => _syncBusy;
  String get syncError => _syncError;
  String get draftPrefix => _account?.id ?? 'local';
  DateTime? get lastAutoBackupAt => _lastAutoBackupAt;
  bool get autoBackupRunning => _autoBackupRunning;
  String? get autoBackupLocation => _autoBackupLocation;

  void _startAutoBackup() {
    _autoBackupTimer?.cancel();
    // 每 5 分钟看一次是否到期，周期最短可设到 1 小时。
    _autoBackupTimer = Timer.periodic(const Duration(minutes: 5), (_) {
      _maybeAutoBackup();
    });
    Future<void>.delayed(const Duration(seconds: 5), _maybeAutoBackup);
  }

  Future<void> _maybeAutoBackup() async {
    if (_disposed || _database == null || _autoBackupRunning) return;
    final hours = SettingsController.readAutoBackupInterval(_preferences);
    if (!AutoBackupService.isDue(_lastAutoBackupAt, DateTime.now(), hours)) {
      return;
    }
    try {
      await backupNow();
    } catch (error) {
      await RunLog.instance.error('自动备份失败：$error');
    }
  }

  /// 立即生成一份带 manifest 校验的 ZIP 自动备份。
  Future<AutoBackupResult?> backupNow() async {
    final current = _database;
    final dbPath = current?.path;
    if (_disposed || current == null || dbPath == null || _autoBackupRunning) {
      return null;
    }
    _autoBackupRunning = true;
    notifyListeners();
    try {
      final hours = SettingsController.readAutoBackupInterval(_preferences);
      final result = await AutoBackupService.run(
        directory: Directory(p.join(p.dirname(dbPath), 'backups')),
        entries: _entries.all,
        files: _files.files,
        categories: _entries.categories,
        templates: _templates.templates,
        store: FileStore.instance,
        accountName: _account?.name ?? '本机',
        keepCount: AutoBackupService.keepCountFor(hours),
      );
      _lastAutoBackupAt = DateTime.now();
      final location = Platform.isAndroid
          ? (result.publicPath != null
                ? BackupBridge.androidPublicLocation
                : p.dirname(result.path))
          : p.dirname(result.path);
      _autoBackupLocation = location;
      await _preferences.setString(
        _autoBackupKey,
        _lastAutoBackupAt!.toIso8601String(),
      );
      await _preferences.setString(_autoBackupLocationKey, location);
      await RunLog.instance.info(
        '自动备份完成：${result.export.manifest.entryCount} 条条目，'
        '${result.export.manifest.originalCount} 份原件，位置：$location',
      );
      return result;
    } finally {
      _autoBackupRunning = false;
      notifyListeners();
    }
  }

  Future<List<AutoBackupEntry>> listAutoBackups() async {
    if (Platform.isAndroid) {
      final public = await BackupBridge.list();
      if (public.isNotEmpty) return public;
    }
    final dbPath = _database?.path;
    if (dbPath == null) return const [];
    return AutoBackupService.list(
      Directory(p.join(p.dirname(dbPath), 'backups')),
    );
  }

  Future<String> autoBackupDirectoryDisplay() async {
    if (Platform.isAndroid) {
      final public = await BackupBridge.list();
      if (public.isNotEmpty) return BackupBridge.androidPublicLocation;
      final dbPath = _database?.path;
      if (dbPath != null) {
        final local = Directory(p.join(p.dirname(dbPath), 'backups'));
        if ((await AutoBackupService.list(local)).isNotEmpty) {
          return local.path;
        }
      }
      return BackupBridge.androidPublicLocation;
    }
    final dbPath = _database?.path;
    if (dbPath == null) return _autoBackupLocation ?? '';
    return p.join(p.dirname(dbPath), 'backups');
  }

  String get deviceName {
    final raw = _preferences.getString(_deviceKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final data = jsonDecode(raw);
        if (data is Map && '${data['name'] ?? ''}'.isNotEmpty) {
          return '${data['name']}';
        }
      } catch (_) {}
    }
    return Platform.isWindows ? 'Windows 电脑' : 'Android 设备';
  }

  String get deviceId {
    final raw = _preferences.getString(_deviceKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final data = jsonDecode(raw);
        if (data is Map && '${data['id'] ?? ''}'.isNotEmpty) {
          return '${data['id']}';
        }
      } catch (_) {}
    }
    final id = 'dev_${const Uuid().v4()}';
    _preferences.setString(
      _deviceKey,
      jsonEncode({'id': id, 'name': deviceName}),
    );
    return id;
  }

  Future<void> renameDevice(String value) async {
    final name = value.replaceAll(RegExp(r'[\r\n\t]'), ' ').trim();
    if (name.isEmpty) return;
    final safe = name.length > 24 ? name.substring(0, 24) : name;
    await _preferences.setString(
      _deviceKey,
      jsonEncode({'id': deviceId, 'name': safe}),
    );
    notifyListeners();
  }

  String get syncHash {
    final list = [..._entries.all]..sort((a, b) => a.id.compareTo(b.id));
    final trash = [..._entries.trash]..sort((a, b) => a.id.compareTo(b.id));
    Map<String, Object?> payloadOf(Entry entry) => {
      'id': entry.id,
      'title': entry.title,
      'body': entry.body,
      'category': entry.category,
      'tags': entry.tags,
      'createdAt': entry.createdAt.toIso8601String(),
      'updatedAt': entry.updatedAt.toIso8601String(),
      'pinned': entry.pinned,
      'files': entry.linkedFileIds,
    };
    final payload = {
      'version': 3,
      'entries': list.map(payloadOf).toList(),
      'trash': trash
          .map(
            (entry) => {
              ...payloadOf(entry),
              'trashedAt': entry.trashedAt?.toIso8601String(),
            },
          )
          .toList(),
      'files': ([..._files.files]..sort((a, b) => a.id.compareTo(b.id)))
          .map(
            (file) => {
              'id': file.id,
              'name': file.name,
              'category': file.category,
              'ext': file.ext,
              'size': file.size,
              'storedName': file.storedName,
              'tags': file.tags,
              'createdAt': file.createdAt.toIso8601String(),
              'updatedAt': file.updatedAt.toIso8601String(),
            },
          )
          .toList(),
      'categories': _entries.categories,
    };
    return sha256.convert(utf8.encode(jsonEncode(payload))).toString();
  }

  Map<String, int> get syncSummary => {
    'records': _entries.all.length,
    'files': _files.files.length,
    'categories': _entries.categoryCount,
  };

  Future<void> _restoreAccount() async {
    final raw = _preferences.getString(_accountKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final data = jsonDecode(raw);
      if (data is! Map) return;
      final account = Account.fromJson(Map<String, dynamic>.from(data));
      if (!account.isValid) return;
      await _activate(account);
    } catch (_) {
      await _preferences.remove(_accountKey);
    }
  }

  Future<void> login({
    required String server,
    required String name,
    required String password,
  }) async {
    final client = ApiClient(server);
    try {
      final result = await client.login(name.trim(), password);
      final account = _accountFromResult(client.baseUrl, result);
      await _preferences.setString(_accountKey, jsonEncode(account.toJson()));
      await _activate(account);
      await RunLog.instance.info('登录成功：${account.name}');
    } catch (error) {
      await RunLog.instance.error('登录失败：$error');
      rethrow;
    } finally {
      client.close();
    }
  }

  Future<void> register({
    required String server,
    required String name,
    required String password,
    String invite = '',
  }) async {
    final client = ApiClient(server);
    try {
      final result = await client.register(
        name.trim(),
        password,
        invite: invite,
      );
      final account = _accountFromResult(client.baseUrl, result);
      await _preferences.setString(_accountKey, jsonEncode(account.toJson()));
      await _activate(account);
      await RunLog.instance.info('注册成功：${account.name}');
    } catch (error) {
      await RunLog.instance.error('注册失败：$error');
      rethrow;
    } finally {
      client.close();
    }
  }

  Account _accountFromResult(String server, AuthResult result) {
    final user = result.user;
    return Account(
      id: '${user['id'] ?? ''}',
      name: '${user['name'] ?? user['username'] ?? ''}',
      server: server,
      token: result.token,
      user: user,
    );
  }

  Future<void> logout() async {
    final current = _account;
    if (current != null) {
      final client = ApiClient(current.server);
      try {
        await client.logout(current.token);
      } catch (error) {
        await RunLog.instance.error('退出账号时通知服务器失败：$error');
      } finally {
        client.close();
      }
    }
    await _preferences.remove(_accountKey);
    await _activate(null);
    await RunLog.instance.info('已退出账号');
  }

  Future<void> _activate(Account? account) async {
    final database = await AppDatabase.open(owner: account?.id);
    final repository = SqliteEntryRepository(database);
    final entries = EntriesController(repository);
    await entries.load();
    final fileRepository = SqliteFileRepository(database);
    final files = FilesController(fileRepository);
    await files.load();
    final oldFiles = _files;
    final oldDatabase = _database;
    _database = database;
    _repository = repository;
    _entries = entries;
    _files = files;
    _account = account;
    _sync = const SyncState();
    _syncError = '';
    notifyListeners();
    if (oldDatabase != null && oldDatabase != database) {
      await oldDatabase.close();
    }
    if (oldFiles != files) oldFiles.dispose();
    if (account != null) {
      // 登录后静默检查一次指针，失败不影响进入应用。
      Future<void>.microtask(checkSync);
    }
  }

  Future<void> checkSync() async {
    final current = _account;
    if (current == null || _syncBusy) return;
    _syncBusy = true;
    _syncError = '';
    notifyListeners();
    final client = ApiClient(current.server);
    try {
      final snapshot = await client.syncCheck(
        current.token,
        deviceId: deviceId,
        deviceName: deviceName,
        hash: syncHash,
        summary: syncSummary,
      );
      _sync = SyncState.fromSnapshot(snapshot);
    } catch (error) {
      _sync = SyncState(status: 'offline', error: '$error');
      _syncError = '$error';
    } finally {
      _syncBusy = false;
      client.close();
      notifyListeners();
    }
  }

  Future<void> commitSync({bool force = false}) async {
    final current = _account;
    if (current == null || _syncBusy) return;
    _syncBusy = true;
    _syncError = '';
    notifyListeners();
    final client = ApiClient(current.server);
    try {
      final snapshot = await client.syncCommit(
        current.token,
        deviceId: deviceId,
        deviceName: deviceName,
        hash: syncHash,
        baseSeq: _sync.seq,
        summary: syncSummary,
        force: force,
      );
      _sync = SyncState.fromSnapshot(snapshot);
    } catch (error) {
      _sync = _sync.copyWith(status: 'offline', error: '$error');
      _syncError = '$error';
    } finally {
      _syncBusy = false;
      client.close();
      notifyListeners();
    }
  }

  List<Entry> get allEntries => _entries.all;

  Future<LegacyInspection> inspectLegacy(File zipFile) {
    final current = _database;
    if (current == null) {
      throw StateError('当前没有可导入的数据库');
    }
    return LegacyImporter(
      entries: _repository,
      files: SqliteFileRepository(current),
      store: FileStore.instance,
      database: current,
    ).inspect(zipFile);
  }

  Future<LegacyImportReport> importLegacy(File zipFile) async {
    final current = _database;
    if (current == null) {
      throw StateError('当前没有可导入的数据库');
    }
    final report = await LegacyImporter(
      entries: _repository,
      files: SqliteFileRepository(current),
      store: FileStore.instance,
      database: current,
      templates: _templates,
    ).import(zipFile);
    await _entries.load();
    await _files.load();
    await _templates.load();
    await RunLog.instance.info(
      '导入旧版数据：记录 ${report.records}，资料 ${report.files}，'
      '分类 ${report.categories}，跳过 ${report.skipped}，失败 ${report.failed}',
    );
    notifyListeners();
    return report;
  }

  Future<int> importFiles(List<String> paths, {String category = ''}) async {
    final imported = await importFilesDetailed(paths, category: category);
    return imported.length;
  }

  Future<List<LibraryFile>> importFilesDetailed(
    List<String> paths, {
    String category = '',
  }) async {
    final imported = await _files.importPaths(paths, category: category);
    for (final file in imported) {
      await _repository.saveEntry(
        Entry(
          id: 'file_${file.id}',
          title: file.name,
          body: file.note,
          category: file.category,
          tags: file.tags,
          linkedFileIds: [file.id],
          createdAt: file.createdAt,
          updatedAt: file.updatedAt,
          history: const [],
        ),
      );
    }
    await _entries.load();
    if (imported.isNotEmpty) {
      await RunLog.instance.info('导入资料文件 ${imported.length} 个');
    }
    notifyListeners();
    return imported;
  }

  static const Set<String> markdownImportExtensions = {'.md', '.markdown'};
  static const int maxMarkdownImportBytes = 2 * 1024 * 1024;

  /// 拖入/选择文件导入（B23）：
  /// - `.md` / `.markdown` 按 UTF-8 读成正文，创建普通条目（标题取文件名）；
  /// - 其他文件仍作为资料文件复制保存，并生成带关联资料的条目，由系统应用打开。
  Future<DocumentImportResult> importDocumentsDetailed(
    List<String> paths, {
    String category = '',
  }) async {
    var documents = 0;
    var files = 0;
    var failed = 0;
    final errors = <String>[];
    final others = <String>[];
    for (final path in paths) {
      final ext = p.extension(path).toLowerCase();
      if (!markdownImportExtensions.contains(ext)) {
        others.add(path);
        continue;
      }
      try {
        final file = File(path);
        if (!await file.exists()) {
          failed += 1;
          errors.add('${p.basename(path)}：文件不存在');
          continue;
        }
        if (await file.length() > maxMarkdownImportBytes) {
          failed += 1;
          errors.add('${p.basename(path)}：文档超过 2MB，未导入');
          continue;
        }
        final bytes = await file.readAsBytes();
        var text = utf8.decode(bytes, allowMalformed: true);
        if (text.startsWith('\uFEFF')) text = text.substring(1);
        final rawName = p.basenameWithoutExtension(path).trim();
        final now = DateTime.now();
        final entry = Entry(
          id: 'doc_${const Uuid().v4()}',
          title: rawName.isEmpty ? '未命名文档' : rawName,
          body: text,
          category: category,
          tags: const [],
          linkedFileIds: const [],
          createdAt: now,
          updatedAt: now,
          history: [
            EntryHistory(
              at: now,
              delta: text.length,
              size: text.length,
              first: true,
            ),
          ],
        );
        await _repository.saveEntry(entry);
        documents += 1;
      } catch (error) {
        failed += 1;
        errors.add('${p.basename(path)}：$error');
      }
    }
    if (others.isNotEmpty) {
      final imported = await importFilesDetailed(others, category: category);
      files = imported.length;
      failed += others.length - imported.length;
    }
    if (documents > 0) await _entries.load();
    if (documents > 0 || files > 0) {
      await RunLog.instance.info('导入文档 $documents 篇，资料 $files 个');
      notifyListeners();
    }
    return DocumentImportResult(
      documents: documents,
      files: files,
      failed: failed,
      errors: errors,
    );
  }

  /// 导入局域网/分享收到的条目包，返回成功导入的缓存路径。
  Future<List<String>> importSharedEntries(List<String> paths) async {
    final imported = <String>[];
    for (final path in paths) {
      try {
        final file = File(path);
        if (!await file.exists()) continue;
        if (await file.length() > 2 * 1024 * 1024) {
          await RunLog.instance.error('条目分享包过大：$path');
          continue;
        }
        final payload = EntrySharePayload.tryParse(await file.readAsString());
        if (payload == null) {
          await RunLog.instance.error('条目分享包格式不正确：$path');
          continue;
        }
        await _repository.saveEntry(payload.toEntry());
        imported.add(path);
      } catch (error) {
        await RunLog.instance.error('导入分享条目失败：$path $error');
      }
    }
    if (imported.isEmpty) return imported;
    await _entries.load();
    await RunLog.instance.info('导入分享条目 ${imported.length} 条');
    notifyListeners();
    return imported;
  }

  @override
  void dispose() {
    _disposed = true;
    _autoBackupTimer?.cancel();
    _entries.dispose();
    _files.dispose();
    _inbox.dispose();
    _templates.dispose();
    _database?.close();
    super.dispose();
  }
}

/// 拖入/选择文档导入后的结果汇总。
class DocumentImportResult {
  const DocumentImportResult({
    required this.documents,
    required this.files,
    required this.failed,
    this.errors = const [],
  });

  final int documents;
  final int files;
  final int failed;
  final List<String> errors;

  int get total => documents + files;
  bool get hasFailures => failed > 0;

  String get label {
    final parts = <String>[];
    if (documents > 0) parts.add('已导入 $documents 篇文档');
    if (files > 0) parts.add('$files 份资料');
    if (parts.isEmpty) return failed > 0 ? '没有导入任何文件' : '没有可导入的文件';
    final head = parts.join('、');
    return failed > 0 ? '$head；$failed 个失败' : head;
  }
}
