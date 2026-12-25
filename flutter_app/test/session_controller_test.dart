import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shijian/data/db/app_database.dart';
import 'package:shijian/data/models/entry.dart';
import 'package:shijian/data/repositories/entry_repository.dart';
import 'package:shijian/state/entries_controller.dart';
import 'package:shijian/state/session_controller.dart';

Entry sample(String id) {
  final now = DateTime(2026, 12, 25, 10);
  return Entry(
    id: id,
    title: id,
    body: '正文',
    category: '数学',
    tags: const ['重点'],
    linkedFileIds: const [],
    kind: EntryKind.note,
    createdAt: now,
    updatedAt: now,
    history: const [],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('置顶、删除到垃圾站都会改变同步指纹；还原后恢复', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final database = await AppDatabase.openInMemory();
    final repository = SqliteEntryRepository(database);
    final entries = EntriesController(repository);
    await entries.load();
    final session = SessionController.test(
      preferences: preferences,
      entries: entries,
      repository: repository,
    );

    await entries.saveEntry(sample('a'));
    final initial = session.syncHash;
    expect(initial, hasLength(64));

    await entries.togglePinned(entries.all.single);
    final pinned = session.syncHash;
    expect(pinned, isNot(initial));

    await entries.trashEntry('a');
    final trashed = session.syncHash;
    expect(trashed, isNot(pinned));
    expect(session.syncSummary['records'], 0);

    await entries.restoreEntry('a');
    expect(session.syncHash, pinned);

    session.dispose();
    await database.close();
  });

  test('本机名称会保存并限制长度', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final database = await AppDatabase.openInMemory();
    final repository = SqliteEntryRepository(database);
    final entries = EntriesController(repository);
    await entries.load();
    final session = SessionController.test(
      preferences: preferences,
      entries: entries,
      repository: repository,
    );

    await session.renameDevice('  我的 Windows 电脑  ');
    expect(session.deviceName, '我的 Windows 电脑');

    await session.renameDevice('名' * 30);
    expect(session.deviceName.length, 24);

    session.dispose();
    await database.close();
  });
}
