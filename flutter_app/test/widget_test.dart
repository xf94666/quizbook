import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shijian/data/models/entry.dart';
import 'package:shijian/data/repositories/entry_repository.dart';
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
}
