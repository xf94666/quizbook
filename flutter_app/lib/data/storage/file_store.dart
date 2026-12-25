import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 资料原件存放在应用支持目录，数据库只保存 storedName。
class FileStore {
  FileStore({this.root});

  static final FileStore instance = FileStore();

  final Directory? root;

  Future<Directory> directory() async {
    final support = root ?? await getApplicationSupportDirectory();
    final dir = Directory(p.join(support.path, 'library'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> fileFor(String storedName) async {
    final dir = await directory();
    return File(p.join(dir.path, _safeName(storedName)));
  }

  Future<String> writeBytes(String storedName, List<int> bytes) async {
    final name = _safeName(storedName);
    final file = await fileFor(name);
    await file.writeAsBytes(bytes, flush: true);
    return name;
  }

  Future<String> copyIn(String sourcePath, {required String id}) async {
    final source = File(sourcePath);
    final base = p
        .basename(sourcePath)
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final name = _safeName('${id}_$base');
    final target = await fileFor(name);
    if (await target.exists()) {
      await target.delete();
    }
    await source.copy(target.path);
    return name;
  }

  Future<void> delete(String storedName) async {
    if (storedName.trim().isEmpty) return;
    final file = await fileFor(storedName);
    if (await file.exists()) await file.delete();
  }

  String _safeName(String value) {
    final name = value.replaceAll(RegExp(r'[\\/:*?"<>|\r\n]'), '_').trim();
    return name.isEmpty ? 'file' : name;
  }
}
