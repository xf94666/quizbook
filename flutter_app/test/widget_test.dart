import 'dart:io';

import 'package:cross_file/cross_file.dart'; // ignore: depend_on_referenced_packages
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:slipbook/core/theme/app_theme.dart';
import 'package:slipbook/data/models/entry.dart';
import 'package:slipbook/data/models/library_file.dart';
import 'package:slipbook/data/repositories/entry_repository.dart';
import 'package:slipbook/data/repositories/file_repository.dart';
import 'package:slipbook/data/storage/file_store.dart';
import 'package:slipbook/features/editor/entry_editor_page.dart';
import 'package:slipbook/features/editor/markdown_toolbar.dart';
import 'package:slipbook/features/entries/entries_page.dart';
import 'package:slipbook/features/editor/live_markdown_editor.dart';
import 'package:slipbook/main.dart';
import 'package:slipbook/state/draft_store.dart';
import 'package:slipbook/state/entries_controller.dart';
import 'package:slipbook/state/files_controller.dart';
import 'package:slipbook/state/session_controller.dart';
import 'package:slipbook/state/settings_controller.dart';
import 'package:slipbook/state/update_controller.dart';
import 'package:slipbook/widgets/entry_more_menu.dart';
import 'package:slipbook/widgets/markdown_view.dart';

class _FakeRepository implements EntryRepository {
  final List<Entry> entries = [];
  final Set<String> categories = {};
  final Set<String> tags = {};

  @override
  Future<void> deleteCategory(String name) async {
    categories.remove(name);
    for (var i = 0; i < entries.length; i++) {
      if (entries[i].category == name) {
        entries[i] = entries[i].copyWith(category: '');
      }
    }
  }

  @override
  Future<void> deleteEntry(String id) async {
    entries.removeWhere((entry) => entry.id == id);
  }

  @override
  Future<void> restoreEntry(String id) async {}

  @override
  Future<void> trashEntry(String id) async {}

  @override
  Future<void> purgeExpiredTrash({
    Duration keep = const Duration(days: 30),
  }) async {}

  @override
  Future<Entry?> getEntry(String id) async {
    for (final entry in entries) {
      if (entry.id == id) return entry;
    }
    return null;
  }

  @override
  Future<List<String>> listCategories() async => categories.toList()..sort();

  @override
  Future<void> saveCategory(String name) async {
    if (name.trim().isNotEmpty) categories.add(name.trim());
  }

  @override
  Future<List<Entry>> listEntries() async {
    final list = [...entries]
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  @override
  Future<List<Entry>> listTrash() async => [];

  @override
  Future<List<String>> listTags() async {
    final values = {...tags};
    for (final entry in entries) {
      values.addAll(entry.tags);
    }
    return values.toList()..sort();
  }

  @override
  Future<void> saveTag(String name) async {
    if (name.trim().isNotEmpty) tags.add(name.trim());
  }

  @override
  Future<void> renameTag(String from, String to) async {
    tags.remove(from);
    tags.add(to);
    for (var i = 0; i < entries.length; i++) {
      if (entries[i].tags.contains(from)) {
        entries[i] = entries[i].copyWith(
          tags: entries[i].tags
              .map((tag) => tag == from ? to : tag)
              .toSet()
              .toList(),
        );
      }
    }
  }

  @override
  Future<void> deleteTag(String name) async {
    tags.remove(name);
    for (var i = 0; i < entries.length; i++) {
      if (entries[i].tags.contains(name)) {
        entries[i] = entries[i].copyWith(
          tags: entries[i].tags.where((tag) => tag != name).toList(),
        );
      }
    }
  }

  @override
  Future<void> renameCategory(String from, String to) async {
    categories.remove(from);
    categories.add(to);
    for (var i = 0; i < entries.length; i++) {
      if (entries[i].category == from) {
        entries[i] = entries[i].copyWith(category: to);
      }
    }
  }

  @override
  Future<void> saveEntry(Entry entry) async {
    entries.removeWhere((item) => item.id == entry.id);
    entries.add(entry);
    if (entry.category.isNotEmpty) categories.add(entry.category);
    tags.addAll(entry.tags);
  }
}

class _SlowRepository extends _FakeRepository {
  @override
  Future<void> saveEntry(Entry entry) async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await super.saveEntry(entry);
  }
}

class _FakeFileRepository implements FileRepository {
  final List<LibraryFile> files = [];

  @override
  Future<List<LibraryFile>> listFiles() async => [...files];

  @override
  Future<LibraryFile?> getFile(String id) async {
    for (final file in files) {
      if (file.id == id) return file;
    }
    return null;
  }

  @override
  Future<void> saveFile(LibraryFile file) async {
    files.removeWhere((item) => item.id == file.id);
    files.add(file);
  }

  @override
  Future<void> deleteFile(String id) async {
    files.removeWhere((item) => item.id == id);
  }
}

final class _FakePlatformFile extends PlatformFile {
  _FakePlatformFile(this._file);

  final File _file;

  @override
  String get name => p.basename(_file.path);

  @override
  Uri get uri => _file.uri;

  @override
  XFile get xFile => XFile(_file.path);

  @override
  int? lengthSync() => _file.lengthSync();

  @override
  Future<int?> length() async => await _file.length();

  @override
  Future<Uint8List> readAsBytes() => _file.readAsBytes();

  @override
  Stream<Uint8List> readAsByteStream() =>
      _file.openRead().map(Uint8List.fromList);
}

class _FakeFilePickerPlatform extends FilePickerPlatform {
  _FakeFilePickerPlatform(this.picked);

  final List<PlatformFile> picked;

  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    return picked;
  }
}

void useViewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _pumpSlipBookApp(
  WidgetTester tester,
  _FakeRepository repository, {
  FilesController? files,
  Map<String, Object> initialPrefs = const {},
}) async {
  SharedPreferences.setMockInitialValues(initialPrefs);
  final entries = EntriesController(repository);
  await entries.load();
  final preferences = await SharedPreferences.getInstance();
  final settings = SettingsController(preferences);
  final drafts = DraftStore(preferences);
  final session = SessionController.test(
    preferences: preferences,
    entries: entries,
    repository: repository,
    files: files,
  );
  final updates = UpdateController.forTest();
  addTearDown(() {
    entries.dispose();
    settings.dispose();
    updates.dispose();
  });
  await tester.pumpWidget(
    SlipBookApp(
      session: session,
      settings: settings,
      drafts: drafts,
      updates: updates,
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('新建并保存一条 Markdown 条目', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final repository = _FakeRepository();
    final entries = EntriesController(repository);
    await entries.load();
    final preferences = await SharedPreferences.getInstance();
    final settings = SettingsController(preferences);
    final drafts = DraftStore(preferences);
    final session = SessionController.test(
      preferences: preferences,
      entries: entries,
      repository: repository,
    );
    final updates = UpdateController.forTest();

    await tester.pumpWidget(
      SlipBookApp(
        session: session,
        settings: settings,
        drafts: drafts,
        updates: updates,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('还没有条目'), findsOneWidget);
    await tester.tap(find.byTooltip('新建条目'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('新建条目'), findsWidgets);
    await tester.tap(find.text('用 Markdown 写点什么…'));
    await tester.pump();
    final fields = find.byType(TextField);
    await tester.enterText(fields.first, '测试标题');
    await tester.enterText(fields.last, '# 正文\n\n- 列表');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('editor-save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('测试标题'), findsOneWidget);
    expect(repository.entries, hasLength(1));

    await tester.tap(find.text('测试标题'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byTooltip('编辑'), findsOneWidget);

    await tester.tap(find.byTooltip('返回'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.byIcon(Icons.calendar_month_outlined));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.textContaining('本月'), findsOneWidget);
    expect(find.text('这一天没有改动'), findsNothing);

    entries.dispose();
    settings.dispose();
    updates.dispose();
  });

  testWidgets('我的页可快速新建、改名和删除标签与分类', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final repository = _FakeRepository();
    final entries = EntriesController(repository);
    await entries.load();
    final preferences = await SharedPreferences.getInstance();
    final settings = SettingsController(preferences);
    final drafts = DraftStore(preferences);
    final session = SessionController.test(
      preferences: preferences,
      entries: entries,
      repository: repository,
    );
    final updates = UpdateController.forTest();

    await tester.pumpWidget(
      SlipBookApp(
        session: session,
        settings: settings,
        drafts: drafts,
        updates: updates,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('新建分类'), findsNothing);
    expect(find.byTooltip('新建标签'), findsNothing);
    await tester.scrollUntilVisible(find.text('模板'), 200);
    await tester.pumpAndSettle();
    expect(find.text('模板'), findsOneWidget);

    final tagRow = find.text('标签');
    await tester.ensureVisible(tagRow);
    await tester.pumpAndSettle();
    await tester.tap(tagRow);
    await tester.pumpAndSettle();
    expect(find.text('标签管理'), findsOneWidget);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '易错');
    await tester.tap(find.text('创建'));
    await tester.pumpAndSettle();
    expect(repository.tags, contains('易错'));
    expect(find.text('#易错'), findsOneWidget);

    await tester.tap(find.byTooltip('改名'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      '复习',
    );
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('#复习'), findsOneWidget);
    expect(find.text('#易错'), findsNothing);

    await tester.tap(find.byTooltip('删除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(repository.tags, isEmpty);

    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    final categoryRow = find.text('分类');
    await tester.ensureVisible(categoryRow);
    await tester.pumpAndSettle();
    await tester.tap(categoryRow);
    await tester.pumpAndSettle();
    expect(find.text('分类管理'), findsOneWidget);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '数学');
    await tester.tap(find.text('创建'));
    await tester.pumpAndSettle();
    expect(repository.categories, contains('数学'));
    expect(find.text('数学'), findsOneWidget);

    entries.dispose();
    settings.dispose();
    updates.dispose();
  });

  testWidgets('编辑页可撤销和重做表格删除操作', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final repository = _FakeRepository();
    final now = DateTime(2026, 12, 26, 18);
    repository.entries.add(
      Entry(
        id: 'e-undo',
        title: '撤销测试',
        body: '| A | B |\n| --- | --- |\n| 1 | 2 |',
        category: '',
        tags: const [],
        linkedFileIds: const [],
        createdAt: now,
        updatedAt: now,
        history: const [],
      ),
    );
    final entries = EntriesController(repository);
    await entries.load();
    final preferences = await SharedPreferences.getInstance();
    final settings = SettingsController(preferences);
    final drafts = DraftStore(preferences);
    final session = SessionController.test(
      preferences: preferences,
      entries: entries,
      repository: repository,
    );
    final updates = UpdateController.forTest();

    await tester.pumpWidget(
      SlipBookApp(
        session: session,
        settings: settings,
        drafts: drafts,
        updates: updates,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('撤销测试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byTooltip('编辑'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.byType(MarkdownView).first, warnIfMissed: false);
    await tester.pumpAndSettle();
    final bodyField = find.descendant(
      of: find.byType(LiveMarkdownEditor),
      matching: find.byType(TextField),
    );
    // B12：表格改为直接编辑 Markdown 源码。
    expect(find.textContaining('表格：直接编辑 Markdown 源码'), findsOneWidget);
    await tester.enterText(bodyField, '| A | B |\n| --- | --- |');
    await tester.pumpAndSettle();
    final editor = tester.widget<LiveMarkdownEditor>(
      find.byType(LiveMarkdownEditor),
    );
    expect(editor.controller.text, isNot(contains('| 1 | 2 |')));

    await tester.tap(find.byTooltip('撤销'));
    await tester.pumpAndSettle();
    expect(editor.controller.text, contains('| 1 | 2 |'));

    await tester.tap(find.byTooltip('重做'));
    await tester.pumpAndSettle();
    expect(editor.controller.text, isNot(contains('| 1 | 2 |')));

    await tester.tap(find.byType(MarkdownView).first, warnIfMissed: false);
    await tester.pumpAndSettle();
    await tester.enterText(bodyField, '');
    await tester.pumpAndSettle();
    expect(editor.controller.text, isEmpty);

    await tester.tap(find.byTooltip('撤销'));
    await tester.pumpAndSettle();
    expect(editor.controller.text, contains('| A | B |'));
    entries.dispose();
    settings.dispose();
    updates.dispose();
  });

  testWidgets('无改动保存不刷新更新时间与历史，编辑保存保留置顶', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final repository = _FakeRepository();
    final old = DateTime(2026, 12, 20, 9);
    repository.entries.add(
      Entry(
        id: 'e-pinned',
        title: '置顶条目',
        body: '正文',
        category: '',
        tags: const [],
        linkedFileIds: const [],
        createdAt: old,
        updatedAt: old,
        history: const [],
        pinned: true,
      ),
    );
    final entries = EntriesController(repository);
    await entries.load();
    final preferences = await SharedPreferences.getInstance();
    final settings = SettingsController(preferences);
    final drafts = DraftStore(preferences);
    final session = SessionController.test(
      preferences: preferences,
      entries: entries,
      repository: repository,
    );
    final updates = UpdateController.forTest();

    await tester.pumpWidget(
      SlipBookApp(
        session: session,
        settings: settings,
        drafts: drafts,
        updates: updates,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.text('置顶条目'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byTooltip('编辑'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const ValueKey('editor-save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(repository.entries.single.updatedAt, old);
    expect(repository.entries.single.history, isEmpty);
    expect(find.byType(LiveMarkdownEditor), findsNothing);

    await tester.tap(find.byTooltip('编辑'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(find.byType(TextField).first, '置顶条目改');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('editor-save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    final saved = repository.entries.single;
    expect(saved.title, '置顶条目改');
    expect(saved.pinned, isTrue);
    expect(saved.updatedAt.isAfter(old), isTrue);
    expect(saved.history, hasLength(1));

    entries.dispose();
    settings.dispose();
    updates.dispose();
  });

  testWidgets('详情页可点击任务勾选框并写回正文', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final repository = _FakeRepository();
    final old = DateTime(2026, 12, 20, 9);
    repository.entries.add(
      Entry(
        id: 'e-task',
        title: '任务清单',
        body: '- [ ] 第一项\n- [x] 第二项',
        category: '',
        tags: const [],
        linkedFileIds: const [],
        createdAt: old,
        updatedAt: old,
        history: const [],
      ),
    );
    final entries = EntriesController(repository);
    await entries.load();
    final preferences = await SharedPreferences.getInstance();
    final settings = SettingsController(preferences);
    final drafts = DraftStore(preferences);
    final session = SessionController.test(
      preferences: preferences,
      entries: entries,
      repository: repository,
    );
    final updates = UpdateController.forTest();

    await tester.pumpWidget(
      SlipBookApp(
        session: session,
        settings: settings,
        drafts: drafts,
        updates: updates,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.text('任务清单'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(Checkbox), findsNWidgets(2));

    await tester.tap(find.byType(Checkbox).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final saved = repository.entries.single;
    expect(saved.body, '- [x] 第一项\n- [x] 第二项');
    expect(saved.updatedAt.isAfter(old), isTrue);
    expect(tester.widget<Checkbox>(find.byType(Checkbox).first).value, isTrue);

    entries.dispose();
    settings.dispose();
    updates.dispose();
  });

  testWidgets('编辑页即时渲染按 Ctrl+A 切到原文并全选', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    SharedPreferences.setMockInitialValues({});
    final repository = _FakeRepository();
    final now = DateTime(2026, 12, 20, 9);
    repository.entries.add(
      Entry(
        id: 'e-ctrl-a',
        title: '全选测试',
        body: '第一段\n\n第二段',
        category: '',
        tags: const [],
        linkedFileIds: const [],
        createdAt: now,
        updatedAt: now,
        history: const [],
      ),
    );
    final entries = EntriesController(repository);
    await entries.load();
    final preferences = await SharedPreferences.getInstance();
    final settings = SettingsController(preferences);
    final drafts = DraftStore(preferences);
    final session = SessionController.test(
      preferences: preferences,
      entries: entries,
      repository: repository,
    );
    final updates = UpdateController.forTest();

    await tester.pumpWidget(
      SlipBookApp(
        session: session,
        settings: settings,
        drafts: drafts,
        updates: updates,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.text('全选测试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byTooltip('编辑'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byType(MarkdownView).first, warnIfMissed: false);
    await tester.pump();
    await tester.showKeyboard(find.byType(TextField).last);
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Markdown 原文'), findsOneWidget);
    final bodyField = tester.widget<TextField>(find.byType(TextField).last);
    expect(bodyField.controller!.text, '第一段\n\n第二段');
    expect(bodyField.controller!.selection.baseOffset, 0);
    expect(bodyField.controller!.selection.extentOffset, '第一段\n\n第二段'.length);

    entries.dispose();
    settings.dispose();
    updates.dispose();
  });

  testWidgets('编辑页长按渲染块切到原文并选中该块', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    SharedPreferences.setMockInitialValues({});
    final repository = _FakeRepository();
    final now = DateTime(2026, 12, 20, 9);
    repository.entries.add(
      Entry(
        id: 'e-long-press',
        title: '长按选择测试',
        body: '第一段\n\n第二段',
        category: '',
        tags: const [],
        linkedFileIds: const [],
        createdAt: now,
        updatedAt: now,
        history: const [],
      ),
    );
    final entries = EntriesController(repository);
    await entries.load();
    final preferences = await SharedPreferences.getInstance();
    final settings = SettingsController(preferences);
    final drafts = DraftStore(preferences);
    final session = SessionController.test(
      preferences: preferences,
      entries: entries,
      repository: repository,
    );
    final updates = UpdateController.forTest();

    await tester.pumpWidget(
      SlipBookApp(
        session: session,
        settings: settings,
        drafts: drafts,
        updates: updates,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.text('长按选择测试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byTooltip('编辑'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('即时渲染'), findsOneWidget, reason: '默认是即时渲染');

    await tester.longPress(find.byType(MarkdownView).last, warnIfMissed: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Markdown 原文'), findsOneWidget, reason: '长按后应切到原文模式');
    final bodyField = tester.widget<TextField>(find.byType(TextField).last);
    expect(bodyField.controller!.text, '第一段\n\n第二段');
    expect(bodyField.controller!.selection.baseOffset, 5, reason: '第二段起始偏移');
    expect(bodyField.controller!.selection.extentOffset, 8, reason: '第二段结束偏移');

    await tester.pump(const Duration(seconds: 3));
    entries.dispose();
    settings.dispose();
    updates.dispose();
  });

  testWidgets('日历概览可按分类筛选', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = _FakeRepository();
    final now = DateTime.now();
    repository.entries.addAll([
      Entry(
        id: 'e-study',
        title: '学习条目',
        body: '内容',
        category: '学习',
        tags: const [],
        linkedFileIds: const [],
        createdAt: now,
        updatedAt: now,
        history: const [],
      ),
      Entry(
        id: 'e-work',
        title: '工作条目',
        body: '内容',
        category: '工作',
        tags: const [],
        linkedFileIds: const [],
        createdAt: now,
        updatedAt: now,
        history: const [],
      ),
    ]);
    repository.categories.addAll(['学习', '工作']);
    final entries = EntriesController(repository);
    await entries.load();
    final preferences = await SharedPreferences.getInstance();
    final settings = SettingsController(preferences);
    final drafts = DraftStore(preferences);
    final session = SessionController.test(
      preferences: preferences,
      entries: entries,
      repository: repository,
    );
    final updates = UpdateController.forTest();

    await tester.pumpWidget(
      SlipBookApp(
        session: session,
        settings: settings,
        drafts: drafts,
        updates: updates,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byIcon(Icons.calendar_month_outlined));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.textContaining('本月 2 条'), findsOneWidget);
    expect(find.text('学习条目'), findsOneWidget);
    expect(find.text('工作条目'), findsOneWidget);

    await tester.tap(find.text('学习').first);
    await tester.pump();
    expect(find.textContaining('本月 1 条'), findsOneWidget);
    expect(find.text('学习条目'), findsOneWidget);
    expect(find.text('工作条目'), findsNothing);

    await tester.tap(find.text('全部'));
    await tester.pump();
    expect(find.textContaining('本月 2 条'), findsOneWidget);
    expect(find.text('工作条目'), findsOneWidget);

    entries.dispose();
    settings.dispose();
    updates.dispose();
  });

  testWidgets('我的页可以切换浅色与深色主题', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final repository = _FakeRepository();
    repository.entries.add(
      Entry(
        id: 'e1',
        title: '主题测试',
        body: '# 标题\n\n正文段落',
        category: '学习',
        tags: const [],
        linkedFileIds: const [],
        createdAt: DateTime(2026, 12, 20, 9),
        updatedAt: DateTime(2026, 12, 20, 9),
        history: const [],
      ),
    );
    final entries = EntriesController(repository);
    await entries.load();
    final preferences = await SharedPreferences.getInstance();
    final settings = SettingsController(preferences);
    final drafts = DraftStore(preferences);
    final session = SessionController.test(
      preferences: preferences,
      entries: entries,
      repository: repository,
    );
    final updates = UpdateController.forTest();

    await tester.pumpWidget(
      SlipBookApp(
        session: session,
        settings: settings,
        drafts: drafts,
        updates: updates,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(
      Theme.of(tester.element(find.byType(Scaffold).first)).brightness,
      Brightness.light,
    );

    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    expect(find.text('主题'), findsOneWidget);
    expect(find.text('跟随系统'), findsOneWidget);

    await tester.tap(find.text('主题'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('深色'));
    await tester.pumpAndSettle();

    expect(settings.themeMode, ThemeMode.dark);
    expect(AppColors.palette, AppPalette.dark);
    expect(
      Theme.of(tester.element(find.text('主题'))).brightness,
      Brightness.dark,
    );
    expect(find.text('深色'), findsOneWidget, reason: '主题行应显示当前模式');

    await tester.tap(find.byIcon(Icons.article_outlined).last);
    await tester.pumpAndSettle();
    expect(find.text('主题测试'), findsOneWidget);
    final card = tester.element(find.text('主题测试'));
    expect(Theme.of(card).scaffoldBackgroundColor, AppPalette.dark.paper);

    entries.dispose();
    settings.dispose();
    updates.dispose();
  });

  testWidgets('手机编辑页：标题信息默认收起可展开，输入时只保留工具栏并带撤销重做（B14/B16）', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    SharedPreferences.setMockInitialValues({});
    final repository = _FakeRepository();
    final now = DateTime(2026, 12, 28, 9);
    repository.entries.add(
      Entry(
        id: 'e-phone',
        title: '布局测试',
        body: '第一段\n\n第二段',
        category: '学习',
        tags: const [],
        linkedFileIds: const [],
        createdAt: now,
        updatedAt: now,
        history: const [],
      ),
    );
    final entries = EntriesController(repository);
    await entries.load();
    final preferences = await SharedPreferences.getInstance();
    final settings = SettingsController(preferences);
    final drafts = DraftStore(preferences);
    final session = SessionController.test(
      preferences: preferences,
      entries: entries,
      repository: repository,
    );
    final updates = UpdateController.forTest();

    await tester.pumpWidget(
      SlipBookApp(
        session: session,
        settings: settings,
        drafts: drafts,
        updates: updates,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('布局测试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byTooltip('编辑'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // B16：手机默认收起胶囊行，只显示标题 + 摘要；可展开回三枚胶囊。
    Finder inEditor(Finder finder) =>
        find.descendant(of: find.byType(EntryEditorPage), matching: finder);
    expect(inEditor(find.text('标签')), findsNothing);
    expect(inEditor(find.text('关联资料')), findsNothing);
    expect(inEditor(find.text('学习 · 标签 0 · 资料 0')), findsOneWidget);
    expect(inEditor(find.byTooltip('展开标题信息')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('header-toggle')));
    await tester.pump();
    expect(inEditor(find.text('学习')), findsOneWidget);
    expect(inEditor(find.text('标签')), findsOneWidget);
    expect(inEditor(find.text('关联资料')), findsOneWidget);

    // B14/#30：手机未输入时显示统计栏；点进正文块开始编辑后统计栏隐藏。
    // 底部工具栏常驻：左端保留「撤销」+「原文/渲染切换」，不再放「重做」。
    expect(find.text('即时渲染'), findsOneWidget);
    expect(find.byTooltip('撤销'), findsOneWidget);
    expect(find.byTooltip('切换到原文'), findsOneWidget);
    await tester.tap(find.byType(MarkdownView).first, warnIfMissed: false);
    await tester.pump();
    expect(find.text('即时渲染'), findsNothing);
    expect(find.byTooltip('撤销'), findsOneWidget);
    expect(find.byTooltip('重做'), findsNothing);
    expect(find.byTooltip('切换到原文'), findsOneWidget);
    expect(tester.takeException(), isNull);

    entries.dispose();
    settings.dispose();
    updates.dispose();
  });

  testWidgets('从预览滑到中间进入编辑，编辑页不再回到顶部（B13）', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    SharedPreferences.setMockInitialValues({});
    final repository = _FakeRepository();
    final now = DateTime(2026, 12, 28, 9);
    repository.entries.add(
      Entry(
        id: 'e-scroll',
        title: '滚动记忆测试',
        body: List.generate(60, (i) => '第 $i 段正文内容').join('\n\n'),
        category: '',
        tags: const [],
        linkedFileIds: const [],
        createdAt: now,
        updatedAt: now,
        history: const [],
      ),
    );
    final entries = EntriesController(repository);
    await entries.load();
    final preferences = await SharedPreferences.getInstance();
    final settings = SettingsController(preferences);
    final drafts = DraftStore(preferences);
    final session = SessionController.test(
      preferences: preferences,
      entries: entries,
      repository: repository,
    );
    final updates = UpdateController.forTest();

    await tester.pumpWidget(
      SlipBookApp(
        session: session,
        settings: settings,
        drafts: drafts,
        updates: updates,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('滚动记忆测试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.drag(find.byType(ListView).first, const Offset(0, -900));
    await tester.pumpAndSettle();
    final detailPosition = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    expect(detailPosition.pixels, greaterThan(0));

    await tester.tap(find.byTooltip('编辑'));
    await tester.pumpAndSettle();
    final editorScrollable = find.descendant(
      of: find.byType(LiveMarkdownEditor),
      matching: find.byType(Scrollable),
    );
    expect(editorScrollable, findsOneWidget);
    final editorPosition = tester
        .state<ScrollableState>(editorScrollable)
        .position;
    expect(
      editorPosition.pixels,
      greaterThan(0),
      reason: '编辑页应按预览正文的块锚点定位，而不是从顶部开始',
    );
    expect(
      editorPosition.pixels,
      lessThan(editorPosition.maxScrollExtent * 0.8),
      reason: '应按预览顶部块锚点落在正文中部，而不是被夹到底部',
    );
    expect(find.byType(LiveMarkdownEditor), findsOneWidget);
    expect(tester.takeException(), isNull);

    entries.dispose();
    settings.dispose();
    updates.dispose();
  });

  testWidgets('详情页可折叠目录：展开并点击跳转到对应标题（B17）', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final repository = _FakeRepository();
    final now = DateTime(2026, 12, 29, 9);
    final body = [
      '# 一级标题',
      for (var i = 0; i < 16; i++) '开头正文 $i',
      '## **二级** [链接](https://example.com)',
      for (var i = 0; i < 16; i++) '中间正文 $i',
      '### `代码` ~~删除~~',
      for (var i = 0; i < 16; i++) '结尾正文 $i',
    ].join('\n\n');
    repository.entries.add(
      Entry(
        id: 'e-toc',
        title: '目录测试',
        body: body,
        category: '',
        tags: const [],
        linkedFileIds: const [],
        createdAt: now,
        updatedAt: now,
        history: const [],
      ),
    );
    await _pumpSlipBookApp(tester, repository);
    await tester.tap(find.text('目录测试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('目录（3）'), findsNothing, reason: '目录不再放在正文顶部');
    expect(find.byKey(const ValueKey('toc-toggle')), findsNothing);
    expect(find.byKey(const ValueKey('detail-toc-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('toc-item:0')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('detail-toc-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('toc-drawer')), findsOneWidget);
    expect(find.byKey(const ValueKey('toc-item:0')), findsOneWidget);
    expect(find.byKey(const ValueKey('toc-item:1')), findsOneWidget);
    expect(find.byKey(const ValueKey('toc-item:2')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('toc-item:1')),
        matching: find.text('二级 链接'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('toc-item:2')),
        matching: find.text('代码 删除'),
      ),
      findsOneWidget,
    );

    final detailScrollable = find.byType(Scrollable).first;
    final before = tester
        .state<ScrollableState>(detailScrollable)
        .position
        .pixels;
    await tester.tap(find.byKey(const ValueKey('toc-item:2')));
    await tester.pumpAndSettle();
    final after = tester
        .state<ScrollableState>(detailScrollable)
        .position
        .pixels;
    expect(after, greaterThan(before + 100), reason: '点目录项应滚到对应标题位置');
    expect(
      find.byKey(const ValueKey('toc-item:0')),
      findsNothing,
      reason: '跳转后目录抽屉应关闭',
    );
    expect(
      find.byKey(const ValueKey('detail-toc-button')),
      findsOneWidget,
      reason: '滚到正文中段后仍可从顶栏再次打开目录',
    );
    await tester.tap(find.byKey(const ValueKey('detail-toc-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('toc-item:0')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('toc-close')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('详情页正文没有标题时不显示目录入口（B17）', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final repository = _FakeRepository();
    final now = DateTime(2026, 12, 29, 9);
    repository.entries.add(
      Entry(
        id: 'e-no-toc',
        title: '无标题目录测试',
        body: '第一段\n\n第二段\n\n> # 引用里的井号不算标题',
        category: '',
        tags: const [],
        linkedFileIds: const [],
        createdAt: now,
        updatedAt: now,
        history: const [],
      ),
    );
    await _pumpSlipBookApp(tester, repository);
    await tester.tap(find.text('无标题目录测试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('目录（'), findsNothing);
    expect(find.byKey(const ValueKey('detail-toc-button')), findsNothing);
    expect(find.byKey(const ValueKey('toc-rail')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('详情页更多菜单一键复制正文全文（B19）', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final repository = _FakeRepository();
    final now = DateTime(2026, 12, 29, 9);
    const body = '# 标题\n\n- 列表项\n  **加粗** 与 `代码`\n\n最后一行';
    repository.entries.add(
      Entry(
        id: 'e-copy-detail',
        title: '复制详情测试',
        body: body,
        category: '',
        tags: const [],
        linkedFileIds: const [],
        createdAt: now,
        updatedAt: now,
        history: const [],
      ),
    );
    await _pumpSlipBookApp(tester, repository);
    await tester.tap(find.text('复制详情测试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });

    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('复制全文'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(copied, body);
    expect(find.text('已复制全文'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('详情页空正文复制给出提示且不写剪贴板（B19）', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final repository = _FakeRepository();
    final now = DateTime(2026, 12, 29, 9);
    repository.entries.add(
      Entry(
        id: 'e-copy-empty',
        title: '空正文复制测试',
        body: '',
        category: '',
        tags: const [],
        linkedFileIds: const [],
        createdAt: now,
        updatedAt: now,
        history: const [],
      ),
    );
    await _pumpSlipBookApp(tester, repository);
    await tester.tap(find.text('空正文复制测试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    var clipboardCalls = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') clipboardCalls++;
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });

    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('复制全文'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(clipboardCalls, 0);
    expect(find.text('正文是空的，没有可复制的内容'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('编辑页更多菜单一键复制当前实时正文（B19）', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final repository = _FakeRepository();
    final now = DateTime(2026, 12, 29, 9);
    repository.entries.add(
      Entry(
        id: 'e-copy-editor',
        title: '复制编辑测试',
        body: '旧正文',
        category: '',
        tags: const [],
        linkedFileIds: const [],
        createdAt: now,
        updatedAt: now,
        history: const [],
      ),
    );
    await _pumpSlipBookApp(tester, repository);
    await tester.tap(find.text('复制编辑测试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byTooltip('编辑'));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(MarkdownView).first, warnIfMissed: false);
    await tester.pump();
    await tester.enterText(find.byType(TextField).last, '新正文 **加粗**\n\n第二段');
    await tester.pump();

    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });

    await tester.tap(find.byType(EntryMoreMenu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('复制全文'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(copied, '新正文 **加粗**\n\n第二段');
    expect(find.text('已复制全文'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('编辑页空正文复制给出提示且不写剪贴板（B19）', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final repository = _FakeRepository();
    await _pumpSlipBookApp(tester, repository);
    await tester.tap(find.byTooltip('新建条目'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    var clipboardCalls = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') clipboardCalls++;
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });

    await tester.tap(
      find.descendant(
        of: find.byType(EntryMoreMenu),
        matching: find.byTooltip('更多'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('复制全文'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(clipboardCalls, 0);
    expect(find.text('正文是空的，没有可复制的内容'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('详情页长目录可内部滚动，点重复标题跳到对应位置（B17）', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final repository = _FakeRepository();
    final now = DateTime(2026, 12, 29, 9);
    final parts = <String>[];
    for (var i = 0; i < 16; i++) {
      parts.add('## 章节 $i');
      parts.add('章节 $i 正文第一段');
      parts.add('章节 $i 正文第二段');
    }
    parts.add('## 重复标题');
    parts.add('重复正文 A');
    for (var i = 16; i < 28; i++) {
      parts.add('## 章节 $i');
      parts.add('章节 $i 正文第一段');
      parts.add('章节 $i 正文第二段');
    }
    parts.add('## 重复标题');
    parts.add('重复正文 B');
    repository.entries.add(
      Entry(
        id: 'e-toc-long',
        title: '长目录测试',
        body: parts.join('\n\n'),
        category: '',
        tags: const [],
        linkedFileIds: const [],
        createdAt: now,
        updatedAt: now,
        history: const [],
      ),
    );
    await _pumpSlipBookApp(tester, repository);
    await tester.tap(find.text('长目录测试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('detail-toc-button')), findsOneWidget);
    expect(find.byTooltip('渲染'), findsOneWidget);
    await tester.tap(find.byTooltip('渲染'));
    await tester.pump();
    expect(find.byKey(const ValueKey('detail-toc-button')), findsNothing);
    expect(find.byTooltip('原文'), findsOneWidget);
    await tester.tap(find.byTooltip('原文'));
    await tester.pump();
    expect(find.byKey(const ValueKey('detail-toc-button')), findsOneWidget);
    expect(find.byTooltip('渲染'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('detail-toc-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('toc-item:0')), findsOneWidget);

    await tester.drag(
      find.byKey(const ValueKey('toc-list-drawer')),
      const Offset(0, -1600),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('toc-item:29')),
      findsOneWidget,
      reason: '长目录在抽屉里独立滚动，能滚到最后一项',
    );
    final before = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .pixels;
    await tester.tap(find.byKey(const ValueKey('toc-item:29')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('toc-item:29')), findsNothing);
    final after = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .pixels;
    expect(after, greaterThan(before + 200));
    final targetParagraph = find.text('重复正文 B');
    expect(targetParagraph, findsOneWidget);
    final paragraphTop = tester.getTopLeft(targetParagraph).dy;
    expect(paragraphTop, greaterThan(0), reason: '应跳到第二个“重复标题”对应位置，而不是第一个同名标题');
    expect(paragraphTop, lessThan(500));
    expect(tester.takeException(), isNull);
  });

  testWidgets('宽屏详情页目录常驻右侧栏，滚动后仍可随时跳转（#24）', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    useViewport(tester, const Size(1200, 800));
    final repository = _FakeRepository();
    final now = DateTime(2026, 12, 29, 9);
    final body = [
      '# 一级标题',
      for (var i = 0; i < 12; i++) '开头正文 $i',
      '## 二级标题',
      for (var i = 0; i < 12; i++) '中间正文 $i',
      '### 三级标题',
      for (var i = 0; i < 12; i++) '结尾正文 $i',
    ].join('\n\n');
    repository.entries.add(
      Entry(
        id: 'e-toc-wide',
        title: '宽屏目录测试',
        body: body,
        category: '',
        tags: const [],
        linkedFileIds: const [],
        createdAt: now,
        updatedAt: now,
        history: const [],
      ),
    );
    await _pumpSlipBookApp(tester, repository);
    await tester.tap(find.text('宽屏目录测试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byKey(const ValueKey('toc-rail')), findsOneWidget);
    expect(find.byKey(const ValueKey('detail-toc-button')), findsNothing);
    final mainList = find.byType(ListView).first;
    await tester.drag(mainList, const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('toc-rail')),
      findsOneWidget,
      reason: '宽屏目录栏固定在右侧，不随正文滚走',
    );
    final scrollable = find.byType(Scrollable).first;
    final before = tester.state<ScrollableState>(scrollable).position.pixels;
    await tester.tap(find.byKey(const ValueKey('toc-item:2')));
    await tester.pumpAndSettle();
    final after = tester.state<ScrollableState>(scrollable).position.pixels;
    expect(after, greaterThan(before + 100));
    expect(find.byKey(const ValueKey('toc-item:2')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('原文预览进入编辑按比例兜底恢复滚动（B13）', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    SharedPreferences.setMockInitialValues({});
    final repository = _FakeRepository();
    final now = DateTime(2026, 12, 29, 9);
    repository.entries.add(
      Entry(
        id: 'e-raw-scroll',
        title: '原文滚动兜底测试',
        body: List.generate(70, (i) => '第 $i 段原文内容，用于制造足够长的原文滚动。').join('\n\n'),
        category: '',
        tags: const [],
        linkedFileIds: const [],
        createdAt: now,
        updatedAt: now,
        history: const [],
      ),
    );
    final entries = EntriesController(repository);
    await entries.load();
    final preferences = await SharedPreferences.getInstance();
    final settings = SettingsController(preferences);
    final drafts = DraftStore(preferences);
    final session = SessionController.test(
      preferences: preferences,
      entries: entries,
      repository: repository,
    );
    final updates = UpdateController.forTest();
    await tester.pumpWidget(
      SlipBookApp(
        session: session,
        settings: settings,
        drafts: drafts,
        updates: updates,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('原文滚动兜底测试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byTooltip('渲染'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -900));
    await tester.pumpAndSettle();
    final detailPosition = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    expect(detailPosition.pixels, greaterThan(0));

    await tester.tap(find.byTooltip('编辑'));
    await tester.pumpAndSettle();
    final editorScrollable = find.descendant(
      of: find.byType(LiveMarkdownEditor),
      matching: find.byType(Scrollable),
    );
    final editorPosition = tester
        .state<ScrollableState>(editorScrollable)
        .position;
    expect(editorPosition.pixels, greaterThan(0));
    expect(editorPosition.pixels, lessThan(editorPosition.maxScrollExtent));
    expect(tester.takeException(), isNull);
    entries.dispose();
    settings.dispose();
    updates.dispose();
  });

  testWidgets('复杂 Markdown 全文复制保留标记、表格、代码与换行（B19）', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final repository = _FakeRepository();
    final now = DateTime(2026, 12, 29, 9);
    const body =
        '# 标题 #\n\n'
        '- 列表项\n'
        '  **加粗** 与 `代码`\n\n'
        '```dart\nprint("hello");\n```\n\n'
        '| 名称 | 数量 |\n'
        '| --- | --- |\n'
        '| 苹果 | 3 |\n\n'
        '- [ ] 待办  \n\n'
        '最后一行\n';
    repository.entries.add(
      Entry(
        id: 'e-copy-complex',
        title: '复杂正文复制测试',
        body: body,
        category: '',
        tags: const [],
        linkedFileIds: const [],
        createdAt: now,
        updatedAt: now,
        history: const [],
      ),
    );
    await _pumpSlipBookApp(tester, repository);
    await tester.tap(find.text('复杂正文复制测试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('复制全文'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(copied, body);
    expect(find.text('已复制全文'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('详情页纯空白正文复制不写剪贴板（B19）', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final repository = _FakeRepository();
    final now = DateTime(2026, 12, 29, 9);
    repository.entries.add(
      Entry(
        id: 'e-copy-blank',
        title: '空白正文复制测试',
        body: '  \n\t  \n',
        category: '',
        tags: const [],
        linkedFileIds: const [],
        createdAt: now,
        updatedAt: now,
        history: const [],
      ),
    );
    await _pumpSlipBookApp(tester, repository);
    await tester.tap(find.text('空白正文复制测试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    var clipboardCalls = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') clipboardCalls++;
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('复制全文'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(clipboardCalls, 0);
    expect(find.text('正文是空的，没有可复制的内容'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('详情页多个分离任务块勾选后可以取消，不会误改其他任务项', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final repository = _FakeRepository();
    final now = DateTime(2026, 12, 29, 9);
    const body = '- [ ] 第一块\n\n中间说明\n\n- [ ] 第二块';
    repository.entries.add(
      Entry(
        id: 'e-task-blocks',
        title: '分离任务块测试',
        body: body,
        category: '',
        tags: const [],
        linkedFileIds: const [],
        createdAt: now,
        updatedAt: now,
        history: const [],
      ),
    );
    await _pumpSlipBookApp(tester, repository);
    await tester.tap(find.text('分离任务块测试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(Checkbox), findsNWidgets(2));

    await tester.tap(find.byType(Checkbox).at(1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(repository.entries.single.body, '- [ ] 第一块\n\n中间说明\n\n- [x] 第二块');
    expect(tester.widget<Checkbox>(find.byType(Checkbox).at(1)).value, isTrue);

    await tester.tap(find.byType(Checkbox).at(1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(repository.entries.single.body, '- [ ] 第一块\n\n中间说明\n\n- [ ] 第二块');
    expect(tester.widget<Checkbox>(find.byType(Checkbox).at(1)).value, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('详情页快速连续勾选多个任务不会丢掉前一次勾选', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final repository = _SlowRepository();
    final old = DateTime(2026, 12, 30, 9);
    repository.entries.add(
      Entry(
        id: 'e-task-rapid',
        title: '快速勾选测试',
        body: '- [ ] 第一项\n- [ ] 第二项\n- [ ] 第三项',
        category: '',
        tags: const [],
        linkedFileIds: const [],
        createdAt: old,
        updatedAt: old,
        history: const [],
      ),
    );
    await _pumpSlipBookApp(tester, repository);
    await tester.tap(find.text('快速勾选测试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(Checkbox), findsNWidgets(3));

    // 模拟用户手快：前一次保存还没落盘就接着点第二个、第三个任务。
    await tester.tap(find.byType(Checkbox).at(0));
    await tester.pump();
    await tester.tap(find.byType(Checkbox).at(1));
    await tester.pump();
    await tester.tap(find.byType(Checkbox).at(2));
    await tester.pump();
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }

    expect(repository.entries.single.body, '- [x] 第一项\n- [x] 第二项\n- [x] 第三项');
    expect(tester.widget<Checkbox>(find.byType(Checkbox).at(0)).value, isTrue);
    expect(tester.widget<Checkbox>(find.byType(Checkbox).at(1)).value, isTrue);
    expect(tester.widget<Checkbox>(find.byType(Checkbox).at(2)).value, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('详情页连续快速点同一任务可以取消勾选', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final repository = _SlowRepository();
    final old = DateTime(2026, 12, 30, 9);
    repository.entries.add(
      Entry(
        id: 'e-task-cancel',
        title: '快速取消测试',
        body: '- [ ] 第一项\n- [ ] 第二项',
        category: '',
        tags: const [],
        linkedFileIds: const [],
        createdAt: old,
        updatedAt: old,
        history: const [],
      ),
    );
    await _pumpSlipBookApp(tester, repository);
    await tester.tap(find.text('快速取消测试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(Checkbox), findsNWidgets(2));

    // 点一下勾上，保存还没完成时再点一下取消。
    await tester.tap(find.byType(Checkbox).first);
    await tester.pump();
    expect(tester.widget<Checkbox>(find.byType(Checkbox).first).value, isTrue);
    await tester.tap(find.byType(Checkbox).first);
    await tester.pump();
    expect(tester.widget<Checkbox>(find.byType(Checkbox).first).value, isFalse);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }

    expect(repository.entries.single.body, '- [ ] 第一项\n- [ ] 第二项');
    expect(tester.takeException(), isNull);
  });

  testWidgets('顶部原文/渲染切换按钮显示当前状态，而不是下一步动作', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final repository = _FakeRepository();
    final now = DateTime(2026, 12, 29, 9);
    repository.entries.add(
      Entry(
        id: 'e-mode-state',
        title: '模式状态测试',
        body: '# 标题\n\n正文',
        category: '',
        tags: const [],
        linkedFileIds: const [],
        createdAt: now,
        updatedAt: now,
        history: const [],
      ),
    );
    await _pumpSlipBookApp(tester, repository);
    await tester.tap(find.text('模式状态测试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byTooltip('渲染'), findsOneWidget);
    await tester.tap(find.byTooltip('渲染'));
    await tester.pump();
    expect(find.byTooltip('原文'), findsOneWidget);
    await tester.tap(find.byTooltip('原文'));
    await tester.pump();
    expect(find.byTooltip('渲染'), findsOneWidget);

    await tester.tap(find.byTooltip('编辑'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('editor-mode-toggle')), findsOneWidget);
    expect(find.byTooltip('切换到原文'), findsOneWidget);
    expect(find.byTooltip('保存'), findsOneWidget);
    expect(find.text('渲染'), findsNothing, reason: '模式切换只显示图标，不再显示文字');
    expect(find.text('保存'), findsNothing);
    await tester.tap(find.byTooltip('切换到原文'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('切回渲染'), findsOneWidget);
    expect(find.byIcon(Icons.code), findsWidgets);
    await tester.tap(find.byTooltip('切回渲染'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('切换到原文'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('B21 手机详情页标题与分类标签在头部，减少上方空白', (tester) async {
    final repository = _FakeRepository();
    final now = DateTime(2026, 12, 29, 9);
    repository.entries.add(
      Entry(
        id: 'e-b21',
        title: 'AAA',
        body: '# 小标题\n\n正文内容',
        category: '数学',
        tags: const ['重点', '易错'],
        linkedFileIds: const [],
        createdAt: now,
        updatedAt: now,
        history: const [],
      ),
    );
    await _pumpSlipBookApp(tester, repository);
    await tester.tap(find.text('AAA'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byKey(const ValueKey('detail-title')), findsOneWidget);
    expect(find.byKey(const ValueKey('detail-tag-重点')), findsOneWidget);
    expect(find.byKey(const ValueKey('detail-tag-易错')), findsOneWidget);
    expect(find.text('数学'), findsWidgets);
    // 标题应在标签上方，且标签靠近页面顶部（第一屏内）。
    final titleY = tester
        .getTopLeft(find.byKey(const ValueKey('detail-title')))
        .dy;
    final tagY = tester
        .getTopLeft(find.byKey(const ValueKey('detail-tag-重点')))
        .dy;
    expect(tagY, greaterThan(titleY));
    expect(tagY, lessThan(320));
    expect(tester.takeException(), isNull);
  });

  testWidgets('B22 桌面宽屏显示左侧导航栏和顶部菜单栏，手机窄屏保持底部导航', (tester) async {
    useViewport(tester, const Size(1280, 800));
    final repository = _FakeRepository();
    await _pumpSlipBookApp(tester, repository);
    expect(find.byKey(const ValueKey('desktop-menu-bar')), findsOneWidget);
    expect(find.byKey(const ValueKey('desktop-menu-file')), findsOneWidget);
    expect(find.byKey(const ValueKey('desktop-menu-edit')), findsOneWidget);
    expect(find.byKey(const ValueKey('desktop-menu-view')), findsOneWidget);
    expect(find.byKey(const ValueKey('desktop-menu-help')), findsOneWidget);
    expect(find.byKey(const ValueKey('shell-nav-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('shell-nav-1')), findsOneWidget);
    expect(find.text('Ctrl+N 新建'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 切到日历与我的页也能通过左侧导航正常工作。
    await tester.tap(find.byKey(const ValueKey('shell-nav-1')));
    await tester.pumpAndSettle();
    expect(find.text('日历'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('shell-nav-2')));
    await tester.pumpAndSettle();
    expect(find.text('我的'), findsWidgets);
  });

  testWidgets('B22 桌面顶部菜单栏：新建、搜索、切页、字号与帮助页可用', (tester) async {
    useViewport(tester, const Size(1280, 800));
    final repository = _FakeRepository();
    await _pumpSlipBookApp(tester, repository);

    // 文件 → 新建条目
    await tester.tap(find.byKey(const ValueKey('desktop-menu-file')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('desktop-menu-import')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('desktop-menu-new')));
    await tester.pumpAndSettle();
    expect(find.text('新建条目'), findsWidgets);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();

    // 视图 → 日历
    await tester.tap(find.byKey(const ValueKey('desktop-menu-view')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('desktop-menu-tab-1')));
    await tester.pumpAndSettle();
    expect(find.text('日历'), findsWidgets);

    // 编辑 → 查找（自动回到条目页并打开搜索框）
    await tester.tap(find.byKey(const ValueKey('desktop-menu-edit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('desktop-menu-find')));
    await tester.pumpAndSettle();
    expect(find.text('搜索标题、正文、分类或标签'), findsOneWidget);

    // 视图 → 阅读字号 → 大号，并检查勾选状态
    await tester.tap(find.byKey(const ValueKey('desktop-menu-view')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('desktop-menu-font-scale')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('desktop-menu-font-1.15')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('desktop-menu-view')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('desktop-menu-font-scale')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('desktop-menu-font-1.15')),
        matching: find.byIcon(Icons.check),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('desktop-menu-font-1.00')),
        matching: find.byIcon(Icons.check),
      ),
      findsNothing,
    );
    await tester.tapAt(const Offset(600, 500));
    await tester.pumpAndSettle();

    // 帮助 → 检查更新
    await tester.tap(find.byKey(const ValueKey('desktop-menu-help')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('desktop-menu-update')));
    await tester.pumpAndSettle();
    expect(find.text('检查更新'), findsOneWidget);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();

    // 帮助 → 运行日志
    await tester.tap(find.byKey(const ValueKey('desktop-menu-help')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('desktop-menu-logs')));
    await tester.pumpAndSettle();
    expect(find.text('运行日志'), findsOneWidget);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();

    // 帮助 → 关于SlipBook（切到我的页）
    await tester.tap(find.byKey(const ValueKey('desktop-menu-help')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('desktop-menu-about')));
    await tester.pumpAndSettle();
    expect(find.text('外观'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('B22 手机窄屏不出现桌面侧栏和顶部菜单栏', (tester) async {
    useViewport(tester, const Size(390, 844));
    final repository = _FakeRepository();
    await _pumpSlipBookApp(tester, repository);
    expect(find.byKey(const ValueKey('desktop-menu-bar')), findsNothing);
    expect(find.byKey(const ValueKey('shell-nav-0')), findsNothing);
    expect(find.text('Ctrl+N 新建'), findsNothing);
    expect(find.bySemanticsLabel('条目'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('B23 导入文档：Markdown 生成条目保留正文与历史时间，异常文件计入失败', (tester) async {
    final temp = await tester.runAsync(
      () => Directory.systemTemp.createTemp('slipbook-doc-import-'),
    );
    addTearDown(() async {
      if (temp != null && await temp.exists()) {
        await temp.delete(recursive: true);
      }
    });
    final dir = temp!;
    final md = File('${dir.path}/笔记.md');
    await tester.runAsync(
      () => md.writeAsString(
        '\uFEFF# 第一行\n\n| 列 | 值 |\n| --- | --- |\n| A | 1 |',
      ),
    );
    final markdown = File('${dir.path}/第二篇.markdown');
    await tester.runAsync(() => markdown.writeAsString('普通正文'));
    final empty = File('${dir.path}/空白.md');
    await tester.runAsync(() => empty.writeAsString(''));
    final missing = '${dir.path}/不存在.md';

    SharedPreferences.setMockInitialValues({});
    final repository = _FakeRepository();
    final entries = EntriesController(repository);
    await entries.load();
    final preferences = await SharedPreferences.getInstance();
    final session = SessionController.test(
      preferences: preferences,
      entries: entries,
      repository: repository,
    );
    addTearDown(() {
      entries.dispose();
    });

    final result = await tester.runAsync(
      () => session.importDocumentsDetailed([
        md.path,
        markdown.path,
        empty.path,
        missing,
      ]),
    );
    expect(result!.documents, 3);
    expect(result.failed, 1);
    expect(result.errors.single, contains('不存在.md'));
    expect(result.label, contains('已导入 3 篇文档'));
    expect(repository.entries.length, 3);
    final first = repository.entries.firstWhere((e) => e.title == '笔记');
    expect(first.body.startsWith('# 第一行'), isTrue);
    expect(first.body, contains('| A | 1 |'));
    expect(first.history, hasLength(1));
    expect(repository.entries.any((e) => e.title == '空白'), isTrue);
    expect(repository.entries.any((e) => e.title == '第二篇'), isTrue);
  });

  testWidgets('B23 桌面拖入 Markdown：接收拖放事件后生成普通条目并提示', (tester) async {
    final temp = await tester.runAsync(
      () => Directory.systemTemp.createTemp('slipbook-doc-drop-'),
    );
    final dir = temp!;
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final md = File('${dir.path}/拖入的笔记.md');
    await tester.runAsync(() => md.writeAsString('# 拖入内容\n\n- 第一项\n- 第二项'));

    final repository = _FakeRepository();
    await _pumpSlipBookApp(tester, repository);
    expect(find.byType(EntriesPage), findsOneWidget);

    const codec = StandardMethodCodec();
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'desktop_drop',
      codec.encodeMethodCall(const MethodCall('entered', [400.0, 300.0])),
      (_) {},
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('entries-drop-overlay')), findsOneWidget);

    final message = codec.encodeMethodCall(
      MethodCall('performOperation', [md.path]),
    );
    await tester.runAsync(() async {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'desktop_drop',
        message,
        (_) {},
      );
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(repository.entries.any((e) => e.title == '拖入的笔记'), isTrue);
    expect(find.textContaining('已导入 1 篇文档'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('#25 详情页内部文档链接可跳转并返回，失效链接给出提示', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final repository = _FakeRepository();
    final now = DateTime(2026, 12, 29, 9);
    Entry make(String id, String title, String body) => Entry(
      id: id,
      title: title,
      body: body,
      category: '',
      tags: const [],
      linkedFileIds: const [],
      createdAt: now,
      updatedAt: now,
      history: const [],
    );
    repository.entries.addAll([
      make('e-link-target', '目标文档', '目标正文内容'),
      make(
        'e-link-source',
        '源文档',
        '前文\n\n[目标链接](slipbook-entry://e-link-target)\n\n'
            '[坏链接](slipbook-entry://missing)',
      ),
    ]);
    await _pumpSlipBookApp(tester, repository);
    await tester.tap(find.text('源文档'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.text('目标链接', findRichText: true));
    await tester.pumpAndSettle();
    expect(find.text('目标文档'), findsOneWidget);
    expect(find.text('目标正文内容', findRichText: true), findsOneWidget);

    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.text('源文档'), findsOneWidget);

    await tester.tap(find.text('坏链接', findRichText: true));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('链接指向的文档不在本机或已删除'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('#25 编辑页工具栏可筛选并插入本设备文档链接', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final repository = _FakeRepository();
    final now = DateTime(2026, 12, 29, 9);
    Entry make(String id, String title, String body, {String category = ''}) =>
        Entry(
          id: id,
          title: title,
          body: body,
          category: category,
          tags: const [],
          linkedFileIds: const [],
          createdAt: now,
          updatedAt: now,
          history: const [],
        );
    repository.entries.addAll([
      make('e-pick-source', '插入源文档', '原正文'),
      make('e-pick-target', '目标资料', '资料正文', category: '学习'),
      make('e-pick-other', '生活记录', '其他正文', category: '生活'),
    ]);
    repository.categories.addAll(['学习', '生活']);
    await _pumpSlipBookApp(tester, repository);
    await tester.tap(find.text('插入源文档'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byTooltip('编辑'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.visibility_outlined));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(MarkdownToolbar),
        matching: find.byTooltip('更多'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('插入文档'));
    await tester.pumpAndSettle();

    expect(find.text('插入文档'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('doc-link-entry:e-pick-source')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('doc-link-entry:e-pick-target')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('doc-link-entry:e-pick-other')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('doc-link-category:学习')));
    await tester.pump();
    expect(
      find.byKey(const ValueKey('doc-link-entry:e-pick-target')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('doc-link-entry:e-pick-other')),
      findsNothing,
    );

    await tester.enterText(find.byKey(const ValueKey('doc-link-search')), '目标');
    await tester.pump();
    expect(
      find.byKey(const ValueKey('doc-link-entry:e-pick-target')),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey('doc-link-entry:e-pick-target')),
    );
    await tester.pumpAndSettle();

    final body = tester
        .widget<EditableText>(find.byType(EditableText).last)
        .controller
        .text;
    expect(body, contains('[目标资料](slipbook-entry://e-pick-target)'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('#25 编辑页渲染态点击内部文档链接可跳转', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final repository = _FakeRepository();
    final now = DateTime(2026, 12, 29, 9);
    repository.entries.addAll([
      Entry(
        id: 'e-edit-link-target',
        title: '编辑链接目标',
        body: '编辑跳转后的正文',
        category: '',
        tags: const [],
        linkedFileIds: const [],
        createdAt: now,
        updatedAt: now,
        history: const [],
      ),
      Entry(
        id: 'e-edit-link-source',
        title: '编辑链接来源',
        body: '[编辑器内链接](slipbook-entry://e-edit-link-target)',
        category: '',
        tags: const [],
        linkedFileIds: const [],
        createdAt: now,
        updatedAt: now,
        history: const [],
      ),
    ]);
    await _pumpSlipBookApp(tester, repository);
    await tester.tap(find.text('编辑链接来源'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byTooltip('编辑'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('编辑器内链接', findRichText: true));
    await tester.pumpAndSettle();
    expect(find.text('编辑链接目标'), findsOneWidget);
    expect(find.text('编辑跳转后的正文', findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('B10 阅读字号默认标准，可切换并持久化', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final settings = SettingsController(preferences);
    addTearDown(settings.dispose);
    expect(settings.bodyFontScale, 1.0);
    await settings.setBodyFontScale(1.3);
    expect(settings.bodyFontScale, 1.3);
    final restored = SettingsController(preferences);
    addTearDown(restored.dispose);
    expect(restored.bodyFontScale, 1.3);
    expect(SettingsController.bodyFontScaleLabel(1.3), '特大');
  });

  testWidgets('B10 阅读字号只作用于正文文字，不放大顶栏和页面控件', (tester) async {
    useViewport(tester, const Size(390, 844));
    final repository = _FakeRepository();
    final now = DateTime(2026, 12, 31, 10);
    repository.entries.add(
      Entry(
        id: 'font-body-only',
        title: '字号测试',
        body: '# 标题\n\n这是正文字号测试。',
        category: '',
        tags: const [],
        linkedFileIds: const [],
        createdAt: now,
        updatedAt: now,
        history: const [],
      ),
    );
    await _pumpSlipBookApp(
      tester,
      repository,
      initialPrefs: const {'body_font_scale.v1': 1.3},
    );
    await tester.tap(find.text('字号测试').first);
    await tester.pumpAndSettle();
    final markdown = find.byType(MarkdownView);
    expect(markdown, findsOneWidget);
    expect(
      MediaQuery.textScalerOf(tester.element(markdown)).scale(16),
      closeTo(16 * 1.3, 0.001),
    );
    final detailTitle = find.descendant(
      of: find.byType(AppBar),
      matching: find.text('条目'),
    );
    expect(
      MediaQuery.textScalerOf(tester.element(detailTitle)).scale(16),
      closeTo(16, 0.001),
    );
    await tester.tap(find.byTooltip('编辑'));
    await tester.pumpAndSettle();
    final live = find.byType(LiveMarkdownEditor);
    expect(live, findsOneWidget);
    expect(
      MediaQuery.textScalerOf(tester.element(live)).scale(16),
      closeTo(16 * 1.3, 0.001),
    );
    final editorTitle = find.descendant(
      of: find.byType(AppBar),
      matching: find.text('编辑条目'),
    );
    expect(
      MediaQuery.textScalerOf(tester.element(editorTitle)).scale(16),
      closeTo(16, 0.001),
    );
  });

  testWidgets('#28 编辑页原文/渲染切换保留滚动位置（双向）', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    useViewport(tester, const Size(800, 700));
    final repository = _FakeRepository();
    final now = DateTime(2026, 12, 31, 10);
    final parts = <String>[];
    for (var i = 0; i < 60; i++) {
      parts.add(
        i % 10 == 0
            ? '## 第 $i 节\n\n这是第 $i 段较长的正文，用来把页面撑高以便检查滚动位置。'
            : '这是第 $i 段较长的正文，用来把页面撑高以便检查滚动位置。',
      );
    }
    repository.entries.add(
      Entry(
        id: 'e-scroll-keep',
        title: '长文滚动测试',
        body: parts.join('\n\n'),
        category: '',
        tags: const [],
        linkedFileIds: const [],
        createdAt: now,
        updatedAt: now,
        history: const [],
      ),
    );
    await _pumpSlipBookApp(tester, repository);
    await tester.tap(find.text('长文滚动测试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byTooltip('编辑'));
    await tester.pumpAndSettle();
    expect(find.byType(LiveMarkdownEditor), findsOneWidget);

    await tester.drag(find.byType(LiveMarkdownEditor), const Offset(0, -1400));
    await tester.pumpAndSettle();
    final liveState = tester.state<LiveMarkdownEditorState>(
      find.byType(LiveMarkdownEditor),
    );
    final before = liveState.currentScrollAnchor();
    expect(before, isNotNull);
    expect(before!.blockIndex, greaterThan(4));
    expect(liveState.currentScrollFraction(), greaterThan(0.05));

    await tester.tap(find.byKey(const ValueKey('editor-mode-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('Markdown 原文'), findsOneWidget);
    final sourceField = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.expands == true,
    );
    expect(sourceField, findsOneWidget);
    final sourceScroll = tester
        .widget<TextField>(sourceField)
        .scrollController!;
    expect(sourceScroll.offset, greaterThan(40));

    final further = (sourceScroll.offset + 900)
        .clamp(0.0, sourceScroll.position.maxScrollExtent)
        .toDouble();
    sourceScroll.jumpTo(further);
    await tester.pumpAndSettle();
    expect(sourceScroll.offset, greaterThan(40));

    await tester.tap(find.byKey(const ValueKey('editor-mode-toggle')));
    await tester.pumpAndSettle();
    expect(find.byType(LiveMarkdownEditor), findsOneWidget);
    final after = tester
        .state<LiveMarkdownEditorState>(find.byType(LiveMarkdownEditor))
        .currentScrollAnchor();
    expect(after, isNotNull);
    expect(
      after!.blockIndex,
      greaterThan(before.blockIndex),
      reason: '原文继续下滚后切回渲染应停在更后面的块，不能跳回页首',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('#29/#30 手机编辑页：目录抽屉跳转、模式切换在底栏且无重做', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    useViewport(tester, const Size(390, 844));
    final repository = _FakeRepository();
    final now = DateTime(2026, 12, 31, 10);
    final parts = <String>['# 开头章节', '开头正文'];
    for (var i = 0; i < 28; i++) {
      parts.add('中间段落 $i：用于把目录目标推远，验证目录跳转与滚动保留。');
    }
    parts.addAll(['## 目标章节', '目标正文']);
    for (var i = 0; i < 24; i++) {
      parts.add('结尾段落 $i：继续撑高正文。');
    }
    repository.entries.add(
      Entry(
        id: 'e-toc-phone',
        title: '目录与底栏测试',
        body: parts.join('\n\n'),
        category: '',
        tags: const [],
        linkedFileIds: const [],
        createdAt: now,
        updatedAt: now,
        history: const [],
      ),
    );
    await _pumpSlipBookApp(tester, repository);
    await tester.tap(find.text('目录与底栏测试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byTooltip('编辑'));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(MarkdownToolbar),
        matching: find.byKey(const ValueKey('editor-mode-toggle')),
      ),
      findsOneWidget,
      reason: '模式切换按钮应位于底部工具栏',
    );
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byKey(const ValueKey('editor-mode-toggle')),
      ),
      findsNothing,
    );
    expect(find.byTooltip('重做'), findsNothing);
    expect(find.byKey(const ValueKey('editor-toc-button')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('editor-toc-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('editor-toc-drawer')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('editor-toc-list-drawer')),
      findsOneWidget,
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('editor-toc-item:0'))).height,
      greaterThanOrEqualTo(44),
    );
    await tester.tap(find.byKey(const ValueKey('editor-toc-item:1')));
    await tester.pumpAndSettle();
    final targetView = find.byWidgetPredicate(
      (widget) => widget is MarkdownView && widget.data == '## 目标章节',
    );
    expect(targetView, findsOneWidget);
    final viewTop = tester.getTopLeft(find.byType(LiveMarkdownEditor)).dy;
    expect(tester.getTopLeft(targetView).dy, closeTo(viewTop, 3));

    await tester.tap(find.byKey(const ValueKey('editor-mode-toggle')));
    await tester.pumpAndSettle();
    final sourceField = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.expands == true,
    );
    expect(sourceField, findsOneWidget);
    final sourceScroll = tester
        .widget<TextField>(sourceField)
        .scrollController!;
    expect(sourceScroll.offset, greaterThan(50), reason: '切到原文应保留当前章节位置');

    await tester.tap(find.byKey(const ValueKey('editor-toc-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('editor-toc-item:0')));
    await tester.pumpAndSettle();
    expect(sourceScroll.offset, lessThan(2), reason: '原文模式目录可跳到标题 0');

    await tester.tap(find.byKey(const ValueKey('editor-toc-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('editor-toc-item:1')));
    await tester.pumpAndSettle();
    expect(sourceScroll.offset, greaterThan(50));
    expect(tester.takeException(), isNull);
  });

  testWidgets('#29 宽屏编辑页右侧目录常驻并可收起展开', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    useViewport(tester, const Size(1200, 800));
    final repository = _FakeRepository();
    final now = DateTime(2026, 12, 31, 10);
    repository.entries.add(
      Entry(
        id: 'e-toc-wide',
        title: '宽屏目录测试',
        body: '# 目录一\n\n正文一\n\n## 目录二\n\n正文二',
        category: '',
        tags: const [],
        linkedFileIds: const [],
        createdAt: now,
        updatedAt: now,
        history: const [],
      ),
    );
    await _pumpSlipBookApp(tester, repository);
    await tester.tap(find.text('宽屏目录测试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byTooltip('编辑'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('editor-toc-rail')), findsOneWidget);
    expect(find.byKey(const ValueKey('editor-toc-list-rail')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('editor-toc-collapse')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('editor-toc-collapsed')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('editor-toc-expand')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('editor-toc-rail')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('#21 详情页/编辑页有添加资料入口，空正文资料条目提示原件已保存', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    useViewport(tester, const Size(390, 844));
    final repository = _FakeRepository();
    final now = DateTime(2026, 12, 31, 10);
    repository.entries.add(
      Entry(
        id: 'e-material',
        title: '导入的 PDF 资料',
        body: '',
        category: '',
        tags: const [],
        linkedFileIds: const ['f-material'],
        createdAt: now,
        updatedAt: now,
        history: const [],
      ),
    );
    await _pumpSlipBookApp(tester, repository);
    await tester.tap(find.text('导入的 PDF 资料'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.byKey(const ValueKey('detail-add-material')),
      findsOneWidget,
      reason: '详情页即使没有资料也要有显眼的添加入口',
    );
    expect(
      find.textContaining('原件已作为资料保存'),
      findsOneWidget,
      reason: '空正文资料条目应说明原件已保存，而不是像空白笔记',
    );
    await tester.tap(find.byTooltip('编辑'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('editor-add-material')),
      findsOneWidget,
      reason: '手机编辑页标题信息默认收起时也要能直接看到添加资料按钮',
    );
    expect(find.byTooltip('添加资料'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('#21 详情页添加资料会把选中的非 Markdown 文件挂到当前条目', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    useViewport(tester, const Size(390, 844));
    final repository = _FakeRepository();
    final now = DateTime(2026, 12, 31, 10);
    repository.entries.add(
      Entry(
        id: 'e-add-material',
        title: '待补资料条目',
        body: '已有正文',
        category: '',
        tags: const [],
        linkedFileIds: const [],
        createdAt: now,
        updatedAt: now,
        history: const [],
      ),
    );
    final tempRoot = Directory.systemTemp.createTempSync('slipbook-p1-files-');
    addTearDown(() => tempRoot.deleteSync(recursive: true));
    final sourceDir = Directory.systemTemp.createTempSync('slipbook-p1-pick-');
    addTearDown(() => sourceDir.deleteSync(recursive: true));
    final sourcePdf = File(p.join(sourceDir.path, '讲义.pdf'))
      ..writeAsBytesSync(const [37, 80, 68, 70]);
    final fileRepository = _FakeFileRepository();
    final files = FilesController(
      fileRepository,
      store: FileStore(root: tempRoot),
    );
    await files.load();
    addTearDown(files.dispose);
    final originalPicker = FilePickerPlatform.instance;
    FilePickerPlatform.instance = _FakeFilePickerPlatform([
      _FakePlatformFile(sourcePdf),
    ]);
    addTearDown(() => FilePickerPlatform.instance = originalPicker);

    await _pumpSlipBookApp(tester, repository, files: files);
    await tester.tap(find.text('待补资料条目'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const ValueKey('detail-add-material')));
    await tester.pump();
    for (var i = 0; i < 40; i++) {
      final done = repository.entries.any(
        (item) => item.id == 'e-add-material' && item.linkedFileIds.isNotEmpty,
      );
      if (done) break;
      // 先交给真实事件循环完成文件 I/O，再 pump 让 fake async 的后续回调继续。
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 400));

    final updated = repository.entries.firstWhere(
      (item) => item.id == 'e-add-material',
    );
    expect(updated.linkedFileIds, hasLength(1));
    expect(files.files.single.id, updated.linkedFileIds.single);
    expect(files.files.single.name, '讲义');
    expect(find.textContaining('已添加 1 份资料'), findsOneWidget);
    expect(
      repository.entries.where((item) => item.id == 'e-add-material'),
      hasLength(1),
      reason: '给已有条目添加资料不应替换掉原条目',
    );
    expect(
      repository.entries.where((item) => item.title == '讲义').length,
      1,
      reason: '资料导入流程仍会生成资料条目',
    );
    expect(tester.takeException(), isNull);
  });
}
