import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shijian/data/models/entry.dart';
import 'package:shijian/data/repositories/entry_repository.dart';
import 'package:shijian/main.dart';
import 'package:shijian/state/draft_store.dart';
import 'package:shijian/state/entries_controller.dart';
import 'package:shijian/state/session_controller.dart';
import 'package:shijian/state/settings_controller.dart';

class _FakeRepository implements EntryRepository {
  final List<Entry> entries = [];
  final Set<String> categories = {};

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
    final tags = <String>{};
    for (final entry in entries) {
      tags.addAll(entry.tags);
    }
    return tags.toList()..sort();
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

    await tester.pumpWidget(
      ShijianApp(session: session, settings: settings, drafts: drafts),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('还没有条目'), findsOneWidget);
    await tester.tap(find.byTooltip('新建条目'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('新建条目'), findsWidgets);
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

    entries.dispose();
    settings.dispose();
  });
}
