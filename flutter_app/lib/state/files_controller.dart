import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../data/models/library_file.dart';
import '../data/repositories/file_repository.dart';
import '../data/storage/file_store.dart';

class FilesController extends ChangeNotifier {
  FilesController(this._repository, {FileStore? store})
    : _store = store ?? FileStore.instance;

  FilesController.empty()
    : _repository = _EmptyFileRepository(),
      _store = FileStore.instance;

  final FileRepository _repository;
  final FileStore _store;

  List<LibraryFile> _files = const [];
  bool _loading = true;
  String? _error;

  List<LibraryFile> get files => List.unmodifiable(_files);
  bool get loading => _loading;
  String? get error => _error;

  Future<void> load() async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _files = await _repository.listFiles();
    } catch (error) {
      _error = '$error';
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<List<LibraryFile>> importPaths(
    List<String> paths, {
    String category = '',
  }) async {
    final imported = <LibraryFile>[];
    for (final path in paths) {
      try {
        final source = File(path);
        if (!await source.exists()) continue;
        final id = const Uuid().v4();
        final storedName = await _store.copyIn(path, id: id);
        final name = p.basenameWithoutExtension(path);
        final now = DateTime.now();
        final file = LibraryFile(
          id: id,
          name: name,
          category: category,
          ext: p.extension(path).toLowerCase(),
          size: await source.length(),
          storedName: storedName,
          tags: const [],
          note: '',
          createdAt: now,
          updatedAt: now,
        );
        await _repository.saveFile(file);
        imported.add(file);
      } catch (_) {}
    }
    await load();
    return imported;
  }

  Future<void> delete(LibraryFile file) async {
    await _repository.deleteFile(file.id);
    await _store.delete(file.storedName);
    await load();
  }

  Future<void> open(LibraryFile file) async {
    final path = await _store.fileFor(file.storedName);
    if (!await path.exists()) {
      throw Exception('原件不存在，可能已被清理');
    }
    final result = await OpenFilex.open(path.path);
    if (result.type != ResultType.done) {
      throw Exception(result.message.isEmpty ? '没有能打开这种文件的应用' : result.message);
    }
  }

  /// 按资料 id 找到本机原件，供 Markdown 的 `shijian-file://` 图片引用使用。
  Future<File?> localFile(String id) async {
    LibraryFile? match;
    for (final file in _files) {
      if (file.id == id) {
        match = file;
        break;
      }
    }
    if (match == null) {
      try {
        match = await _repository.getFile(id);
      } catch (_) {
        return null;
      }
    }
    if (match == null) return null;
    try {
      final path = await _store.fileFor(match.storedName);
      return await path.exists() ? path : null;
    } catch (_) {
      return null;
    }
  }

  int get totalSize => _files.fold(0, (sum, file) => sum + file.size);
}

class _EmptyFileRepository implements FileRepository {
  @override
  Future<void> deleteFile(String id) async {}

  @override
  Future<LibraryFile?> getFile(String id) async => null;

  @override
  Future<List<LibraryFile>> listFiles() async => const [];

  @override
  Future<void> saveFile(LibraryFile file) async {}
}
