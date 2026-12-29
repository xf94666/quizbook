import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shijian/core/theme/app_theme.dart';
import 'package:shijian/data/models/entry.dart';
import 'package:shijian/data/repositories/entry_repository.dart';
import 'package:shijian/features/editor/entry_editor_page.dart';
import 'package:shijian/features/editor/live_markdown_editor.dart';
import 'package:shijian/main.dart';
import 'package:shijian/state/draft_store.dart';
import 'package:shijian/state/entries_controller.dart';
import 'package:shijian/state/session_controller.dart';
import 'package:shijian/state/settings_controller.dart';
import 'package:shijian/state/update_controller.dart';
import 'package:shijian/widgets/markdown_view.dart';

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
      ShijianApp(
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
    await tester.tap(find.text('保存'));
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
      ShijianApp(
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
      ShijianApp(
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
    await tester.tap(find.byKey(const ValueKey('row-select:0')));
    await tester.pump();
    await tester.tap(find.text('删除行'));
    await tester.pumpAndSettle();
    final editor = tester.widget<LiveMarkdownEditor>(
      find.byType(LiveMarkdownEditor),
    );
    expect(editor.controller.text, isNot(contains('| 1 | 2 |')));

    await tester.tap(find.byTooltip('撤销'));
    await tester.pumpAndSettle();
    expect(editor.controller.text, contains('| 1 | 2 |'));
    expect(find.byType(Table), findsOneWidget);

    await tester.tap(find.byTooltip('重做'));
    await tester.pumpAndSettle();
    expect(editor.controller.text, isNot(contains('| 1 | 2 |')));

    await tester.tap(find.byType(MarkdownView).first, warnIfMissed: false);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('col-select:0')));
    await tester.pump();
    await tester.tap(find.text('删除列'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('col-select:0')));
    await tester.pump();
    await tester.tap(find.text('删除列'));
    await tester.pumpAndSettle();
    expect(editor.controller.text, isEmpty);
    expect(find.byType(Table), findsNothing);

    await tester.tap(find.byTooltip('撤销'));
    await tester.pumpAndSettle();
    expect(editor.controller.text, contains('| B |'));
    expect(find.byType(Table), findsOneWidget);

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
      ShijianApp(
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
    await tester.tap(find.text('保存'));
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
    await tester.tap(find.text('保存'));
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
      ShijianApp(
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
      ShijianApp(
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
      ShijianApp(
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

    await tester.longPress(
      find.byType(MarkdownView).last,
      warnIfMissed: false,
    );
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
      ShijianApp(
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
      ShijianApp(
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

  testWidgets('手机编辑页：标题信息默认收起可展开，输入时只保留工具栏并带撤销重做（B14/B16）', (
    tester,
  ) async {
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
      ShijianApp(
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
    Finder inEditor(Finder finder) => find.descendant(
      of: find.byType(EntryEditorPage),
      matching: finder,
    );
    expect(inEditor(find.text('标签')), findsNothing);
    expect(inEditor(find.text('关联资料')), findsNothing);
    expect(inEditor(find.text('学习 · 标签 0 · 资料 0')), findsOneWidget);
    expect(inEditor(find.byTooltip('展开标题信息')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('header-toggle')));
    await tester.pump();
    expect(inEditor(find.text('学习')), findsOneWidget);
    expect(inEditor(find.text('标签')), findsOneWidget);
    expect(inEditor(find.text('关联资料')), findsOneWidget);

    // B14：未输入时显示统计栏；点进正文块开始编辑后统计栏隐藏，只剩工具栏，
    // 撤销/重做搬进工具栏左端。
    expect(find.text('即时渲染'), findsOneWidget);
    await tester.tap(find.byType(MarkdownView).first, warnIfMissed: false);
    await tester.pump();
    expect(find.text('即时渲染'), findsNothing);
    expect(find.byTooltip('撤销'), findsOneWidget);
    expect(find.byTooltip('重做'), findsOneWidget);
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
      ShijianApp(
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
      reason: '编辑页应按预览的正文滚动比例定位，而不是从顶部开始',
    );
    expect(find.byType(LiveMarkdownEditor), findsOneWidget);
    expect(tester.takeException(), isNull);

    entries.dispose();
    settings.dispose();
    updates.dispose();
  });
}
