import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:slipbook/data/db/app_database.dart';
import 'package:slipbook/data/models/entry.dart';
import 'package:slipbook/data/repositories/entry_repository.dart';
import 'package:slipbook/data/share/entry_share.dart';
import 'package:slipbook/state/entries_controller.dart';
import 'package:slipbook/state/session_controller.dart';

Entry _entry() {
  final now = DateTime(2026, 12, 26, 10);
  return Entry(
    id: 'source',
    title: '分享标题',
    body: '# 正文\n\n内容',
    category: '数学',
    tags: const ['重点'],
    linkedFileIds: const [],
    createdAt: now,
    updatedAt: now,
    history: const [],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('条目分享包可往返标题、正文、分类和标签', () {
    final payload = EntrySharePayload.tryParse(
      jsonEncode(EntrySharePayload.fromEntry(_entry()).toJson()),
    );
    expect(payload, isNotNull);
    final imported = payload!.toEntry();
    expect(imported.id, startsWith('shared_'));
    expect(imported.title, '分享标题');
    expect(imported.body, '# 正文\n\n内容');
    expect(imported.category, '数学');
    expect(imported.tags, ['重点']);
    expect(imported.linkedFileIds, isEmpty);
  });

  test('条目分享包保留编辑历史和原始更新时间，不按导入时间覆盖', () {
    final created = DateTime(2026, 12, 29, 5);
    final modified = DateTime(2026, 12, 29, 6, 5);
    final source = Entry(
      id: 'source',
      title: 'AAA',
      body: '正文',
      category: '',
      tags: const [],
      linkedFileIds: const [],
      createdAt: created,
      updatedAt: modified,
      history: [
        EntryHistory(at: created, delta: 2, size: 2, first: true),
        EntryHistory(at: modified, delta: 4, size: 6),
      ],
    );
    final payload = EntrySharePayload.tryParse(
      jsonEncode(EntrySharePayload.fromEntry(source).toJson()),
    );
    expect(payload, isNotNull);
    final imported = payload!.toEntry(now: DateTime(2026, 12, 29, 8));
    expect(imported.createdAt, created);
    expect(imported.updatedAt, modified);
    expect(imported.history, hasLength(2));
    expect(imported.history[0].at, created);
    expect(imported.history[0].first, isTrue);
    expect(imported.history[0].delta, 2);
    expect(imported.history[1].at, modified);
    expect(imported.history[1].delta, 4);
    expect(imported.history[1].size, 6);
  });

  test('旧版分享包没有 history 时仍可导入并保留原更新时间', () {
    final modified = DateTime(2026, 12, 29, 6, 5);
    final legacy = {
      'format': EntrySharePayload.format,
      'version': 1,
      'title': '旧包',
      'body': '内容',
      'category': '',
      'tags': <String>[],
      'createdAt': DateTime(2026, 12, 29, 5).toIso8601String(),
      'updatedAt': modified.toIso8601String(),
    };
    final payload = EntrySharePayload.tryParse(jsonEncode(legacy));
    expect(payload, isNotNull);
    final imported = payload!.toEntry(now: DateTime(2026, 12, 29, 8));
    expect(imported.updatedAt, modified);
    expect(imported.history, isEmpty);
  });

  test('从缓存目录导入条目包并生成新 id', () async {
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
    final dir = await Directory.systemTemp.createTemp('slipbook-entry-');
    final file = File('${dir.path}/分享标题.slipbook-entry');
    await file.writeAsString(
      jsonEncode(EntrySharePayload.fromEntry(_entry()).toJson()),
    );

    final imported = await session.importSharedEntries([file.path]);
    expect(imported, [file.path]);
    expect(entries.all, hasLength(1));
    expect(entries.all.single.title, '分享标题');
    expect(entries.all.single.id, isNot('source'));

    session.dispose();
    await database.close();
    await dir.delete(recursive: true);
  });
}
