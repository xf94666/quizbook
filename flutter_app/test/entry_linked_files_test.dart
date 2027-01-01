import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shijian/data/db/app_database.dart';
import 'package:shijian/data/models/entry.dart';
import 'package:shijian/data/repositories/entry_repository.dart';
import 'package:shijian/main.dart';
import 'package:shijian/state/draft_store.dart';
import 'package:shijian/state/entries_controller.dart';
import 'package:shijian/state/session_controller.dart';
import 'package:shijian/state/settings_controller.dart';
import 'package:shijian/state/update_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('旧条目的 linkedFileIds 不再显示关联资料界面，编辑保存后原数据保留', (tester) async {
    SharedPreferences.setMockInitialValues({});
    late Directory temp;
    late AppDatabase database;
    late SqliteEntryRepository entryRepository;
    late EntriesController entries;
    late SettingsController settings;
    late DraftStore drafts;
    late SessionController session;
    late UpdateController updates;

    await tester.runAsync(() async {
      temp = await Directory.systemTemp.createTemp('shijian-linked-');
      database = await AppDatabase.openInMemory();
      entryRepository = SqliteEntryRepository(database);
      final now = DateTime(2026, 12, 26, 8);
      await entryRepository.saveEntry(
        Entry(
          id: 'e1',
          title: '旧条目样例',
          body: '正文',
          category: '学习',
          tags: const [],
          linkedFileIds: const ['f1', 'gone'],
          createdAt: now,
          updatedAt: now,
          history: const [],
        ),
      );
      await entryRepository.saveEntry(
        Entry(
          id: 'e-file',
          title: '导入的讲义',
          body: '',
          category: '',
          tags: const [],
          linkedFileIds: const ['f1'],
          createdAt: now,
          updatedAt: now,
          history: const [],
        ),
      );
      entries = EntriesController(entryRepository);
      await entries.load();
      final preferences = await SharedPreferences.getInstance();
      settings = SettingsController(preferences);
      drafts = DraftStore(preferences);
      session = SessionController.test(
        preferences: preferences,
        entries: entries,
        repository: entryRepository,
      );
      updates = UpdateController.forTest();
    });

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

    // 详情页：不再显示「关联资料 N 篇」、资料按钮和「添加资料」入口。
    await tester.tap(find.text('旧条目样例'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('detail-add-material')), findsNothing);
    expect(find.text('添加资料'), findsNothing);
    expect(find.textContaining('关联资料'), findsNothing);
    expect(find.text('资料已丢失'), findsNothing);

    // 编辑页：展开标题信息后只有分类/标签两枚胶囊，没有关联资料入口。
    await tester.tap(find.byTooltip('编辑'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const ValueKey('header-toggle')));
    await tester.pump();
    expect(find.text('关联资料'), findsNothing);
    expect(find.text('资料 2'), findsNothing);
    expect(find.byTooltip('添加资料'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('editor-save')));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump();
    await tester.pumpAndSettle();
    final saved = await tester.runAsync(() => entryRepository.getEntry('e1'));
    expect(saved!.linkedFileIds, [
      'f1',
      'gone',
    ], reason: '界面移除关联资料入口后，旧数据仍须原样保留（导出与同步指纹依赖它）');
    expect(saved.title, '旧条目样例');
    expect(saved.body, '正文');

    // 资料条目的空正文提示改成指向三点菜单打开原件，不再提「上方资料」。
    await tester.tap(find.byTooltip('返回').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('导入的讲义'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('原件已作为资料保存'), findsOneWidget);
    expect(find.textContaining('点上方资料'), findsNothing);
    expect(find.textContaining('用其他应用打开'), findsOneWidget);
    expect(tester.takeException(), isNull);

    entries.dispose();
    settings.dispose();
    updates.dispose();
    await tester.runAsync(() async {
      await database.close();
      await temp.delete(recursive: true);
    });
  });
}
