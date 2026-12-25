import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class InboxItem {
  const InboxItem({
    required this.path,
    required this.name,
    required this.size,
    required this.receivedAt,
  });

  final String path;
  final String name;
  final int size;
  final DateTime receivedAt;

  File get file => File(path);
}

/// 分享或局域网接收到的文件先放这里，用户确认后才真正进入资料库。
class InboxController extends ChangeNotifier {
  InboxController({Directory? root}) : _rootOverride = root;

  InboxController.empty() : _rootOverride = null, _disabled = true;

  final Directory? _rootOverride;
  bool _disabled = false;
  List<InboxItem> _items = const [];
  bool _loading = false;

  List<InboxItem> get items => List.unmodifiable(_items);
  int get count => _items.length;
  bool get loading => _loading;

  Future<Directory> directory() async {
    final base = _rootOverride ?? await getApplicationSupportDirectory();
    final dir = Directory(p.join(base.path, 'shared'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<void> load() async {
    if (_disabled) return;
    _loading = true;
    notifyListeners();
    try {
      final dir = await directory();
      final items = <InboxItem>[];
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        if (name.startsWith('.')) continue;
        final stat = await entity.stat();
        items.add(
          InboxItem(
            path: entity.path,
            name: _displayName(name),
            size: stat.size,
            receivedAt: stat.modified,
          ),
        );
      }
      items.sort((a, b) => b.receivedAt.compareTo(a.receivedAt));
      _items = items;
    } catch (_) {
      _items = const [];
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<InboxItem?> addBytes(
    String name,
    List<int> bytes, {
    String source = 'share',
  }) async {
    if (_disabled) return null;
    try {
      final dir = await directory();
      final safe = _safeName(name);
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final file = File(p.join(dir.path, '${stamp}_$safe'));
      await file.writeAsBytes(Uint8List.fromList(bytes), flush: true);
      await load();
      return _items.firstWhere(
        (item) => item.path == file.path,
        orElse: () => InboxItem(
          path: file.path,
          name: _displayName(p.basename(file.path)),
          size: bytes.length,
          receivedAt: DateTime.now(),
        ),
      );
    } catch (_) {
      return null;
    }
  }

  Future<InboxItem?> addFile(File source, {String? name}) async {
    if (_disabled) return null;
    try {
      final dir = await directory();
      final base = _safeName(name ?? p.basename(source.path));
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final target = File(p.join(dir.path, '${stamp}_$base'));
      await source.copy(target.path);
      await load();
      final size = await target.length();
      return _items.firstWhere(
        (item) => item.path == target.path,
        orElse: () => InboxItem(
          path: target.path,
          name: _displayName(p.basename(target.path)),
          size: size,
          receivedAt: DateTime.now(),
        ),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> remove(InboxItem item) async {
    if (_disabled) return;
    try {
      final file = File(item.path);
      if (await file.exists()) await file.delete();
      _items = _items.where((entry) => entry.path != item.path).toList();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> removePaths(Iterable<String> paths) async {
    if (_disabled) return;
    final set = paths.toSet();
    for (final path in set) {
      try {
        final file = File(path);
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
    _items = _items.where((item) => !set.contains(item.path)).toList();
    notifyListeners();
  }

  Future<void> clear() async {
    if (_disabled) return;
    for (final item in List<InboxItem>.from(_items)) {
      await remove(item);
    }
  }

  String _displayName(String fileName) {
    final stripped = fileName.replaceFirst(RegExp(r'^\d{10,}_'), '');
    return stripped.isEmpty ? fileName : stripped;
  }

  String _safeName(String value) {
    final name = value.replaceAll(RegExp(r'[\\/:*?"<>|\r\n]'), '_').trim();
    return name.isEmpty ? 'shared' : name;
  }
}
