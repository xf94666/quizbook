import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:slipbook/data/backup/auto_backup.dart';
import 'package:slipbook/data/backup/data_exporter.dart';
import 'package:slipbook/data/db/app_database.dart';
import 'package:slipbook/data/legacy/legacy_importer.dart';
import 'package:slipbook/data/models/entry.dart';
import 'package:slipbook/data/models/entry_template.dart';
import 'package:slipbook/data/models/library_file.dart';
import 'package:slipbook/data/repositories/entry_repository.dart';
import 'package:slipbook/data/repositories/file_repository.dart';
import 'package:slipbook/data/repositories/template_repository.dart';
import 'package:slipbook/data/storage/file_store.dart';
import 'package:slipbook/state/templates_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('导出带 manifest 且导入逐项校验通过', () async {
    final temp = await Directory.systemTemp.createTemp('slipbook-verify-');
    final store = FileStore(root: temp);
    final stored = await store.writeBytes(
      'f1_资料.txt',
      Uint8List.fromList([1, 2, 3, 4]),
    );
    final now = DateTime(2026, 12, 26, 10);
    final entry = Entry(
      id: 'r1',
      title: '记录',
      body: '# 正文',
      category: '数学',
      tags: const ['重点'],
      linkedFileIds: const [],
      createdAt: now,
      updatedAt: now,
      history: const [],
    );
    final file = LibraryFile(
      id: 'f1',
      name: '资料',
      category: '数学',
      ext: '.txt',
      size: 4,
      storedName: stored,
      tags: const [],
      note: '',
      createdAt: now,
      updatedAt: now,
    );
    final exporter = DataExporter(
      entries: [entry],
      files: [file],
      categories: const ['数学'],
      templates: [
        EntryTemplate(
          id: 't1',
          name: '模板',
          title: '模板标题',
          body: '模板正文',
          category: '数学',
          tags: const [],
          createdAt: now,
          updatedAt: now,
        ),
      ],
      store: store,
      accountName: '本机',
    );
    final result = await exporter.buildResult();
    expect(result.warnings, isEmpty);
    expect(result.manifest.entryCount, 1);
    expect(result.manifest.recordCount, 1);
    expect(result.manifest.fileCount, 1);
    expect(result.manifest.originalCount, 1);
    expect(result.manifest.templateCount, 1);

    final zip = File('${temp.path}/backup.zip');
    await zip.writeAsBytes(result.bytes);
    final db = await AppDatabase.openInMemory();
    final templates = TemplatesController(SqliteTemplateRepository(db));
    await templates.load();
    final importer = LegacyImporter(
      entries: SqliteEntryRepository(db),
      files: SqliteFileRepository(db),
      store: store,
      database: db,
      templates: templates,
    );
    final inspection = await importer.inspect(zip);
    expect(inspection.hasManifest, isTrue);
    expect(inspection.integrityOk, isTrue);
    expect(inspection.records, 1);
    expect(inspection.files, 1);
    expect(inspection.originals, 1);
    expect(inspection.templates, 1);

    final report = await importer.import(zip);
    expect(report.verified, isTrue);
    expect(report.failed, 0);
    expect(report.records, 1);
    expect(report.files, 1);
    expect(report.templates, 1);
    expect(report.expectedRecords, 1);
    expect(report.expectedFiles, 1);
    expect(report.issues, isEmpty);
    await db.close();
    await temp.delete(recursive: true);
  });

  test('缺少原件的资料会被明确记录为失败项', () async {
    final temp = await Directory.systemTemp.createTemp('slipbook-missing-');
    final store = FileStore(root: temp);
    final now = DateTime(2026, 12, 26, 10);
    final file = LibraryFile(
      id: 'f1',
      name: '丢失的资料.txt',
      category: '',
      ext: '.txt',
      size: 10,
      storedName: 'f1_丢失的资料.txt',
      tags: const [],
      note: '',
      createdAt: now,
      updatedAt: now,
    );
    final result = await DataExporter(
      entries: const [],
      files: [file],
      categories: const [],
      store: store,
      accountName: '本机',
    ).buildResult();
    expect(result.warnings.single, contains('缺少原件'));
    final zip = File('${temp.path}/missing.zip');
    await zip.writeAsBytes(result.bytes);
    final db = await AppDatabase.openInMemory();
    final importer = LegacyImporter(
      entries: SqliteEntryRepository(db),
      files: SqliteFileRepository(db),
      store: store,
      database: db,
    );
    final inspection = await importer.inspect(zip);
    expect(inspection.warnings.any((w) => w.contains('缺少原件')), isTrue);
    final report = await importer.import(zip);
    expect(report.verified, isFalse);
    expect(report.failed, 1);
    expect(report.missingFiles, ['丢失的资料.txt']);
    expect(report.issues.single, contains('缺少原件'));
    await db.close();
    await temp.delete(recursive: true);
  });

  test('manifest 校验和不一致时导入会拒绝', () async {
    final temp = await Directory.systemTemp.createTemp('slipbook-corrupt-');
    final payload = {
      'schema': 1,
      'exportedAt': '2026-12-26T10:00:00.000Z',
      'account': {'name': '本机'},
      'data': {
        'records': [],
        'filesCache': [],
        'categories': [],
        'templates': [],
      },
    };
    final dataBytes = utf8.encode(jsonEncode(payload));
    final manifestBytes = utf8.encode(
      jsonEncode(
        BackupManifest(
          schema: 2,
          exportedAt: '2026-12-26T10:00:00.000Z',
          entryCount: 0,
          recordCount: 0,
          fileCount: 0,
          originalCount: 0,
          categoryCount: 0,
          templateCount: 0,
          dataSha256: 'bad-hash',
          docs: const [],
        ).toJson(),
      ),
    );
    final archive = Archive()
      ..addFile(ArchiveFile('data.json', dataBytes.length, dataBytes))
      ..addFile(
        ArchiveFile('manifest.json', manifestBytes.length, manifestBytes),
      );
    final zip = File('${temp.path}/corrupt.zip');
    await zip.writeAsBytes(ZipEncoder().encode(archive));
    final db = await AppDatabase.openInMemory();
    final importer = LegacyImporter(
      entries: SqliteEntryRepository(db),
      files: SqliteFileRepository(db),
      store: FileStore(root: temp),
      database: db,
    );
    final inspection = await importer.inspect(zip);
    expect(inspection.integrityOk, isFalse);
    expect(inspection.issues.single, contains('校验和'));
    await expectLater(importer.import(zip), throwsFormatException);
    await db.close();
    await temp.delete(recursive: true);
  });

  test('自动备份写出带校验的 ZIP', () async {
    final temp = await Directory.systemTemp.createTemp('slipbook-auto-');
    final backupDir = Directory('${temp.path}/backups');
    final now = DateTime(2026, 12, 26, 10);
    final result = await AutoBackupService.run(
      directory: backupDir,
      entries: [
        Entry(
          id: 'r1',
          title: '自动备份条目',
          body: '正文',
          category: '',
          tags: const [],
          linkedFileIds: const [],
          createdAt: now,
          updatedAt: now,
          history: const [],
        ),
      ],
      files: const [],
      categories: const [],
      templates: const [],
      store: FileStore(root: temp),
      accountName: '本机',
    );
    expect(await File(result.path).exists(), isTrue);
    expect(result.publicPath, isNull);
    expect(result.export.manifest.entryCount, 1);
    expect(result.export.warnings, isEmpty);
    final listed = await AutoBackupService.list(backupDir);
    expect(listed, hasLength(1));
    expect(listed.single.name, result.path.split(Platform.pathSeparator).last);
    expect(listed.single.size, await File(result.path).length());
    await temp.delete(recursive: true);
  });

  test('自动备份成功后只保留最新 1 份，旧的自动清理', () async {
    final temp = await Directory.systemTemp.createTemp('slipbook-auto-keep-');
    final backupDir = Directory('${temp.path}/backups');
    await backupDir.create(recursive: true);
    final older = File('${backupDir.path}/auto-20261220-100000.zip');
    final old = File('${backupDir.path}/auto-20261221-100000.zip');
    await older.writeAsBytes([1, 2, 3]);
    await old.writeAsBytes([4, 5, 6]);
    final now = DateTime(2026, 12, 26, 10);
    final result = await AutoBackupService.run(
      directory: backupDir,
      entries: [
        Entry(
          id: 'r-keep-1',
          title: '保留一份测试',
          body: '正文',
          category: '',
          tags: const [],
          linkedFileIds: const [],
          createdAt: now,
          updatedAt: now,
          history: const [],
        ),
      ],
      files: const [],
      categories: const [],
      templates: const [],
      store: FileStore(root: temp),
      accountName: '本机',
      keepCount: AutoBackupService.keepCountFor(24),
    );
    final listed = await AutoBackupService.list(backupDir);
    expect(listed, hasLength(1));
    expect(listed.single.name, result.path.split(Platform.pathSeparator).last);
    expect(await older.exists(), isFalse);
    expect(await old.exists(), isFalse);
    expect(await File(result.path).exists(), isTrue);
    await temp.delete(recursive: true);
  });
}
