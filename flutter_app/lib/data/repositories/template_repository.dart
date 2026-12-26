import 'package:sqflite/sqflite.dart';

import '../db/app_database.dart';
import '../models/entry_template.dart';

abstract class TemplateRepository {
  Future<List<EntryTemplate>> listTemplates();

  Future<void> saveTemplate(EntryTemplate template);

  Future<void> deleteTemplate(String id);
}

class SqliteTemplateRepository implements TemplateRepository {
  SqliteTemplateRepository(this._database);

  final AppDatabase _database;

  Database get _db => _database.db;

  @override
  Future<List<EntryTemplate>> listTemplates() async {
    final rows = await _db.query('templates', orderBy: 'updated_at DESC');
    return rows.map(EntryTemplate.fromDbMap).toList(growable: false);
  }

  @override
  Future<void> saveTemplate(EntryTemplate template) async {
    await _db.insert(
      'templates',
      template.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> deleteTemplate(String id) async {
    await _db.delete('templates', where: 'id = ?', whereArgs: [id]);
  }
}
