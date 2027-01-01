import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:slipbook/data/models/library_file.dart';
import 'package:slipbook/data/repositories/file_repository.dart';
import 'package:slipbook/data/storage/file_store.dart';
import 'package:slipbook/state/files_controller.dart';

class _MemoryFileRepository implements FileRepository {
  final Map<String, LibraryFile> files = {};

  @override
  Future<void> deleteFile(String id) async {
    files.remove(id);
  }

  @override
  Future<LibraryFile?> getFile(String id) async => files[id];

  @override
  Future<List<LibraryFile>> listFiles() async => files.values.toList();

  @override
  Future<void> saveFile(LibraryFile file) async {
    files[file.id] = file;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('资料控制器按 id 找到本机原件，缺失时返回 null', () async {
    final temp = await Directory.systemTemp.createTemp('slipbook-files-');
    addTearDown(() => temp.delete(recursive: true));
    final repository = _MemoryFileRepository();
    final store = FileStore(root: temp);
    final now = DateTime(2026, 12, 26, 8);
    final storedName = await store.writeBytes('f1_图片.png', [1, 2, 3]);
    await repository.saveFile(
      LibraryFile(
        id: 'f1',
        name: '图片',
        category: '',
        ext: '.png',
        size: 3,
        storedName: storedName,
        tags: const [],
        note: '',
        createdAt: now,
        updatedAt: now,
      ),
    );
    await repository.saveFile(
      LibraryFile(
        id: 'f2',
        name: '丢失原件',
        category: '',
        ext: '.txt',
        size: 1,
        storedName: 'f2_缺失.txt',
        tags: const [],
        note: '',
        createdAt: now,
        updatedAt: now,
      ),
    );
    final controller = FilesController(repository, store: store);
    addTearDown(controller.dispose);
    await controller.load();

    final file = await controller.localFile('f1');
    expect(file, isNotNull);
    expect(await file!.readAsBytes(), [1, 2, 3]);
    expect(await controller.localFile('f2'), isNull);
    expect(await controller.localFile('missing'), isNull);
  });
}
