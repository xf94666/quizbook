import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:slipbook/data/db/app_database.dart';
import 'package:slipbook/data/repositories/entry_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('旧数据库保留 kind 列时仍能升级读取并写入新条目', () async {
    sqfliteFfiInit();
    final temp = await Directory.systemTemp.createTemp('slipbook-db-v6-');
    final path = '${temp.path}/old.db';
    final oldDb = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 6,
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
        },
      ),
    );
    await oldDb.insert('entries', {
      'id': 'old-paper',
      'title': '旧试卷',
      'body': '旧正文',
      'kind': 'paper',
      'created_at': '2026-12-01T10:00:00.000Z',
      'updated_at': '2026-12-01T10:00:00.000Z',
    });
    await oldDb.close();

    final db = await AppDatabase.openAt(path);
    final repo = SqliteEntryRepository(db);
    final old = await repo.getEntry('old-paper');
    expect(old, isNotNull);
    expect(old!.title, '旧试卷');
    await repo.saveEntry(old.copyWith(title: '改过的旧试卷'));
    final updated = await repo.getEntry('old-paper');
    expect(updated!.title, '改过的旧试卷');
    await db.close();
    await temp.delete(recursive: true);
  });
}
