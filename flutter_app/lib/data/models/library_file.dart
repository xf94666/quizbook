import 'dart:convert';

class LibraryFile {
  const LibraryFile({
    required this.id,
    required this.name,
    required this.category,
    required this.ext,
    required this.size,
    required this.storedName,
    required this.tags,
    required this.note,
    required this.createdAt,
    required this.updatedAt,
    this.trashedAt,
  });

  final String id;
  final String name;
  final String category;
  final String ext;
  final int size;
  final String storedName;
  final List<String> tags;
  final String note;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? trashedAt;

  String get displayName => name.trim().isEmpty ? '未命名资料' : name.trim();

  String get typeLabel {
    final value = ext.toLowerCase();
    if (value == '.pdf') return 'PDF';
    if (value == '.doc' || value == '.docx') return 'DOC';
    if (const ['.png', '.jpg', '.jpeg', '.webp', '.gif'].contains(value)) {
      return 'IMG';
    }
    if (value == '.md' || value == '.txt') return 'TXT';
    return value.replaceFirst('.', '').toUpperCase().isEmpty
        ? 'FILE'
        : value.replaceFirst('.', '').toUpperCase();
  }

  LibraryFile copyWith({
    String? name,
    String? category,
    List<String>? tags,
    String? note,
    DateTime? updatedAt,
    Object? trashedAt = _unset,
  }) {
    return LibraryFile(
      id: id,
      name: name ?? this.name,
      category: category ?? this.category,
      ext: ext,
      size: size,
      storedName: storedName,
      tags: tags ?? this.tags,
      note: note ?? this.note,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      trashedAt: identical(trashedAt, _unset)
          ? this.trashedAt
          : trashedAt as DateTime?,
    );
  }

  Map<String, Object?> toDbMap() => {
    'id': id,
    'name': name,
    'category': category,
    'ext': ext,
    'size': size,
    'stored_name': storedName,
    'tags': jsonEncode(tags),
    'note': note,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
    'trashed_at': trashedAt?.toIso8601String(),
  };

  factory LibraryFile.fromDbMap(Map<String, Object?> map) {
    final tags = <String>[];
    final rawTags = map['tags'];
    if (rawTags is String && rawTags.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawTags);
        if (decoded is List) tags.addAll(decoded.map((e) => '$e'));
      } catch (_) {}
    }
    return LibraryFile(
      id: '${map['id'] ?? ''}',
      name: '${map['name'] ?? ''}',
      category: '${map['category'] ?? ''}',
      ext: '${map['ext'] ?? ''}',
      size: (map['size'] as num?)?.toInt() ?? 0,
      storedName: '${map['stored_name'] ?? ''}',
      tags: tags,
      note: '${map['note'] ?? ''}',
      createdAt:
          DateTime.tryParse('${map['created_at'] ?? ''}') ?? DateTime.now(),
      updatedAt:
          DateTime.tryParse('${map['updated_at'] ?? ''}') ?? DateTime.now(),
      trashedAt: DateTime.tryParse('${map['trashed_at'] ?? ''}'),
    );
  }

  static const Object _unset = Object();
}
