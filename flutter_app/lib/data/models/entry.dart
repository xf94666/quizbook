import 'dart:convert';

import '../../core/utils/formatters.dart';

class EntryHistory {
  const EntryHistory({
    required this.at,
    required this.delta,
    required this.size,
    this.first = false,
  });

  final DateTime at;
  final int delta;
  final int size;
  final bool first;

  Map<String, dynamic> toJson() => {
    'at': at.toIso8601String(),
    'delta': delta,
    'size': size,
    'first': first,
  };

  factory EntryHistory.fromJson(Map<String, dynamic> json) => EntryHistory(
    at: DateTime.tryParse('${json['at'] ?? ''}') ?? DateTime.now(),
    delta: (json['delta'] as num?)?.toInt() ?? 0,
    size: (json['size'] as num?)?.toInt() ?? 0,
    first: json['first'] == true,
  );
}

class Entry {
  const Entry({
    required this.id,
    required this.title,
    required this.body,
    required this.category,
    required this.tags,
    required this.linkedFileIds,
    required this.createdAt,
    required this.updatedAt,
    required this.history,
    this.pinned = false,
    this.trashedAt,
  });

  static const Object _unset = Object();

  final String id;
  final String title;
  final String body;
  final String category;
  final List<String> tags;
  final List<String> linkedFileIds;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<EntryHistory> history;
  final bool pinned;
  final DateTime? trashedAt;

  String get displayTitle => title.trim().isEmpty ? '无标题' : title.trim();

  String get snippet => snippetOf(body);

  Entry copyWith({
    String? id,
    String? title,
    String? body,
    String? category,
    List<String>? tags,
    List<String>? linkedFileIds,
    DateTime? createdAt,
    DateTime? updatedAt,
    List<EntryHistory>? history,
    bool? pinned,
    Object? trashedAt = _unset,
  }) {
    return Entry(
      id: id ?? this.id,
      title: title ?? this.title,
      body: body ?? this.body,
      category: category ?? this.category,
      tags: tags ?? this.tags,
      linkedFileIds: linkedFileIds ?? this.linkedFileIds,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      history: history ?? this.history,
      pinned: pinned ?? this.pinned,
      trashedAt: identical(trashedAt, _unset)
          ? this.trashedAt
          : trashedAt as DateTime?,
    );
  }

  Map<String, Object?> toDbMap() => {
    'id': id,
    'title': title,
    'body': body,
    'category': category,
    'tags': jsonEncode(tags),
    'linked_file_ids': jsonEncode(linkedFileIds),
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
    'history': jsonEncode(history.map((h) => h.toJson()).toList()),
    'pinned': pinned ? 1 : 0,
    'trashed_at': trashedAt?.toIso8601String(),
  };

  factory Entry.fromDbMap(Map<String, Object?> map) {
    List<String> readList(Object? raw) {
      if (raw is! String || raw.isEmpty) return const [];
      try {
        final value = jsonDecode(raw);
        if (value is List) return value.map((e) => '$e').toList();
      } catch (_) {}
      return const [];
    }

    final history = <EntryHistory>[];
    final rawHistory = map['history'];
    if (rawHistory is String && rawHistory.isNotEmpty) {
      try {
        final value = jsonDecode(rawHistory);
        if (value is List) {
          for (final item in value) {
            if (item is Map) {
              history.add(
                EntryHistory.fromJson(Map<String, dynamic>.from(item)),
              );
            }
          }
        }
      } catch (_) {}
    }

    return Entry(
      id: '${map['id'] ?? ''}',
      title: '${map['title'] ?? ''}',
      body: '${map['body'] ?? ''}',
      category: '${map['category'] ?? ''}',
      tags: readList(map['tags']),
      linkedFileIds: readList(map['linked_file_ids']),
      createdAt:
          DateTime.tryParse('${map['created_at'] ?? ''}') ?? DateTime.now(),
      updatedAt:
          DateTime.tryParse('${map['updated_at'] ?? ''}') ?? DateTime.now(),
      history: history,
      pinned: (map['pinned'] as num?)?.toInt() == 1,
      trashedAt: DateTime.tryParse('${map['trashed_at'] ?? ''}'),
    );
  }

  EntryHistory? get lastHistory => history.isEmpty ? null : history.last;

  static String dateKeyOf(Entry entry) => dateKey(entry.updatedAt);
}
