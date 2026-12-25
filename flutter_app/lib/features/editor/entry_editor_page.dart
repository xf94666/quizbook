import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../app_scope.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/entry.dart';
import '../../state/draft_store.dart';
import '../../widgets/markdown_view.dart';
import 'markdown_toolbar.dart';

class EntryEditorPage extends StatefulWidget {
  const EntryEditorPage({super.key, this.entry});

  final Entry? entry;

  @override
  State<EntryEditorPage> createState() => _EntryEditorPageState();
}

class _EntryEditorPageState extends State<EntryEditorPage> {
  late final TextEditingController _titleController;
  late final TextEditingController _bodyController;
  late final FocusNode _bodyFocus;
  late String _category;
  late List<String> _tags;

  bool _preview = false;
  bool _moreTools = false;
  bool _dirty = false;
  bool _saving = false;
  bool _draftRestored = false;
  bool _draftReady = false;
  bool _leaving = false;
  Timer? _draftTimer;

  String get _draftKey => 'entry:${widget.entry?.id ?? 'new'}';

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.entry?.title ?? '');
    _bodyController = TextEditingController(text: widget.entry?.body ?? '');
    _bodyFocus = FocusNode();
    _category = widget.entry?.category ?? '';
    _tags = [...?widget.entry?.tags];
    _titleController.addListener(_onTitleChanged);
    _bodyController.addListener(_onBodyChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _restoreDraft());
  }

  @override
  void dispose() {
    _draftTimer?.cancel();
    _titleController
      ..removeListener(_onTitleChanged)
      ..dispose();
    _bodyController
      ..removeListener(_onBodyChanged)
      ..dispose();
    _bodyFocus.dispose();
    super.dispose();
  }

  void _onTitleChanged() {
    if (!_dirty) setState(() => _dirty = true);
    _scheduleDraft();
  }

  void _onBodyChanged() {
    if (!_dirty && mounted) setState(() => _dirty = true);
    _scheduleDraft();
  }

  Future<void> _restoreDraft() async {
    final scope = AppScope.of(context);
    final draft = await scope.drafts.read(_draftKey);
    if (!mounted) return;
    if (draft != null) {
      final same =
          draft.title == _titleController.text &&
          draft.body == _bodyController.text &&
          draft.category == _category &&
          _sameTags(draft.tags, _tags);
      if (!same) {
        _titleController.text = draft.title;
        _bodyController.text = draft.body;
        setState(() {
          _category = draft.category;
          _tags = [...draft.tags];
          _draftRestored = true;
          _dirty = true;
        });
      }
    }
    _draftReady = true;
  }

  bool _sameTags(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    final left = [...a]..sort();
    final right = [...b]..sort();
    for (var i = 0; i < left.length; i++) {
      if (left[i] != right[i]) return false;
    }
    return true;
  }

  void _scheduleDraft() {
    if (!_draftReady || _saving) return;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 700), _writeDraft);
  }

  Future<void> _writeDraft() async {
    if (!mounted || _saving) return;
    await AppScope.of(context).drafts.write(
      _draftKey,
      DraftData(
        title: _titleController.text,
        body: _bodyController.text,
        category: _category,
        tags: _tags,
        savedAt: DateTime.now(),
      ),
    );
  }

  Future<void> _clearDraft() async {
    await AppScope.of(context).drafts.clear(_draftKey);
  }

  Future<void> _resetDraft() async {
    _titleController.text = widget.entry?.title ?? '';
    _bodyController.text = widget.entry?.body ?? '';
    setState(() {
      _category = widget.entry?.category ?? '';
      _tags = [...?widget.entry?.tags];
      _draftRestored = false;
      _dirty = false;
    });
    await _clearDraft();
  }

  Future<void> _save() async {
    if (_saving) return;
    final title = _titleController.text.trim();
    final body = _bodyController.text;
    if (title.isEmpty && body.trim().isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('标题和正文至少写一样')));
      return;
    }
    setState(() => _saving = true);
    final scope = AppScope.of(context);
    final now = DateTime.now();
    final base = widget.entry;
    final history = [...?base?.history];
    if (base == null) {
      history.add(
        EntryHistory(
          at: now,
          delta: body.length,
          size: body.length,
          first: true,
        ),
      );
    } else {
      history.add(
        EntryHistory(
          at: now,
          delta: body.length - base.body.length,
          size: body.length,
        ),
      );
    }
    if (history.length > 60) {
      history.removeRange(0, history.length - 60);
    }
    final entry = Entry(
      id: base?.id ?? const Uuid().v4(),
      title: title,
      body: body,
      category: _category,
      tags: [..._tags]..sort(),
      linkedFileIds: base?.linkedFileIds ?? const [],
      kind: base?.kind ?? EntryKind.note,
      createdAt: base?.createdAt ?? now,
      updatedAt: now,
      history: history,
    );
    try {
      await scope.entries.saveEntry(entry);
      await _clearDraft();
      if (mounted) {
        setState(() {
          _dirty = false;
          _leaving = true;
        });
        Navigator.of(context).pop();
      }
    } catch (error) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('保存失败：$error')));
      }
    }
  }

  Future<void> _confirmExit() async {
    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('还没保存'),
        content: const Text('要保存这次的修改吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop('cancel'),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop('discard'),
            child: const Text('丢弃'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop('save'),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (!mounted || action == null || action == 'cancel') return;
    if (action == 'discard') {
      await _clearDraft();
      if (mounted) {
        setState(() {
          _dirty = false;
          _leaving = true;
        });
        Navigator.of(context).pop();
      }
      return;
    }
    await _save();
  }

  Future<void> _pickCategory() async {
    final controller = AppScope.of(context).entries;
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '分类',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: SingleChildScrollView(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _EditorPill(
                          label: '未分类',
                          selected: _category.isEmpty,
                          onTap: () => Navigator.of(sheetContext).pop(''),
                        ),
                        ...controller.categories.map(
                          (category) => _EditorPill(
                            label: category,
                            selected: _category == category,
                            onTap: () =>
                                Navigator.of(sheetContext).pop(category),
                          ),
                        ),
                        _EditorPill(
                          label: '＋ 新建分类',
                          selected: false,
                          onTap: () async {
                            final name = await _askText(
                              title: '新建分类',
                              hint: '分类名称',
                            );
                            if (name != null &&
                                name.trim().isNotEmpty &&
                                sheetContext.mounted) {
                              Navigator.of(sheetContext).pop(name.trim());
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (selected == null || !mounted) return;
    setState(() {
      _category = selected;
      _dirty = true;
    });
  }

  Future<void> _pickTags() async {
    final controller = AppScope.of(context).entries;
    final selected = <String>{..._tags};
    final result = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            '标签',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: AppColors.ink,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () async {
                            final name = await _askText(
                              title: '新建标签',
                              hint: '标签名称',
                            );
                            if (name != null && name.trim().isNotEmpty) {
                              setSheetState(() => selected.add(name.trim()));
                            }
                          },
                          child: const Text('新建'),
                        ),
                      ],
                    ),
                    if (controller.tags.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          '还没有标签，点「新建」添加。',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.muted,
                          ),
                        ),
                      )
                    else
                      Flexible(
                        child: SingleChildScrollView(
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: controller.tags.map((tag) {
                              final on = selected.contains(tag);
                              return _EditorPill(
                                label: '#$tag',
                                selected: on,
                                onTap: () => setSheetState(() {
                                  if (on) {
                                    selected.remove(tag);
                                  } else {
                                    selected.add(tag);
                                  }
                                }),
                              );
                            }).toList(),
                          ),
                        ),
                      ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.blueFill,
                          foregroundColor: AppColors.accentDeep,
                          elevation: 0,
                          minimumSize: const Size.fromHeight(46),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: const BorderSide(color: AppColors.blueBorder),
                          ),
                        ),
                        onPressed: () =>
                            Navigator.of(sheetContext).pop(selected),
                        child: const Text('保存'),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    if (result == null || !mounted) return;
    setState(() {
      _tags = result.toList()..sort();
      _dirty = true;
    });
  }

  Future<String?> _askText({
    required String title,
    required String hint,
  }) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 20,
          decoration: InputDecoration(hintText: hint, counterText: ''),
          onSubmitted: (value) => Navigator.of(context).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  Widget _buildEditor() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _titleController,
                maxLength: 80,
                style: const TextStyle(
                  fontSize: 24,
                  height: 1.3,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
                decoration: const InputDecoration(
                  hintText: '标题',
                  counterText: '',
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: [
                  _EditorPill(
                    label: _category.isEmpty ? '分类' : _category,
                    selected: _category.isNotEmpty,
                    icon: Icons.folder_outlined,
                    onTap: _pickCategory,
                  ),
                  _EditorPill(
                    label: _tags.isEmpty ? '标签' : '标签 ${_tags.length}',
                    selected: _tags.isNotEmpty,
                    icon: Icons.local_offer_outlined,
                    onTap: _pickTags,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Divider(height: 1),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: TextField(
              controller: _bodyController,
              focusNode: _bodyFocus,
              expands: true,
              maxLines: null,
              minLines: null,
              textAlignVertical: TextAlignVertical.top,
              keyboardType: TextInputType.multiline,
              style: const TextStyle(
                fontSize: 16,
                height: 1.75,
                color: AppColors.ink,
              ),
              decoration: const InputDecoration(
                hintText: '用 Markdown 写点什么…',
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 2, 20, 8),
          child: Row(
            children: [
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _bodyController,
                builder: (context, value, _) {
                  return Text(
                    '${value.text.length} 字',
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.muted,
                    ),
                  );
                },
              ),
              const Spacer(),
              const Text(
                'Markdown',
                style: TextStyle(fontSize: 11, color: AppColors.muted),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPreview() {
    final text = _bodyController.text.trim();
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 30),
      child: text.isEmpty
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(
                child: Text(
                  '还没有内容。',
                  style: TextStyle(fontSize: 13, color: AppColors.muted),
                ),
              ),
            )
          : MarkdownView(data: _bodyController.text),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_dirty || _leaving,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _confirmExit();
      },
      child: Scaffold(
        backgroundColor: AppColors.paper,
        appBar: AppBar(
          leading: IconButton(
            tooltip: '返回',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back),
          ),
          title: Text(widget.entry == null ? '新建条目' : '编辑条目'),
          actions: [
            IconButton(
              tooltip: _preview ? '编辑' : '预览',
              onPressed: () => setState(() => _preview = !_preview),
              icon: Icon(
                _preview ? Icons.edit_outlined : Icons.visibility_outlined,
              ),
            ),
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
              if (_draftRestored)
                Container(
                  width: double.infinity,
                  color: AppColors.accentSoft,
                  padding: const EdgeInsets.fromLTRB(20, 8, 12, 8),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.history,
                        size: 16,
                        color: AppColors.accent,
                      ),
                      const SizedBox(width: 7),
                      const Expanded(
                        child: Text(
                          '已恢复上次没保存的内容',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.accentDeep,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: _resetDraft,
                        child: const Text('清空'),
                      ),
                    ],
                  ),
                ),
              Expanded(child: _preview ? _buildPreview() : _buildEditor()),
              if (!_preview)
                MarkdownToolbar(
                  controller: _bodyController,
                  focusNode: _bodyFocus,
                  expanded: _moreTools,
                  onToggleExpanded: () =>
                      setState(() => _moreTools = !_moreTools),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EditorPill extends StatelessWidget {
  const _EditorPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.blueFill2 : AppColors.card,
      shape: StadiumBorder(
        side: BorderSide(
          color: selected ? AppColors.blueBorder : AppColors.line,
        ),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 14, color: AppColors.accent),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  color: selected ? AppColors.accentDeep : AppColors.ink2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
