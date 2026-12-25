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

  List<Entry> get visible {
    final query = _filter.query.trim().toLowerCase();
    return _entries
        .where((entry) {
          if (_filter.categories.isNotEmpty &&
              !_filter.categories.contains(entry.category)) {
            return false;
          }
          if (_filter.tags.isNotEmpty &&
              !_filter.tags.every(entry.tags.contains)) {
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

  Future<void> renameCategory(String from, String to) async {
    await _repository.renameCategory(from, to);
    await load();
  }

  Future<void> deleteCategory(String name) async {
    await _repository.deleteCategory(name);
    await load();
  }

  void setQuery(String value) {
    if (_filter.query == value) return;
    _filter = _filter.copyWith(query: value);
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
