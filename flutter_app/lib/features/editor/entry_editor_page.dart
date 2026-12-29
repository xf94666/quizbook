import 'dart:async';
import 'dart:io' show Platform;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:uuid/uuid.dart';

import '../../app_scope.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../data/models/entry.dart';
import '../../data/models/entry_template.dart';
import '../../data/models/library_file.dart';
import '../../data/models/picked_image.dart';
import '../../data/storage/image_processor.dart';
import '../../state/draft_store.dart';
import '../../widgets/entry_history_sheet.dart';
import '../../widgets/entry_more_menu.dart';
import '../../widgets/name_input_dialog.dart';
import 'edit_history.dart';
import 'image_import_page.dart';
import 'markdown_blocks.dart';
import 'markdown_editing.dart';
import 'markdown_toolbar.dart';
import 'live_markdown_editor.dart';
import 'photo_picker_page.dart';
import '../entries/entry_detail_page.dart';
import '../entries/entry_link_picker_page.dart';
import '../share/share_page.dart';
import '../taxonomy/taxonomy_pickers.dart';

class EntryEditorPage extends StatefulWidget {
  const EntryEditorPage({
    super.key,
    this.entry,
    this.template,
    this.initialScrollAnchor,
    this.initialScrollFraction = 0,
  });

  final Entry? entry;
  final EntryTemplate? template;

  /// 从详情预览进入编辑时带上的正文块锚点，编辑页首次打开按块定位（B13）。
  final MarkdownScrollAnchor? initialScrollAnchor;

  /// 原文预览等拿不到块锚点时的兜底：正文滚动比例（0–1，B13）。
  final double initialScrollFraction;

  @override
  State<EntryEditorPage> createState() => _EntryEditorPageState();
}

class _EntryEditorPageState extends State<EntryEditorPage> {
  late final TextEditingController _titleController;
  late final TextEditingController _bodyController;
  late final FocusNode _bodyFocus;
  late TextEditingController _activeBodyController;
  late FocusNode _activeBodyFocus;
  late String _category;
  late List<String> _tags;
  late List<String> _linkedFileIds;
  late bool _pinned;
  late final EditHistory _bodyHistory;
  final GlobalKey<LiveMarkdownEditorState> _liveEditorKey =
      GlobalKey<LiveMarkdownEditorState>();

  bool _sourceMode = false;
  bool _liveEditing = false;

  /// 标题下方的分类/标签/资料胶囊是否收起；为空时按屏幕宽度决定（手机默认收起，B16）。
  bool? _headerCollapsed;
  bool _dirty = false;
  bool _saving = false;
  bool _draftRestored = false;
  bool _draftReady = false;
  bool _leaving = false;
  bool _applyingHistory = false;
  bool _lastCanUndo = false;
  bool _lastCanRedo = false;
  bool _initialScrollConsumed = false;
  bool _selectionHintShown = false;
  Timer? _draftTimer;

  String get _draftKey => 'entry:${widget.entry?.id ?? 'new'}';

  @override
  void initState() {
    super.initState();
    final template = widget.template;
    _titleController = TextEditingController(
      text: widget.entry?.title ?? template?.title ?? '',
    );
    _bodyController = TextEditingController(
      text: widget.entry?.body ?? template?.body ?? '',
    );
    _bodyHistory = EditHistory()..reset(_bodyController.value);
    _bodyFocus = FocusNode();
    _activeBodyController = _bodyController;
    _activeBodyFocus = _bodyFocus;
    _category = widget.entry?.category ?? template?.category ?? '';
    final templateTags = widget.entry?.tags ?? template?.tags;
    _tags = [...?templateTags];
    _linkedFileIds = [...?widget.entry?.linkedFileIds];
    _pinned = widget.entry?.pinned ?? false;
    _titleController.addListener(_onTitleChanged);
    _bodyController.addListener(_onBodyChanged);
    if (template != null) {
      _draftReady = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _clearDraft());
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _restoreDraft());
    }
    // 初始滚动位置只在第一次进页面（即时渲染）时用一次，之后切换原文/渲染不再回跳。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initialScrollConsumed = true;
    });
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
    if (!_applyingHistory) _bodyHistory.record(_bodyController.value);
    final canUndo = _bodyHistory.canUndo;
    final canRedo = _bodyHistory.canRedo;
    final historyChanged = canUndo != _lastCanUndo || canRedo != _lastCanRedo;
    _lastCanUndo = canUndo;
    _lastCanRedo = canRedo;
    if ((!_dirty || historyChanged) && mounted) {
      setState(() => _dirty = true);
    }
    _scheduleDraft();
  }

  void _undo() {
    final value = _bodyHistory.undo();
    if (value == null) return;
    _applyHistory(value);
  }

  void _redo() {
    final value = _bodyHistory.redo();
    if (value == null) return;
    _applyHistory(value);
  }

  void _applyHistory(TextEditingValue value) {
    _applyingHistory = true;
    _bodyController.value = value;
    _applyingHistory = false;
    _lastCanUndo = _bodyHistory.canUndo;
    _lastCanRedo = _bodyHistory.canRedo;
    if (mounted) setState(() => _dirty = true);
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
        _bodyHistory.reset(_bodyController.value);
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

  bool _sameStringList(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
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
    _bodyHistory.reset(_bodyController.value);
    _lastCanUndo = false;
    _lastCanRedo = false;
    setState(() {
      _category = widget.entry?.category ?? '';
      _tags = [...?widget.entry?.tags];
      _linkedFileIds = [...?widget.entry?.linkedFileIds];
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
    final scope = AppScope.of(context);
    final now = DateTime.now();
    final base = widget.entry;
    final sortedTags = [..._tags]..sort();
    if (base != null &&
        base.title == title &&
        base.body == body &&
        base.category == _category &&
        _sameTags(base.tags, sortedTags) &&
        _sameStringList(base.linkedFileIds, _linkedFileIds)) {
      // 没有任何改动：不写库、不刷新 updatedAt、不加编辑历史（避免“只看没改”也进每日概览）。
      await _clearDraft();
      if (!mounted) return;
      setState(() {
        _dirty = false;
        _leaving = true;
      });
      Navigator.of(context).pop();
      return;
    }
    setState(() => _saving = true);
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
    final entry = base != null
        ? base.copyWith(
            title: title,
            body: body,
            category: _category,
            tags: sortedTags,
            linkedFileIds: [..._linkedFileIds],
            pinned: _pinned,
            updatedAt: now,
            history: history,
          )
        : Entry(
            id: const Uuid().v4(),
            title: title,
            body: body,
            category: _category,
            tags: sortedTags,
            linkedFileIds: [..._linkedFileIds],
            pinned: _pinned,
            createdAt: now,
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

  Future<void> _saveAsTemplate() async {
    final title = _titleController.text.trim();
    final body = _bodyController.text;
    if (title.isEmpty && body.trim().isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('写点内容再存为模板')));
      return;
    }
    final initial = title.length > 20 ? title.substring(0, 20) : title;
    final name = await showNameInputDialog(
      context,
      title: '存为模板',
      initialValue: initial,
      hint: '模板名称',
      confirmLabel: '创建',
    );
    if (name == null || !mounted) return;
    await AppScope.of(context).session.templates.create(
      name: name,
      title: title,
      body: body,
      category: _category,
      tags: _tags,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('已存为模板「$name」')));
  }

  Entry? _latestSavedEntry() {
    final id = widget.entry?.id;
    if (id == null || !mounted) return null;
    final entries = AppScope.of(context).entries;
    for (final item in entries.all) {
      if (item.id == id) return item;
    }
    return null;
  }

  Future<void> _togglePinned() async {
    final latest = _latestSavedEntry();
    if (latest == null) return;
    final next = !latest.pinned;
    await AppScope.of(context).entries.togglePinned(latest);
    if (!mounted) return;
    setState(() => _pinned = next);
  }

  void _showHistory() {
    final target = _latestSavedEntry() ?? widget.entry;
    if (target == null) return;
    showEntryHistorySheet(context, target);
  }

  Future<void> _openExternal() async {
    final target = _latestSavedEntry() ?? widget.entry;
    if (target == null || target.linkedFileIds.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('先保存关联资料，再用其他应用打开')));
      return;
    }
    final files = AppScope.of(context).files;
    LibraryFile? file;
    for (final id in target.linkedFileIds) {
      for (final item in files.files) {
        if (item.id == id) {
          file = item;
          break;
        }
      }
      if (file != null) break;
    }
    if (file == null) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('关联资料已丢失，无法用其他应用打开')));
      }
      return;
    }
    try {
      await files.open(file);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }

  Future<void> _deleteEntry() async {
    final target = _latestSavedEntry() ?? widget.entry;
    if (target == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除条目？'),
        content: Text(
          _dirty
              ? '「${target.displayTitle}」会移入垃圾站，30 天内可以还原；当前未保存的修改也会丢失。'
              : '「${target.displayTitle}」会移入垃圾站，30 天内可以还原。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await AppScope.of(context).entries.trashEntry(target.id);
    await _clearDraft();
    if (!mounted) return;
    setState(() {
      _dirty = false;
      _leaving = true;
    });
    Navigator.of(context).pop();
  }

  void _share() {
    final base = widget.entry;
    if (base == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('先保存条目再分享')));
      return;
    }
    final entry = base.copyWith(
      title: _titleController.text.trim(),
      body: _bodyController.text,
      category: _category,
      tags: [..._tags],
      linkedFileIds: [..._linkedFileIds],
      updatedAt: DateTime.now(),
    );
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SharePage(initialEntryId: entry.id),
      ),
    );
  }

  Future<void> _pickTemplate() async {
    final selected = await showModalBottomSheet<EntryTemplate>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        final templates = AppScope.of(sheetContext).session.templates.templates;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.66,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '模板',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          Navigator.of(sheetContext).pop();
                          _saveAsTemplate();
                        },
                        child: const Text('存为模板'),
                      ),
                    ],
                  ),
                  if (templates.isEmpty)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: 14),
                      child: Text(
                        '还没有模板，可以先点「存为模板」。',
                        style: TextStyle(fontSize: 12, color: AppColors.muted),
                      ),
                    )
                  else
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: templates.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final template = templates[index];
                          final preview = template.title.trim().isNotEmpty
                              ? template.title.trim()
                              : snippetOf(template.body, max: 30);
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              template.name,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: preview.isEmpty
                                ? null
                                : Text(
                                    preview,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 11),
                                  ),
                            onTap: () =>
                                Navigator.of(sheetContext).pop(template),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (selected == null || !mounted) return;
    if (_titleController.text.trim().isNotEmpty ||
        _bodyController.text.trim().isNotEmpty) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('用模板覆盖当前内容？'),
          content: const Text('当前标题、正文、分类和标签会被模板内容替换。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('替换'),
            ),
          ],
        ),
      );
      if (replace != true || !mounted) return;
    }
    _titleController.text = selected.title;
    _bodyController.text = selected.body;
    _bodyHistory.reset(_bodyController.value);
    _lastCanUndo = false;
    _lastCanRedo = false;
    setState(() {
      _category = selected.category;
      _tags = [...selected.tags];
      _dirty = true;
    });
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
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            onPressed: () => Navigator.of(context).pop('discard'),
            child: const Text('丢弃'),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: AppColors.accentDeep,
              textStyle: const TextStyle(fontWeight: FontWeight.w600),
            ),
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
    final selected = await showCategoryPicker(context, selected: _category);
    if (selected == null || !mounted) return;
    setState(() {
      _category = selected;
      _dirty = true;
    });
  }

  Future<void> _pickTags() async {
    final result = await showTagPicker(context, selected: _tags.toSet());
    if (result == null || !mounted) return;
    setState(() {
      _tags = result.toList()..sort();
      _dirty = true;
    });
  }

  Future<void> _pickImage() async {
    final settings = AppScope.of(context).settings;
    final defaultOriginal =
        settings.imageImportQuality == ImageImportQuality.original;
    List<PickedImage> pickedImages;
    try {
      if (Platform.isAndroid) {
        // 系统 Photo Picker 的「影集」只列它预置的几类相册（收藏/相机/屏幕截图/下载），
        // 第三方目录看不到，所以有权限时走自建相册页读 MediaStore 全部相册；
        // 权限被拒则回退系统 Photo Picker，不影响插图。
        final permission = await PhotoManager.requestPermissionExtend();
        if (!mounted) return;
        if (permission.isAuth || permission.hasAccess) {
          final picked = await Navigator.of(context).push<List<PickedImage>>(
            MaterialPageRoute(
              builder: (_) => PhotoPickerPage(initialOriginal: defaultOriginal),
            ),
          );
          pickedImages = picked ?? const <PickedImage>[];
        } else {
          final picked = await ImagePicker().pickMultiImage();
          pickedImages = [
            for (final file in picked)
              PickedImage(path: file.path, original: defaultOriginal),
          ];
        }
      } else {
        final picked = await FilePicker.pickFiles(type: FileType.image);
        pickedImages = [
          for (final path
              in picked.map((file) => file.path).whereType<String>())
            PickedImage(path: path, original: defaultOriginal),
        ];
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
      }
      return;
    }
    if (pickedImages.isEmpty || !mounted) return;

    // B6：多张时先确认顺序（序号可见、长按拖动、可删单张、可逐张切原图），再真正导入。
    if (pickedImages.length > 1) {
      final ordered = await Navigator.of(context).push<List<PickedImage>>(
        MaterialPageRoute(
          builder: (_) => ImageImportPage(images: pickedImages),
        ),
      );
      if (!mounted || ordered == null || ordered.isEmpty) return;
      pickedImages = ordered;
    }

    final scope = AppScope.of(context);
    final imported = await scope.files.importPickedImages(pickedImages);
    if (!mounted) return;
    if (imported.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('图片导入失败')));
      return;
    }
    final summary = scope.files.lastSummary;
    final snippets = [
      for (var i = 0; i < imported.length; i++)
        '![${imported.length > 1 ? '图片 ${i + 1}' : '图片'}]'
            '(shijian-file://${imported[i].id})',
    ];
    final controller = _sourceMode ? _bodyController : _activeBodyController;
    // 每张图片各占一段，避免连续两行图片被当成同一段落后互相挤掉。
    MarkdownEditing.block(controller, snippets.join('\n\n'));
    if (summary != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(summary.label)));
    }
    if (_sourceMode) {
      _bodyFocus.requestFocus();
      setState(() {});
    } else {
      _liveEditorKey.currentState?.finishEditing();
    }
  }

  Future<void> _pickDocument() async {
    final picked = await Navigator.of(context).push<Entry>(
      MaterialPageRoute<Entry>(
        builder: (_) => EntryLinkPickerPage(excludeEntryId: widget.entry?.id),
      ),
    );
    if (picked == null || !mounted) return;
    final controller = _sourceMode ? _bodyController : _activeBodyController;
    MarkdownEditing.documentLink(
      controller,
      title: picked.displayTitle,
      entryId: picked.id,
    );
    if (_sourceMode) {
      _bodyFocus.requestFocus();
      setState(() {});
    } else {
      _liveEditorKey.currentState?.finishEditing();
    }
  }

  void _openEntryLink(String entryId) {
    if (!mounted) return;
    if (entryId == widget.entry?.id) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('这就是当前文档')));
      return;
    }
    final exists = AppScope.of(context).entries.all
        .any((item) => item.id == entryId);
    if (!exists) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('链接指向的文档不在本机或已删除')));
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EntryDetailPage(entryId: entryId),
      ),
    );
  }

  Future<void> _pickLinkedFiles() async {
    final scope = AppScope.of(context);
    final files = scope.files;
    final selected = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        final current = <String>{..._linkedFileIds};
        return StatefulBuilder(
          builder: (context, setSheetState) {
            Future<void> addLocal() async {
              try {
                final picked = await FilePicker.pickFiles();
                final paths = picked
                    .map((file) => file.path)
                    .whereType<String>()
                    .toList();
                if (paths.isEmpty) return;
                final imported = await scope.session.importFilesDetailed(paths);
                if (imported.isEmpty) return;
                current.addAll(imported.map((file) => file.id));
                if (sheetContext.mounted) setSheetState(() {});
              } catch (error) {
                if (sheetContext.mounted) {
                  ScaffoldMessenger.of(sheetContext)
                      .showSnackBar(SnackBar(content: Text('$error')));
                }
              }
            }

            final height = MediaQuery.sizeOf(sheetContext).height * 0.7;
            return SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: height),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '关联资料',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: AppColors.ink,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: addLocal,
                            child: const Text('从本机添加'),
                          ),
                        ],
                      ),
                      Flexible(
                        child: ListenableBuilder(
                          listenable: files,
                          builder: (context, _) {
                            final all = files.files;
                            final knownIds = {for (final file in all) file.id};
                            final missing = current
                                .where((id) => !knownIds.contains(id))
                                .toList();
                            if (all.isEmpty && missing.isEmpty) {
                              return Padding(
                                padding: EdgeInsets.symmetric(vertical: 14),
                                child: Text(
                                  '还没有资料，可以点「从本机添加」。',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppColors.muted,
                                  ),
                                ),
                              );
                            }
                            return ListView(
                              shrinkWrap: true,
                              children: [
                                for (final file in all)
                                  CheckboxListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    controlAffinity:
                                        ListTileControlAffinity.leading,
                                    value: current.contains(file.id),
                                    title: Text(
                                      file.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 14,
                                        color: AppColors.ink,
                                      ),
                                    ),
                                    subtitle: file.category.trim().isEmpty
                                        ? null
                                        : Text(
                                            file.category,
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: AppColors.muted,
                                            ),
                                          ),
                                    onChanged: (checked) {
                                      setSheetState(() {
                                        if (checked == true) {
                                          current.add(file.id);
                                        } else {
                                          current.remove(file.id);
                                        }
                                      });
                                    },
                                  ),
                                if (missing.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 8),
                                    child: Text(
                                      '另有 ${missing.length} 份关联资料已不在文件库中',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: AppColors.muted,
                                      ),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: () => Navigator.of(sheetContext).pop(),
                            child: const Text('取消'),
                          ),
                          TextButton(
                            onPressed: () =>
                                Navigator.of(sheetContext).pop(current),
                            child: const Text('完成'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
    if (selected == null || !mounted) return;
    setState(() {
      _linkedFileIds = selected.toList();
      _dirty = true;
    });
  }

  bool get _hasHeaderMeta =>
      _category.isNotEmpty || _tags.isNotEmpty || _linkedFileIds.isNotEmpty;

  String get _headerSummary {
    final category = _category.isEmpty ? '未分类' : _category;
    return '$category · 标签 ${_tags.length} · 资料 ${_linkedFileIds.length}';
  }

  Widget _buildHeader(bool isPhone) {
    final collapsed = _headerCollapsed ?? isPhone;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 12, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _titleController,
                  maxLength: 80,
                  style: TextStyle(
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
              ),
              IconButton(
                key: const ValueKey('header-toggle'),
                tooltip: collapsed ? '展开标题信息' : '收起标题信息',
                onPressed: () => setState(() => _headerCollapsed = !collapsed),
                icon: Icon(
                  collapsed ? Icons.expand_more : Icons.expand_less,
                  size: 20,
                ),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                visualDensity: VisualDensity.compact,
                color: AppColors.muted,
              ),
            ],
          ),
          if (!collapsed) ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Wrap(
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
                  _EditorPill(
                    label: _linkedFileIds.isEmpty
                        ? '关联资料'
                        : '资料 ${_linkedFileIds.length}',
                    selected: _linkedFileIds.isNotEmpty,
                    icon: Icons.attach_file,
                    onTap: _pickLinkedFiles,
                  ),
                ],
              ),
            ),
          ] else if (_hasHeaderMeta) ...[
            const SizedBox(height: 2),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _headerCollapsed = false),
              child: Padding(
                padding: const EdgeInsets.only(top: 2, bottom: 2, right: 8),
                child: Text(
                  _headerSummary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: AppColors.muted),
                ),
              ),
            ),
          ],
          const SizedBox(height: 8),
          const Divider(height: 1),
        ],
      ),
    );
  }

  Widget _buildSourceBody() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: TextField(
        controller: _bodyController,
        focusNode: _bodyFocus,
        expands: true,
        maxLines: null,
        minLines: null,
        textAlignVertical: TextAlignVertical.top,
        keyboardType: TextInputType.multiline,
        style: TextStyle(
          fontSize: markdownBodyFontSize,
          height: markdownBodyLineHeight,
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
    );
  }

  void _onLiveActiveChanged(
    TextEditingController? controller,
    FocusNode? focusNode,
  ) {
    if (!mounted) return;
    final editing = controller != null;
    if (editing == _liveEditing &&
        (controller == null || controller == _activeBodyController)) {
      return;
    }
    setState(() {
      _activeBodyController = controller ?? _bodyController;
      _activeBodyFocus = focusNode ?? _bodyFocus;
      _liveEditing = editing;
    });
  }

  /// 即时渲染里按 Ctrl+A：切到原文模式并选中全部正文（否则只会选中当前块）。
  void _selectAllBody() => _selectBodyRange(0, _bodyController.text.length);

  /// 切到原文模式并把 [start, end) 设为选区。
  ///
  /// 即时渲染是按「块」拆成多个输入框的，选区跨不出块；长按某块时切到原文
  /// （整篇一个输入框），选区就能自由拖到别的行，复制／剪切也随即可用。
  void _selectBodyRange(int start, int end) {
    final text = _bodyController.text;
    final safeStart = start.clamp(0, text.length);
    final safeEnd = end.clamp(safeStart, text.length);
    setState(() {
      _sourceMode = true;
      _liveEditing = false;
      _activeBodyController = _bodyController;
      _activeBodyFocus = _bodyFocus;
    });
    _bodyController.selection = TextSelection(
      baseOffset: safeStart,
      extentOffset: safeEnd,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _bodyFocus.requestFocus();
    });
    _hintSourceSelection();
  }

  /// 第一次切到原文做选择时提示一句，避免用户以为界面「跳了」。
  void _hintSourceSelection() {
    if (_selectionHintShown || !mounted) return;
    _selectionHintShown = true;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          duration: Duration(milliseconds: 1800),
          content: Text('已切到原文，可跨行选择、复制或剪切；右上角可切回渲染'),
        ),
      );
  }

  Widget _buildBody() {
    if (_sourceMode) return _buildSourceBody();
    final files = AppScope.of(context).files;
    return LiveMarkdownEditor(
      key: _liveEditorKey,
      controller: _bodyController,
      initialScrollAnchor: _initialScrollConsumed
          ? null
          : widget.initialScrollAnchor,
      initialScrollFraction: _initialScrollConsumed
          ? 0
          : widget.initialScrollFraction,
      onActiveEditorChanged: _onLiveActiveChanged,
      resolveLocalImage: files.localFile,
      onBeforeStructureChange: _bodyHistory.breakCoalescing,
      onSelectAll: _selectAllBody,
      onSelectRange: _selectBodyRange,
      onOpenEntry: _openEntryLink,
    );
  }

  /// 手机端编辑时工具栏左端的撤销/重做按钮（取代独立的一行统计栏，B14）。
  Widget _buildToolbarHistory() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: '撤销',
          onPressed: _bodyHistory.canUndo ? _undo : null,
          icon: const Icon(Icons.undo, size: 18),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 36, height: 46),
          visualDensity: VisualDensity.compact,
          color: AppColors.ink2,
        ),
        IconButton(
          tooltip: '重做',
          onPressed: _bodyHistory.canRedo ? _redo : null,
          icon: const Icon(Icons.redo, size: 18),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 36, height: 46),
          visualDensity: VisualDensity.compact,
          color: AppColors.ink2,
        ),
      ],
    );
  }

  Widget _buildCountRow() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 2, 20, 8),
      child: Row(
        children: [
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _bodyController,
            builder: (context, value, _) {
              return Text(
                '${value.text.length} 字',
                style: TextStyle(fontSize: 11, color: AppColors.muted),
              );
            },
          ),
          const Spacer(),
          IconButton(
            tooltip: '撤销',
            onPressed: _bodyHistory.canUndo ? _undo : null,
            icon: const Icon(Icons.undo, size: 18),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
            visualDensity: VisualDensity.compact,
            color: AppColors.ink2,
          ),
          IconButton(
            tooltip: '重做',
            onPressed: _bodyHistory.canRedo ? _redo : null,
            icon: const Icon(Icons.redo, size: 18),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
            visualDensity: VisualDensity.compact,
            color: AppColors.ink2,
          ),
          const SizedBox(width: 6),
          Text(
            _sourceMode ? 'Markdown 原文' : '即时渲染',
            style: TextStyle(fontSize: 11, color: AppColors.muted),
          ),
        ],
      ),
    );
  }

  /// 一键复制当前正文原文（B19）：取实时编辑内容，保留 Markdown 标记与换行。
  Future<void> _copyBody() async {
    final text = _bodyController.text;
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (text.trim().isEmpty) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('正文是空的，没有可复制的内容')));
      return;
    }
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('已复制全文')));
  }

  @override
  Widget build(BuildContext context) {
    final isPhone = MediaQuery.sizeOf(context).shortestSide < 600;
    final editing = _sourceMode || _liveEditing;
    final isExisting = widget.entry != null;
    final latest = _latestSavedEntry() ?? widget.entry;
    final menuActions = entryMenuActions(
      page: isExisting ? EntryMenuPage.editorExisting : EntryMenuPage.editorNew,
      hasHistory: latest?.history.isNotEmpty ?? false,
      hasLinkedFiles: latest?.linkedFileIds.isNotEmpty ?? false,
    );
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
            EntryMoreMenu(
              pinned: _pinned,
              actions: menuActions,
              onSelected: (action) {
                switch (action) {
                  case EntryMenuAction.pin:
                    _togglePinned();
                  case EntryMenuAction.share:
                    _share();
                  case EntryMenuAction.copy:
                    _copyBody();
                  case EntryMenuAction.history:
                    _showHistory();
                  case EntryMenuAction.openExternal:
                    _openExternal();
                  case EntryMenuAction.pickTemplate:
                    _pickTemplate();
                  case EntryMenuAction.saveTemplate:
                    _saveAsTemplate();
                  case EntryMenuAction.delete:
                    _deleteEntry();
                  case EntryMenuAction.edit:
                    break;
                }
              },
            ),
            Semantics(
              selected: _sourceMode,
              child: IconButton(
                key: const ValueKey('editor-mode-toggle'),
                tooltip: _sourceMode ? '切回渲染' : '切换到原文',
                onPressed: () => setState(() {
                  _sourceMode = !_sourceMode;
                  _liveEditing = false;
                  _activeBodyController = _bodyController;
                  _activeBodyFocus = _bodyFocus;
                }),
                icon: Icon(
                  _sourceMode ? Icons.code : Icons.visibility_outlined,
                  size: 21,
                ),
                style: IconButton.styleFrom(
                  foregroundColor: _sourceMode
                      ? AppColors.accentDeep
                      : AppColors.ink2,
                  backgroundColor: _sourceMode ? AppColors.accentSoft : null,
                ),
              ),
            ),
            IconButton(
              key: const ValueKey('editor-save'),
              tooltip: _saving ? '保存中' : '保存',
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.check, size: 22),
              style: IconButton.styleFrom(
                foregroundColor: _saving
                    ? AppColors.muted
                    : AppColors.accentDeep,
                backgroundColor: _saving ? null : AppColors.accentSoft,
              ),
            ),
            const SizedBox(width: 4),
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
                      Icon(Icons.history, size: 16, color: AppColors.accent),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          '已恢复上次没保存的内容',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.accentDeep,
                          ),
                        ),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.danger,
                        ),
                        onPressed: _resetDraft,
                        child: const Text('清空'),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: Column(
                  children: [
                    _buildHeader(isPhone),
                    Expanded(child: _buildBody()),
                    // 手机端输入时只留工具栏，文字统计/模式栏让出键盘上方空间（B14）。
                    if (!(isPhone && editing)) _buildCountRow(),
                  ],
                ),
              ),
              if (editing)
                MarkdownToolbar(
                  leading: isPhone ? _buildToolbarHistory() : null,
                  controller: _sourceMode
                      ? _bodyController
                      : _activeBodyController,
                  focusNode: _sourceMode ? _bodyFocus : _activeBodyFocus,
                  onPickImage: _pickImage,
                  onPickDocument: _pickDocument,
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
