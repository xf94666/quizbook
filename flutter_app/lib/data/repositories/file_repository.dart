import 'package:sqflite/sqflite.dart';

import '../db/app_database.dart';
import '../models/library_file.dart';

abstract class FileRepository {
  Future<List<LibraryFile>> listFiles();

  Future<LibraryFile?> getFile(String id);

  Future<void> saveFile(LibraryFile file);

  Future<void> deleteFile(String id);
}

class SqliteFileRepository implements FileRepository {
  SqliteFileRepository(this._database);

  final AppDatabase _database;

  Database get _db => _database.db;

  @override
  Future<List<LibraryFile>> listFiles() async {
    final rows = await _db.query(
      'files',
      where: 'trashed_at IS NULL',
      orderBy: 'updated_at DESC',
    );
    return rows.map(LibraryFile.fromDbMap).toList(growable: false);
  }

  @override
  Future<LibraryFile?> getFile(String id) async {
    final rows = await _db.query(
      'files',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return LibraryFile.fromDbMap(rows.first);
  }

  @override
  Future<void> saveFile(LibraryFile file) async {
    await _db.transaction((txn) async {
      await txn.insert(
        'files',
        file.toDbMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      final category = file.category.trim();
      if (category.isNotEmpty) {
        await txn.insert('categories', {
          'name': category,
          'created_at': DateTime.now().toIso8601String(),
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    });
  }

  @override
  Future<void> deleteFile(String id) async {
    await _db.delete('files', where: 'id = ?', whereArgs: [id]);
  }
}
