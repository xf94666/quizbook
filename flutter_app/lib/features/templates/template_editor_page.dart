import 'package:material_ui/material_ui.dart';

import '../../app_scope.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/entry_template.dart';
import '../taxonomy/taxonomy_pickers.dart';

class TemplateEditorPage extends StatefulWidget {
  const TemplateEditorPage({super.key, this.template});

  final EntryTemplate? template;

  @override
  State<TemplateEditorPage> createState() => _TemplateEditorPageState();
}

class _TemplateEditorPageState extends State<TemplateEditorPage> {
  late final TextEditingController _nameController;
  late final TextEditingController _titleController;
  late final TextEditingController _bodyController;
  late String _category;
  late List<String> _tags;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final template = widget.template;
    _nameController = TextEditingController(text: template?.name ?? '');
    _titleController = TextEditingController(text: template?.title ?? '');
    _bodyController = TextEditingController(text: template?.body ?? '');
    _category = template?.category ?? '';
    _tags = [...?template?.tags];
  }

  @override
  void dispose() {
    _nameController.dispose();
    _titleController.dispose();
    _bodyController.dispose();
    super.dispose();
  }

  Future<void> _pickCategory() async {
    final selected = await showCategoryPicker(context, selected: _category);
    if (selected == null || !mounted) return;
    setState(() => _category = selected);
  }

  Future<void> _pickTags() async {
    final result = await showTagPicker(context, selected: _tags.toSet());
    if (result == null || !mounted) return;
    setState(() => _tags = result.toList()..sort());
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _nameController.text.trim();
    final title = _titleController.text.trim();
    final body = _bodyController.text;
    if (name.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('先填模板名称')));
      return;
    }
    if (title.isEmpty && body.trim().isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('标题和正文至少写一样')));
      return;
    }
    setState(() => _saving = true);
    final templates = AppScope.of(context).session.templates;
    final existing = widget.template;
    if (existing == null) {
      await templates.create(
        name: name,
        title: title,
        body: body,
        category: _category,
        tags: _tags,
      );
    } else {
      await templates.save(
        existing.copyWith(
          name: name,
          title: title,
          body: body,
          category: _category,
          tags: [..._tags]..sort(),
          updatedAt: DateTime.now(),
        ),
      );
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.paper,
      appBar: AppBar(
        leading: IconButton(
          tooltip: '返回',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back),
        ),
        title: Text(widget.template == null ? '新建模板' : '编辑模板'),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: Text(
              '保存',
              style: TextStyle(
                color: _saving ? AppColors.muted : AppColors.accentDeep,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Column(
                children: [
                  TextField(
                    controller: _nameController,
                    maxLength: 20,
                    autofocus: widget.template == null,
                    decoration: const InputDecoration(
                      hintText: '模板名称',
                      counterText: '',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _titleController,
                    maxLength: 80,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                    decoration: const InputDecoration(
                      hintText: '默认标题',
                      counterText: '',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _TemplateMetaPill(
                        icon: Icons.folder_outlined,
                        label: _category.isEmpty ? '分类' : _category,
                        onTap: _pickCategory,
                      ),
                      _TemplateMetaPill(
                        icon: Icons.local_offer_outlined,
                        label: _tags.isEmpty ? '标签' : '标签 ${_tags.length}',
                        onTap: _pickTags,
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  const Divider(height: 1),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                child: TextField(
                  controller: _bodyController,
                  expands: true,
                  maxLines: null,
                  minLines: null,
                  textAlignVertical: TextAlignVertical.top,
                  style: const TextStyle(
                    fontSize: 16,
                    height: 1.75,
                    color: AppColors.ink,
                  ),
                  decoration: const InputDecoration(
                    hintText: '模板正文（Markdown）',
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TemplateMetaPill extends StatelessWidget {
  const _TemplateMetaPill({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.card,
      shape: const StadiumBorder(side: BorderSide(color: AppColors.line)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: AppColors.accent),
              const SizedBox(width: 5),
              Text(
                label,
                style: const TextStyle(fontSize: 12, color: AppColors.ink2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
