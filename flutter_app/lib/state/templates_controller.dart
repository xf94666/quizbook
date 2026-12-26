import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../data/models/entry_template.dart';
import '../data/repositories/template_repository.dart';

class TemplatesController extends ChangeNotifier {
  TemplatesController(this._repository);

  TemplatesController.empty() : _repository = null;

  final TemplateRepository? _repository;
  List<EntryTemplate> _templates = const [];
  bool _loading = true;

  List<EntryTemplate> get templates => List.unmodifiable(_templates);
  bool get loading => _loading;
  int get count => _templates.length;

  Future<void> load() async {
    final repository = _repository;
    if (repository == null) {
      _loading = false;
      notifyListeners();
      return;
    }
    _loading = true;
    notifyListeners();
    try {
      _templates = await repository.listTemplates();
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<EntryTemplate> create({
    required String name,
    required String title,
    required String body,
    required String category,
    required List<String> tags,
  }) async {
    final now = DateTime.now();
    final template = EntryTemplate(
      id: const Uuid().v4(),
      name: name.trim(),
      title: title,
      body: body,
      category: category.trim(),
      tags: [...tags]..sort(),
      createdAt: now,
      updatedAt: now,
    );
    await save(template);
    return template;
  }

  Future<void> save(EntryTemplate template) async {
    final repository = _repository;
    if (repository == null) return;
    await repository.saveTemplate(template);
    await load();
  }

  Future<void> delete(String id) async {
    final repository = _repository;
    if (repository == null) return;
    await repository.deleteTemplate(id);
    await load();
  }
}
