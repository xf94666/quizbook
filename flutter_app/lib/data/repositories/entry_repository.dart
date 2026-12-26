import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../db/app_database.dart';
import '../models/entry.dart';

abstract class EntryRepository {
  Future<List<Entry>> listEntries();

  Future<List<Entry>> listTrash();

  Future<Entry?> getEntry(String id);

  Future<void> saveEntry(Entry entry);

  Future<void> deleteEntry(String id);

  Future<void> trashEntry(String id);

  Future<void> restoreEntry(String id);

  Future<void> purgeExpiredTrash({Duration keep = const Duration(days: 30)});

  Future<List<String>> listCategories();

  Future<void> saveCategory(String name);

  Future<List<String>> listTags();

  Future<void> saveTag(String name);

  Future<void> renameCategory(String from, String to);

  Future<void> deleteCategory(String name);

  Future<void> renameTag(String from, String to);

  Future<void> deleteTag(String name);
}

class SqliteEntryRepository implements EntryRepository {
  SqliteEntryRepository(this._database);

  final AppDatabase _database;

  Database get _db => _database.db;

  @override
  Future<List<Entry>> listEntries() async {
    final rows = await _db.query(
      'entries',
      where: 'trashed_at IS NULL',
      orderBy: 'pinned DESC, updated_at DESC',
    );
    return rows.map(Entry.fromDbMap).toList(growable: false);
  }

  @override
  Future<List<Entry>> listTrash() async {
    final rows = await _db.query(
      'entries',
      where: 'trashed_at IS NOT NULL',
      orderBy: 'trashed_at DESC',
    );
    return rows.map(Entry.fromDbMap).toList(growable: false);
  }

  @override
  Future<Entry?> getEntry(String id) async {
    final rows = await _db.query(
      'entries',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Entry.fromDbMap(rows.first);
  }

  @override
  Future<void> saveEntry(Entry entry) async {
    await _db.transaction((txn) async {
      await txn.insert(
        'entries',
        entry.toDbMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      final category = entry.category.trim();
      if (category.isNotEmpty) {
        await txn.insert('categories', {
          'name': category,
          'created_at': DateTime.now().toIso8601String(),
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    });
  }

  @override
  Future<void> deleteEntry(String id) async {
    await _db.delete('entries', where: 'id = ?', whereArgs: [id]);
  }

  @override
  Future<void> trashEntry(String id) async {
    await _db.update(
      'entries',
      {'trashed_at': DateTime.now().toIso8601String()},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  @override
  Future<void> restoreEntry(String id) async {
    await _db.update(
      'entries',
      {'trashed_at': null},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  @override
  Future<void> purgeExpiredTrash({
    Duration keep = const Duration(days: 30),
  }) async {
    final cutoff = DateTime.now().subtract(keep).toIso8601String();
    await _db.delete(
      'entries',
      where: 'trashed_at IS NOT NULL AND trashed_at < ?',
      whereArgs: [cutoff],
    );
  }

  @override
  Future<List<String>> listCategories() async {
    final rows = await _db.rawQuery('''
      SELECT name FROM categories
      UNION
      SELECT DISTINCT category AS name FROM entries WHERE TRIM(category) <> ''
    ''');
    final categories = rows
        .map((row) => '${row['name'] ?? ''}'.trim())
        .where((name) => name.isNotEmpty)
        .toSet()
        .toList();
    categories.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return categories;
  }

  @override
  Future<void> saveCategory(String name) async {
    final value = name.trim();
    if (value.isEmpty) return;
    await _db.insert('categories', {
      'name': value,
      'created_at': DateTime.now().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  @override
  Future<void> renameCategory(String from, String to) async {
    final source = from.trim();
    final target = to.trim();
    if (source.isEmpty || source == target) return;
    await _db.transaction((txn) async {
      await txn.update(
        'entries',
        {'category': target},
        where: 'TRIM(category) = ?',
        whereArgs: [source],
      );
      await txn.update(
        'templates',
        {'category': target, 'updated_at': DateTime.now().toIso8601String()},
        where: 'TRIM(category) = ?',
        whereArgs: [source],
      );
      await txn.delete('categories', where: 'name = ?', whereArgs: [source]);
      if (target.isNotEmpty) {
        await txn.insert('categories', {
          'name': target,
          'created_at': DateTime.now().toIso8601String(),
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    });
  }

  @override
  Future<void> deleteCategory(String name) async {
    final target = name.trim();
    if (target.isEmpty) return;
    await _db.transaction((txn) async {
      await txn.update(
        'entries',
        {'category': ''},
        where: 'TRIM(category) = ?',
        whereArgs: [target],
      );
      await txn.update(
        'templates',
        {'category': '', 'updated_at': DateTime.now().toIso8601String()},
        where: 'TRIM(category) = ?',
        whereArgs: [target],
      );
      await txn.delete('categories', where: 'name = ?', whereArgs: [target]);
    });
  }

  @override
  Future<List<String>> listTags() async {
    final tags = <String>{};
    final stored = await _db.query('tags', columns: ['name']);
    for (final row in stored) {
      final text = '${row['name'] ?? ''}'.trim();
      if (text.isNotEmpty) tags.add(text);
    }
    final rows = await _db.query(
      'entries',
      columns: ['tags'],
      where: 'trashed_at IS NULL',
    );
    for (final row in rows) {
      tags.addAll(_decodeTags(row['tags']));
    }
    final list = tags.toList();
    list.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return list;
  }

  @override
  Future<void> saveTag(String name) async {
    final value = name.trim();
    if (value.isEmpty) return;
    await _db.insert('tags', {
      'name': value,
      'created_at': DateTime.now().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  @override
  Future<void> renameTag(String from, String to) async {
    final source = from.trim();
    final target = to.trim();
    if (source.isEmpty || target.isEmpty || source == target) return;
    await _db.transaction((txn) async {
      await _replaceTagInTable(txn, 'entries', source, target);
      await _replaceTagInTable(txn, 'templates', source, target);
      await txn.delete('tags', where: 'name = ?', whereArgs: [source]);
      await txn.insert('tags', {
        'name': target,
        'created_at': DateTime.now().toIso8601String(),
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    });
  }

  @override
  Future<void> deleteTag(String name) async {
    final target = name.trim();
    if (target.isEmpty) return;
    await _db.transaction((txn) async {
      await _replaceTagInTable(txn, 'entries', target, null);
      await _replaceTagInTable(txn, 'templates', target, null);
      await txn.delete('tags', where: 'name = ?', whereArgs: [target]);
    });
  }
}

Future<void> _replaceTagInTable(
  DatabaseExecutor db,
  String table,
  String source,
  String? target,
) async {
  final rows = await db.query(table, columns: ['id', 'tags']);
  for (final row in rows) {
    final tags = _decodeTags(row['tags']);
    if (!tags.contains(source)) continue;
    final next = <String>[];
    for (final tag in tags) {
      final value = tag == source ? target : tag;
      if (value != null && value.isNotEmpty && !next.contains(value)) {
        next.add(value);
      }
    }
    await db.update(
      table,
      {'tags': jsonEncode(next)},
      where: 'id = ?',
      whereArgs: [row['id']],
    );
  }
}

List<String> _decodeTags(Object? raw) {
  if (raw is! String || raw.isEmpty) return const [];
  try {
    final value = jsonDecode(raw);
    if (value is! List) return const [];
    return value
        .map((tag) => '$tag'.trim())
        .where((tag) => tag.isNotEmpty)
        .toList(growable: false);
  } catch (_) {
    return const [];
  }
}
