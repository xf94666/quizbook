import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:slipbook/data/db/app_database.dart';
import 'package:slipbook/data/models/entry.dart';
import 'package:slipbook/data/models/library_file.dart';
import 'package:slipbook/data/repositories/entry_repository.dart';
import 'package:slipbook/data/repositories/file_repository.dart';
import 'package:slipbook/data/storage/file_store.dart';
import 'package:slipbook/main.dart';
import 'package:slipbook/state/draft_store.dart';
import 'package:slipbook/state/entries_controller.dart';
import 'package:slipbook/state/files_controller.dart';
import 'package:slipbook/state/session_controller.dart';
import 'package:slipbook/state/settings_controller.dart';
import 'package:slipbook/state/update_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('编辑页可多选关联资料，详情页列出全部关联并可保留缺失项', (tester) async {
    SharedPreferences.setMockInitialValues({});
    late Directory temp;
    late AppDatabase database;
    late SqliteEntryRepository entryRepository;
    late SqliteFileRepository fileRepository;
    late FilesController files;
    late EntriesController entries;
    late SettingsController settings;
    late DraftStore drafts;
    late SessionController session;
    late UpdateController updates;

    await tester.runAsync(() async {
      temp = await Directory.systemTemp.createTemp('slipbook-linked-');
      database = await AppDatabase.openInMemory();
      entryRepository = SqliteEntryRepository(database);
      fileRepository = SqliteFileRepository(database);
      final store = FileStore(root: temp);
      final now = DateTime(2026, 12, 26, 8);
      await fileRepository.saveFile(
        LibraryFile(
          id: 'f1',
          name: '复习提纲',
          category: '学习',
          ext: '.pdf',
          size: 3,
          storedName: await store.writeBytes('f1_复习提纲.pdf', [1, 2, 3]),
          tags: const [],
          note: '',
          createdAt: now,
          updatedAt: now,
        ),
      );
      await fileRepository.saveFile(
        LibraryFile(
          id: 'f2',
          name: '错题照片',
          category: '',
          ext: '.png',
          size: 4,
          storedName: await store.writeBytes('f2_错题照片.png', [4, 5, 6, 7]),
          tags: const [],
          note: '',
          createdAt: now,
          updatedAt: now,
        ),
      );
      await entryRepository.saveEntry(
        Entry(
          id: 'e1',
          title: '关联资料测试',
          body: '正文',
          category: '',
          tags: const [],
          linkedFileIds: const ['f1', 'gone'],
          createdAt: now,
          updatedAt: now,
          history: const [],
        ),
      );
      files = FilesController(fileRepository, store: store);
      await files.load();
      entries = EntriesController(entryRepository);
      await entries.load();
      final preferences = await SharedPreferences.getInstance();
      settings = SettingsController(preferences);
      drafts = DraftStore(preferences);
      session = SessionController.test(
        preferences: preferences,
        entries: entries,
        repository: entryRepository,
        files: files,
      );
      updates = UpdateController.forTest();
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

    await tester.tap(find.text('关联资料测试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('复习提纲'), findsOneWidget);
    expect(find.text('资料已丢失'), findsOneWidget);

    await tester.tap(find.byTooltip('编辑'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('资料 2'), findsOneWidget);
    await tester.tap(find.text('资料 2'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('另有 1 份关联资料已不在文件库中'), findsOneWidget);
    expect(find.text('错题照片'), findsOneWidget);

    await tester.tap(find.text('错题照片'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('完成'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('资料 3'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('editor-save')));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump();
    await tester.pumpAndSettle();
    final saved = await tester.runAsync(() => entryRepository.getEntry('e1'));
    expect(saved!.linkedFileIds, ['f1', 'gone', 'f2']);
    expect(find.text('复习提纲'), findsOneWidget);
    expect(find.text('错题照片'), findsOneWidget);
    expect(find.text('资料已丢失'), findsOneWidget);

    entries.dispose();
    files.dispose();
    settings.dispose();
    updates.dispose();
    await tester.runAsync(() async {
      await database.close();
      await temp.delete(recursive: true);
    });
  });
}
