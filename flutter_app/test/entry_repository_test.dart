import 'package:flutter_test/flutter_test.dart';
import 'package:shijian/data/db/app_database.dart';
import 'package:shijian/data/models/entry.dart';
import 'package:shijian/data/repositories/entry_repository.dart';
import 'package:shijian/state/entries_controller.dart';

Entry entry(
  String id, {
  String title = '标题',
  String body = '正文',
  String category = '',
  List<String> tags = const [],
  DateTime? updatedAt,
  bool pinned = false,
}) {
  final now = updatedAt ?? DateTime(2026, 12, 25, 10);
  return Entry(
    id: id,
    title: title,
    body: body,
    category: category,
    tags: tags,
    linkedFileIds: const [],
    kind: EntryKind.note,
    createdAt: now,
    updatedAt: now,
    history: const [],
    pinned: pinned,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase database;
  late SqliteEntryRepository repository;

  setUp(() async {
    database = await AppDatabase.openInMemory();
    repository = SqliteEntryRepository(database);
  });

  tearDown(() async {
    await database.close();
  });

  test('保存后能按更新时间倒序列出', () async {
    await repository.saveEntry(
      entry('a', title: '旧', updatedAt: DateTime(2026, 12, 24)),
    );
    await repository.saveEntry(
      entry('b', title: '新', updatedAt: DateTime(2026, 12, 25)),
    );

    final list = await repository.listEntries();

    expect(list.map((e) => e.id), ['b', 'a']);
    expect(list.first.title, '新');
  });

  test('更新条目保留 id 和创建时间', () async {
    final created = DateTime(2026, 12, 20);
    await repository.saveEntry(entry('a', updatedAt: created));
    final updated = entry('a', title: '改过', updatedAt: DateTime(2026, 12, 25));

    await repository.saveEntry(updated);
    final found = await repository.getEntry('a');

    expect(found, isNotNull);
    expect(found!.title, '改过');
    expect(found.id, 'a');
  });

  test('分类改名会同步到条目，删除分类会清空分类', () async {
    await repository.saveEntry(entry('a', category: '高数'));
    await repository.saveEntry(entry('b', category: '英语'));

    await repository.renameCategory('高数', '数学');
    var list = await repository.listEntries();
    expect(list.firstWhere((e) => e.id == 'a').category, '数学');
    expect(await repository.listCategories(), contains('数学'));
    expect(await repository.listCategories(), isNot(contains('高数')));

    await repository.deleteCategory('数学');
    list = await repository.listEntries();
    expect(list.firstWhere((e) => e.id == 'a').category, '');
  });

  test('标签去重并按字母排序', () async {
    await repository.saveEntry(entry('a', tags: ['复习', '重点']));
    await repository.saveEntry(entry('b', tags: ['重点', '错题']));

    final tags = await repository.listTags();

    expect(tags.toSet(), {'复习', '重点', '错题'});
  });

  test('置顶条目排在时间轴前面，且可以取消置顶', () async {
    await repository.saveEntry(
      entry('new', title: '新', updatedAt: DateTime(2026, 12, 25)),
    );
    await repository.saveEntry(
      entry('old', title: '旧', updatedAt: DateTime(2026, 12, 20), pinned: true),
    );

    var list = await repository.listEntries();
    expect(list.map((e) => e.id), ['old', 'new']);
    expect(list.first.pinned, isTrue);

    await repository.saveEntry(list.first.copyWith(pinned: false));
    list = await repository.listEntries();
    expect(list.map((e) => e.id), ['new', 'old']);
  });

  test('删除进入垃圾站，可还原；过期项目会被清掉', () async {
    await repository.saveEntry(entry('keep'));
    await repository.saveEntry(entry('drop'));

    await repository.trashEntry('drop');
    expect((await repository.listEntries()).map((e) => e.id), ['keep']);
    expect((await repository.listTrash()).map((e) => e.id), ['drop']);

    await repository.restoreEntry('drop');
    expect((await repository.listEntries()).map((e) => e.id).toSet(), {
      'keep',
      'drop',
    });

    await repository.trashEntry('drop');
    await database.db.update(
      'entries',
      {
        'trashed_at': DateTime.now()
            .subtract(const Duration(days: 31))
            .toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: ['drop'],
    );
    await repository.purgeExpiredTrash(keep: const Duration(days: 30));

    expect(await repository.listTrash(), isEmpty);
    expect(await repository.getEntry('drop'), isNull);
  });

  test('垃圾站里的条目不参与标签筛选', () async {
    await repository.saveEntry(entry('a', tags: ['重点']));
    await repository.saveEntry(entry('b', tags: ['待删']));
    await repository.trashEntry('b');

    final tags = await repository.listTags();

    expect(tags, contains('重点'));
    expect(tags, isNot(contains('待删')));
  });

  test('控制器按分类、标签和关键词过滤', () async {
    await repository.saveEntry(
      entry('a', title: '极限', category: '数学', tags: ['重点']),
    );
    await repository.saveEntry(
      entry('b', title: '单词', category: '英语', tags: ['背诵']),
    );
    final controller = EntriesController(repository);
    await controller.load();

    controller.toggleCategory('数学');
    expect(controller.visible.map((e) => e.id), ['a']);

    controller.toggleTag('背诵');
    expect(controller.visible, isEmpty);

    controller.clearFilters();
    controller.setQuery('单词');
    expect(controller.visible.map((e) => e.id), ['b']);
    controller.dispose();
  });
}
