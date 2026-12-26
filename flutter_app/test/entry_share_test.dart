import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shijian/data/db/app_database.dart';
import 'package:shijian/data/models/entry.dart';
import 'package:shijian/data/repositories/entry_repository.dart';
import 'package:shijian/data/share/entry_share.dart';
import 'package:shijian/state/entries_controller.dart';
import 'package:shijian/state/session_controller.dart';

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
    final dir = await Directory.systemTemp.createTemp('shijian-entry-');
    final file = File('${dir.path}/分享标题.shijian-entry');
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
