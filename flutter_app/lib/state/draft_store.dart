import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class DraftData {
  const DraftData({
    required this.title,
    required this.body,
    required this.category,
    required this.tags,
    required this.savedAt,
  });

  final String title;
  final String body;
  final String category;
  final List<String> tags;
  final DateTime savedAt;

  Map<String, dynamic> toJson() => {
    'title': title,
    'body': body,
    'category': category,
    'tags': tags,
    'saved_at': savedAt.toIso8601String(),
  };

  factory DraftData.fromJson(Map<String, dynamic> json) => DraftData(
    title: '${json['title'] ?? ''}',
    body: '${json['body'] ?? ''}',
    category: '${json['category'] ?? ''}',
    tags: (json['tags'] as List?)?.map((e) => '$e').toList() ?? const [],
    savedAt: DateTime.tryParse('${json['saved_at'] ?? ''}') ?? DateTime.now(),
  );
}

class DraftStore {
  DraftStore(this._prefs);

  static const String _prefix = 'draft:';
  static const Duration _maxAge = Duration(days: 7);

  final SharedPreferences _prefs;

  String _key(String id) => '$_prefix$id';

  Future<DraftData?> read(String id) async {
    final raw = _prefs.getString(_key(id));
    if (raw == null || raw.isEmpty) return null;
    try {
      final draft = DraftData.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
      if (DateTime.now().difference(draft.savedAt) > _maxAge) {
        await clear(id);
        return null;
      }
      return draft;
    } catch (_) {
      await clear(id);
      return null;
    }
  }

  Future<void> write(String id, DraftData draft) async {
    await _prefs.setString(_key(id), jsonEncode(draft.toJson()));
  }

  Future<void> clear(String id) async {
    await _prefs.remove(_key(id));
  }
}
