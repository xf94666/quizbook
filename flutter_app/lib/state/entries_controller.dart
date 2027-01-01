import 'package:flutter/foundation.dart';

import '../data/models/entry.dart';
import '../data/repositories/entry_repository.dart';

class EntryFilter {
  const EntryFilter({
    this.query = '',
    this.categories = const <String>{},
    this.tags = const <String>{},
  });

  final String query;
  final Set<String> categories;
  final Set<String> tags;

  bool get isActive =>
      query.trim().isNotEmpty || categories.isNotEmpty || tags.isNotEmpty;

  EntryFilter copyWith({
    String? query,
    Set<String>? categories,
    Set<String>? tags,
  }) {
    return EntryFilter(
      query: query ?? this.query,
      categories: categories ?? this.categories,
      tags: tags ?? this.tags,
    );
  }
}

/// 按筛选条件过滤条目：主页与条目选择页（分享、插入文档）共用。
List<Entry> filterEntries(List<Entry> entries, EntryFilter filter) {
  final query = filter.query.trim().toLowerCase();
  return entries
      .where((entry) {
        if (filter.categories.isNotEmpty &&
            !filter.categories.contains(entry.category)) {
          return false;
        }
        if (filter.tags.isNotEmpty && !filter.tags.every(entry.tags.contains)) {
          return false;
        }
        if (query.isNotEmpty) {
          final haystack = [
            entry.title,
            entry.body,
            entry.category,
            ...entry.tags,
          ].join(' ').toLowerCase();
          if (!haystack.contains(query)) return false;
        }
        return true;
      })
      .toList(growable: false);
}

class EntriesController extends ChangeNotifier {
  EntriesController(this._repository);

  final EntryRepository _repository;

  List<Entry> _entries = const [];
  List<Entry> _trash = const [];
  List<String> _categories = const [];
  List<String> _tags = const [];
  EntryFilter _filter = const EntryFilter();
  bool _loading = true;
  String? _error;

  List<Entry> get all => List.unmodifiable(_entries);
  List<Entry> get trash => List.unmodifiable(_trash);
  List<String> get categories => List.unmodifiable(_categories);
  List<String> get tags => List.unmodifiable(_tags);
  EntryFilter get filter => _filter;
  bool get loading => _loading;
  String? get error => _error;

  /// 快捷筛选优先展示最近有改动的分类，其余按名称排在后面。
  List<String> get quickCategories {
    final lastUsed = <String, DateTime>{};
    for (final entry in _entries) {
      final category = entry.category.trim();
      if (category.isEmpty) continue;
      final previous = lastUsed[category];
      if (previous == null || entry.updatedAt.isAfter(previous)) {
        lastUsed[category] = entry.updatedAt;
      }
    }
    final sorted = [..._categories];
    sorted.sort((a, b) {
      final left = lastUsed[a];
      final right = lastUsed[b];
      if (left != null && right != null && left != right) {
        return right.compareTo(left);
      }
      if (left != null) return -1;
      if (right != null) return 1;
      return a.toLowerCase().compareTo(b.toLowerCase());
    });
    return sorted;
  }

  List<Entry> get visible => filterEntries(_entries, _filter);

  Future<void> load() async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      await _repository.purgeExpiredTrash();
      _entries = await _repository.listEntries();
      _trash = await _repository.listTrash();
      _categories = await _repository.listCategories();
      _tags = await _repository.listTags();
    } catch (error) {
      _error = '$error';
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> saveEntry(Entry entry) async {
    await _repository.saveEntry(entry);
    await load();
  }

  Future<void> deleteEntry(String id) async {
    await _repository.deleteEntry(id);
    await load();
  }

  Future<void> trashEntry(String id) async {
    await _repository.trashEntry(id);
    await load();
  }

  Future<void> restoreEntry(String id) async {
    await _repository.restoreEntry(id);
    await load();
  }

  Future<void> purgeEntry(String id) async {
    await _repository.deleteEntry(id);
    await load();
  }

  Future<void> togglePinned(Entry entry) async {
    await _repository.saveEntry(entry.copyWith(pinned: !entry.pinned));
    await load();
  }

  Future<bool> createCategory(String name) async {
    final value = name.trim();
    if (value.isEmpty) return false;
    if (_categories.any(
      (category) => category.toLowerCase() == value.toLowerCase(),
    )) {
      return false;
    }
    await _repository.saveCategory(value);
    await load();
    return true;
  }

  Future<bool> renameCategory(String from, String to) async {
    final target = to.trim();
    if (target.isEmpty) return false;
    if (_categories.any(
      (category) =>
          category != from && category.toLowerCase() == target.toLowerCase(),
    )) {
      return false;
    }
    await _repository.renameCategory(from, target);
    await load();
    return true;
  }

  Future<void> deleteCategory(String name) async {
    await _repository.deleteCategory(name);
    await load();
  }

  Future<bool> createTag(String name) async {
    final value = name.trim();
    if (value.isEmpty) return false;
    if (_tags.any((tag) => tag.toLowerCase() == value.toLowerCase())) {
      return false;
    }
    await _repository.saveTag(value);
    await load();
    return true;
  }

  Future<bool> renameTag(String from, String to) async {
    final target = to.trim();
    if (target.isEmpty) return false;
    if (_tags.any(
      (tag) => tag != from && tag.toLowerCase() == target.toLowerCase(),
    )) {
      return false;
    }
    await _repository.renameTag(from, target);
    await load();
    return true;
  }

  Future<void> deleteTag(String name) async {
    await _repository.deleteTag(name);
    await load();
  }

  void setQuery(String value) {
    if (_filter.query == value) return;
    _filter = _filter.copyWith(query: value);
    notifyListeners();
  }

  /// 整体替换筛选条件（主页筛选条/筛选面板共用同一条路径）。
  void setFilter(EntryFilter value) {
    _filter = value;
    notifyListeners();
  }

  void toggleCategory(String value) {
    final next = Set<String>.from(_filter.categories);
    if (!next.add(value)) next.remove(value);
    _filter = _filter.copyWith(categories: next);
    notifyListeners();
  }

  void toggleTag(String value) {
    final next = Set<String>.from(_filter.tags);
    if (!next.add(value)) next.remove(value);
    _filter = _filter.copyWith(tags: next);
    notifyListeners();
  }

  void clearFilters() {
    _filter = const EntryFilter();
    notifyListeners();
  }

  void clearQuery() {
    _filter = _filter.copyWith(query: '');
    notifyListeners();
  }

  int get categoryCount => _categories.length;

  int get tagCount => _tags.length;
}
