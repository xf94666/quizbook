import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:slipbook/data/db/app_database.dart';
import 'package:slipbook/data/models/entry_template.dart';
import 'package:slipbook/data/repositories/entry_repository.dart';
import 'package:slipbook/data/repositories/template_repository.dart';
import 'package:slipbook/state/templates_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('模板可新建、编辑、删除，分类标签改名删除会同步模板', () async {
    final database = await AppDatabase.openInMemory();
    final entries = SqliteEntryRepository(database);
    final controller = TemplatesController(SqliteTemplateRepository(database));
    await controller.load();

    final created = await controller.create(
      name: '每日总结',
      title: '今日总结',
      body: '## 完成\n\n- ',
      category: '总结',
      tags: const ['重点'],
    );
    expect(controller.count, 1);
    expect(controller.templates.single.name, '每日总结');

    await entries.renameCategory('总结', '复盘');
    await entries.renameTag('重点', '易错');
    await controller.load();
    expect(controller.templates.single.category, '复盘');
    expect(controller.templates.single.tags, ['易错']);

    await entries.deleteCategory('复盘');
    await entries.deleteTag('易错');
    await controller.load();
    expect(controller.templates.single.category, '');
    expect(controller.templates.single.tags, isEmpty);

    await controller.save(
      created.copyWith(name: '周总结', updatedAt: DateTime(2026, 12, 26)),
    );
    expect(controller.templates.single.name, '周总结');

    await controller.delete(created.id);
    expect(controller.count, 0);
    controller.dispose();
    await database.close();
  });

  test('v5 旧数据库升级到 v6 保留旧数据并新增模板表', () async {
    sqfliteFfiInit();
    sqflite.databaseFactory = databaseFactoryFfi;
    final temp = await Directory.systemTemp.createTemp('slipbook-v5-');
    final path = '${temp.path}/slipbook.db';
    final old = await sqflite.openDatabase(
      path,
      options: sqflite.OpenDatabaseOptions(
        version: 5,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE entries (
              id TEXT PRIMARY KEY,
              title TEXT NOT NULL DEFAULT '',
              body TEXT NOT NULL DEFAULT '',
              category TEXT NOT NULL DEFAULT '',
              tags TEXT NOT NULL DEFAULT '[]',
              linked_file_ids TEXT NOT NULL DEFAULT '[]',
              kind TEXT NOT NULL DEFAULT 'note',
              created_at TEXT NOT NULL,
              updated_at TEXT NOT NULL,
              history TEXT NOT NULL DEFAULT '[]',
              pinned INTEGER NOT NULL DEFAULT 0,
              trashed_at TEXT
            )
          ''');
          await db.execute('''
            CREATE TABLE categories (
              name TEXT PRIMARY KEY,
              created_at TEXT NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE tags (
              name TEXT PRIMARY KEY,
              created_at TEXT NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE files (
              id TEXT PRIMARY KEY,
              name TEXT NOT NULL DEFAULT '',
              category TEXT NOT NULL DEFAULT '',
              ext TEXT NOT NULL DEFAULT '',
              size INTEGER NOT NULL DEFAULT 0,
              stored_name TEXT NOT NULL DEFAULT '',
              tags TEXT NOT NULL DEFAULT '[]',
              note TEXT NOT NULL DEFAULT '',
              created_at TEXT NOT NULL,
              updated_at TEXT NOT NULL,
              trashed_at TEXT
            )
          ''');
        },
      ),
    );
    final now = DateTime(2026, 12, 25, 10).toIso8601String();
    await old.insert('entries', {
      'id': 'old-1',
      'title': '旧条目',
      'body': '旧正文',
      'category': '学校',
      'tags': jsonEncode(['重点']),
      'linked_file_ids': '[]',
      'kind': 'note',
      'created_at': now,
      'updated_at': now,
      'history': '[]',
      'pinned': 0,
    });
    await old.insert('categories', {'name': '学校', 'created_at': now});
    await old.insert('tags', {'name': '重点', 'created_at': now});
    await old.close();

    final upgraded = await AppDatabase.openAt(path);
    final entries = SqliteEntryRepository(upgraded);
    final list = await entries.listEntries();
    expect(list.map((e) => e.id), ['old-1']);
    expect(list.single.title, '旧条目');
    expect(await entries.listCategories(), ['学校']);
    expect(await entries.listTags(), ['重点']);

    final templates = TemplatesController(SqliteTemplateRepository(upgraded));
    await templates.load();
    await templates.create(
      name: '测试模板',
      title: '标题',
      body: '正文',
      category: '学校',
      tags: const ['重点'],
    );
    expect(templates.count, 1);
    templates.dispose();
    await upgraded.close();
    await temp.delete(recursive: true);
  });

  test('模板 JSON 往返保留字段', () {
    final now = DateTime(2026, 12, 26, 9, 30);
    final template = EntryTemplate(
      id: 't1',
      name: '日常',
      title: '标题',
      body: '正文',
      category: '总结',
      tags: const ['重点', '复习'],
      createdAt: now,
      updatedAt: now,
    );
    final copy = EntryTemplate.fromJson(template.toJson());
    expect(copy.id, 't1');
    expect(copy.name, '日常');
    expect(copy.tags, ['重点', '复习']);
    expect(copy.createdAt, now);
  });
}
