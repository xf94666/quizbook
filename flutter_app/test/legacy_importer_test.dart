import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:slipbook/data/db/app_database.dart';
import 'package:slipbook/data/legacy/legacy_importer.dart';
import 'package:slipbook/data/repositories/entry_repository.dart';
import 'package:slipbook/data/repositories/file_repository.dart';
import 'package:slipbook/data/storage/file_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('读取旧版 ZIP 并导入记录、分类和资料原件', () async {
    final temp = await Directory.systemTemp.createTemp('slipbook-import-');
    final zip = File('${temp.path}/old.zip');
    final payload = {
      'schema': 1,
      'exportedAt': '2026-12-25T12:00:00.000Z',
      'account': {'id': 'local', 'name': '本机'},
      'data': {
        'records': [
          {
            'id': 'r1',
            'title': '旧记录',
            'content': '# 旧正文\n\n内容',
            'category': '数学',
            'paperId': 'f1',
            'createdAt': '2026-12-01T10:00:00.000Z',
            'updatedAt': '2026-12-02T10:00:00.000Z',
          },
        ],
        'categories': ['数学'],
        'filesCache': [
          {
            'id': 'f1',
            'name': '旧资料',
            'category': '数学',
            'ext': '.txt',
            'fileName': 'f1_旧资料.txt',
            'createdAt': '2026-12-01T10:00:00.000Z',
            'updatedAt': '2026-12-02T10:00:00.000Z',
          },
        ],
      },
    };
    final jsonBytes = utf8.encode(jsonEncode(payload));
    final docBytes = utf8.encode('旧资料内容');
    final archive = Archive()
      ..addFile(ArchiveFile('data.json', jsonBytes.length, jsonBytes))
      ..addFile(ArchiveFile('docs/f1_旧资料.txt', docBytes.length, docBytes));
    await zip.writeAsBytes(ZipEncoder().encode(archive));

    final database = await AppDatabase.openInMemory();
    final entries = SqliteEntryRepository(database);
    final files = SqliteFileRepository(database);
    final store = FileStore(root: temp);
    final importer = LegacyImporter(
      entries: entries,
      files: files,
      store: store,
      database: database,
    );

    final inspection = await importer.inspect(zip);
    expect(inspection.records, 1);
    expect(inspection.files, 1);
    expect(inspection.originals, 1);
    expect(inspection.categories, 1);
    expect(inspection.accountName, '本机');

    final report = await importer.import(zip);
    expect(report.records, 1);
    expect(report.files, 1);
    expect(report.failed, 0);

    final records = await entries.listEntries();
    final record = records.firstWhere((entry) => entry.id == 'r1');
    expect(record.title, '旧记录');
    expect(record.body, contains('旧正文'));
    expect(record.category, '数学');
    expect(record.linkedFileIds, ['f1']);
    final fileEntry = records.firstWhere((entry) => entry.id == 'file_f1');
    expect(fileEntry.title, '旧资料');
    expect(fileEntry.linkedFileIds, ['f1']);
    expect(await entries.listCategories(), contains('数学'));

    final stored = (await files.listFiles()).single;
    expect(stored.name, '旧资料');
    expect(stored.size, docBytes.length);
    final storedFile = await store.fileFor(stored.storedName);
    expect(await storedFile.readAsString(), '旧资料内容');

    final again = await importer.import(zip);
    expect(again.records, 0);
    expect(again.files, 0);
    expect(again.skipped, 2);

    await database.close();
    await temp.delete(recursive: true);
  });
}
