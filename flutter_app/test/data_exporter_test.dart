import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:slipbook/data/backup/data_exporter.dart';
import 'package:slipbook/data/db/app_database.dart';
import 'package:slipbook/data/legacy/legacy_importer.dart';
import 'package:slipbook/data/models/entry.dart';
import 'package:slipbook/data/models/library_file.dart';
import 'package:slipbook/data/repositories/entry_repository.dart';
import 'package:slipbook/data/repositories/file_repository.dart';
import 'package:slipbook/data/storage/file_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('导出的 ZIP 能重新导入且不重复生成资料条目', () async {
    final temp = await Directory.systemTemp.createTemp('slipbook-export-');
    final sourceDb = await AppDatabase.openInMemory();
    final sourceEntries = SqliteEntryRepository(sourceDb);
    final sourceFiles = SqliteFileRepository(sourceDb);
    final store = FileStore(root: temp);
    final now = DateTime(2026, 12, 25, 10);
    final storedName = await store.writeBytes(
      'f1_资料.txt',
      Uint8List.fromList([1, 2, 3]),
    );
    await sourceFiles.saveFile(
      LibraryFile(
        id: 'f1',
        name: '资料',
        category: '数学',
        ext: '.txt',
        size: 3,
        storedName: storedName,
        tags: const [],
        note: '备注',
        createdAt: now,
        updatedAt: now,
      ),
    );
    final secondStored = await store.writeBytes(
      'f2_参考图.png',
      Uint8List.fromList([4, 5, 6]),
    );
    await sourceFiles.saveFile(
      LibraryFile(
        id: 'f2',
        name: '参考图',
        category: '数学',
        ext: '.png',
        size: 3,
        storedName: secondStored,
        tags: const [],
        note: '',
        createdAt: now,
        updatedAt: now,
      ),
    );
    await sourceEntries.saveCategory('数学');
    await sourceEntries.saveEntry(
      Entry(
        id: 'r1',
        title: '记录',
        body: '正文\n\n![参考图](slipbook-file://f2)',
        category: '数学',
        tags: const ['重点'],
        linkedFileIds: const ['f1', 'f2'],
        createdAt: now,
        updatedAt: now,
        history: const [],
      ),
    );
    await sourceEntries.saveEntry(
      Entry(
        id: 'file_f1',
        title: '资料',
        body: '',
        category: '数学',
        tags: const [],
        linkedFileIds: const ['f1'],
        createdAt: now,
        updatedAt: now,
        history: const [],
      ),
    );

    final bytes = await DataExporter(
      entries: await sourceEntries.listEntries(),
      files: await sourceFiles.listFiles(),
      categories: await sourceEntries.listCategories(),
      store: store,
      accountName: '本机',
    ).build();
    final zip = File('${temp.path}/export.zip');
    await zip.writeAsBytes(bytes);
    await sourceDb.close();

    final targetDb = await AppDatabase.openInMemory();
    final targetEntries = SqliteEntryRepository(targetDb);
    final targetFiles = SqliteFileRepository(targetDb);
    final importer = LegacyImporter(
      entries: targetEntries,
      files: targetFiles,
      store: store,
      database: targetDb,
    );

    final report = await importer.import(zip);

    expect(report.records, 1);
    expect(report.files, 2);
    expect(report.failed, 0);
    final imported = await targetEntries.listEntries();
    final record = imported.firstWhere((entry) => entry.id == 'r1');
    expect(record.linkedFileIds, ['f1', 'f2']);
    expect(record.body, contains('slipbook-file://f2'));
    expect(imported.where((entry) => entry.id == 'file_f1'), hasLength(1));
    expect(imported.where((entry) => entry.id == 'file_f2'), isEmpty);
    expect(imported, hasLength(2));
    final files = await targetFiles.listFiles();
    expect(files.map((file) => file.id).toSet(), {'f1', 'f2'});
    final file = files.firstWhere((file) => file.id == 'f1');
    expect(await (await store.fileFor(file.storedName)).readAsBytes(), [
      1,
      2,
      3,
    ]);
    final second = files.firstWhere((file) => file.id == 'f2');
    expect(await (await store.fileFor(second.storedName)).readAsBytes(), [
      4,
      5,
      6,
    ]);

    await targetDb.close();
    await temp.delete(recursive: true);
  });
}
