import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../widgets/markdown_view.dart';
import 'markdown_blocks.dart';

typedef ActiveEditorChanged =
    void Function(TextEditingController? controller, FocusNode? focusNode);

/// 接近 Typora 的单栏即时渲染编辑器：
/// - 未激活的块直接渲染 Markdown；
/// - 点中某一块后，该块切成源码输入，其余块保持渲染结果；
/// - 回车自动拆块，任务复选框可直接勾选；
/// - 没有整篇重绘，也不抢其他块的光标。
class LiveMarkdownEditor extends StatefulWidget {
  const LiveMarkdownEditor({
    super.key,
    required this.controller,
    this.onActiveEditorChanged,
    this.resolveLocalImage,
  });

  final TextEditingController controller;
  final ActiveEditorChanged? onActiveEditorChanged;
  final LocalImageResolver? resolveLocalImage;

  @override
  State<LiveMarkdownEditor> createState() => LiveMarkdownEditorState();
}

class LiveMarkdownEditorState extends State<LiveMarkdownEditor> {
  final TextEditingController _activeController = TextEditingController();
  final FocusNode _activeFocus = FocusNode();

  late List<MarkdownBlock> _blocks;
  int _active = -1;
  bool _syncing = false;

  @override
  void initState() {
    super.initState();
    _blocks = splitMarkdownBlocks(widget.controller.text);
    _activeController.addListener(_onActiveChanged);
    widget.controller.addListener(_onExternalChanged);
  }

  @override
  void didUpdateWidget(covariant LiveMarkdownEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onExternalChanged);
      widget.controller.addListener(_onExternalChanged);
      _reloadFromController();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onExternalChanged);
    _activeController.removeListener(_onActiveChanged);
    _activeController.dispose();
    _activeFocus.dispose();
    super.dispose();
  }

  String get _joined => joinMarkdownBlocks(_blocks);

  /// 结束当前块的源码编辑，让它回到渲染状态。
  void finishEditing() {
    if (_active < 0) return;
    _active = -1;
    _activeFocus.unfocus();
    _notifyActive();
    if (mounted) setState(() {});
  }

  void _notifyActive() {
    final editable =
        _active >= 0 &&
        _active < _blocks.length &&
        _blocks[_active].type != 'table';
    widget.onActiveEditorChanged?.call(
      editable ? _activeController : null,
      editable ? _activeFocus : null,
    );
  }

  void _syncParent() {
    if (_syncing) return;
    _syncing = true;
    final text = _joined;
    if (widget.controller.text != text) {
      widget.controller.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
    _syncing = false;
  }

  void _reloadFromController() {
    _syncing = true;
    _blocks = splitMarkdownBlocks(widget.controller.text);
    _active = -1;
    _activeController.text = '';
    _syncing = false;
    _notifyActive();
    if (mounted) setState(() {});
  }

  void _onExternalChanged() {
    if (_syncing) return;
    if (widget.controller.text == _joined) return;
    _reloadFromController();
  }

  void _onActiveChanged() {
    if (_syncing || _active < 0 || _active >= _blocks.length) return;
    final current = _blocks[_active];
    final value = _activeController.text;
    if (value.contains('\n') && !current.isAtomic) {
      _handleMultiline(current, value);
      return;
    }
    _blocks[_active] = MarkdownBlock.fromRaw(value);
    _syncParent();
  }

  void _handleMultiline(MarkdownBlock original, String value) {
    final trailingNewline = value.endsWith('\n');
    final parsed = splitMarkdownBlocks(value);
    if (trailingNewline &&
        parsed.length == 1 &&
        nextBlockPrefix(parsed.first.type) != null &&
        _plainContent(parsed.first.type, parsed.first.raw).trim().isEmpty) {
      // 空列表项/空引用再回车：退出列表，回到普通段落。
      _syncing = true;
      _blocks[_active] = const MarkdownBlock(raw: '', type: 'paragraph');
      _activeController.value = const TextEditingValue(
        text: '',
        selection: TextSelection.collapsed(offset: 0),
      );
      _syncing = false;
      _syncParent();
      if (mounted) setState(() {});
      return;
    }
    final replacement = <MarkdownBlock>[...parsed];
    if (trailingNewline && (replacement.isEmpty || !replacement.last.isAtomic)) {
      final lastType = replacement.isEmpty ? original.type : replacement.last.type;
      final prefix = nextBlockPrefix(lastType);
      final raw = switch (lastType) {
        'bullet' || 'task' || 'ordered' || 'quote' => prefix ?? '',
        _ => '',
      };
      replacement.add(MarkdownBlock.fromRaw(raw));
    }
    if (replacement.isEmpty) {
      replacement.add(const MarkdownBlock(raw: '', type: 'paragraph'));
    }
    _syncing = true;
    _blocks.replaceRange(_active, _active + 1, replacement);
    if (replacement.length == 1) {
      _blocks[_active] = replacement.first;
      final raw = replacement.first.raw;
      final currentOffset = _activeController.selection.isValid
          ? _activeController.selection.baseOffset
          : raw.length;
      _activeController.value = TextEditingValue(
        text: raw,
        selection: TextSelection.collapsed(
          offset: currentOffset.clamp(0, raw.length),
        ),
      );
      _syncing = false;
      _syncParent();
      if (mounted) setState(() {});
      return;
    }
    _active = _active + replacement.length - 1;
    final nextRaw = _blocks[_active].raw;
    _activeController.value = TextEditingValue(
      text: nextRaw,
      selection: TextSelection.collapsed(offset: nextRaw.length),
    );
    _syncing = false;
    _syncParent();
    _notifyActive();
    if (mounted) setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _activeFocus.requestFocus();
    });
  }

  String _plainContent(String type, String raw) {
    if (type == 'task') return taskContent(raw);
    if (type == 'bullet') return raw.replaceFirst(RegExp(r'^\s*[-*+]\s+'), '');
    if (type == 'ordered') return raw.replaceFirst(RegExp(r'^\s*\d+\.\s+'), '');
    if (type == 'quote') return raw.replaceFirst(RegExp(r'^\s{0,3}>\s?'), '');
    return raw;
  }

  void _activate(int index) {
    if (index < 0 || index >= _blocks.length) return;
    if (_active == index) {
      _activeFocus.requestFocus();
      return;
    }
    _syncing = true;
    _active = index;
    final raw = _blocks[index].raw;
    _activeController.value = TextEditingValue(
      text: raw,
      selection: TextSelection.collapsed(offset: raw.length),
    );
    _syncing = false;
    _notifyActive();
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _active == index && _blocks[index].type != 'table') {
        _activeFocus.requestFocus();
      }
    });
  }

  void _addBlock() {
    _syncing = true;
    _blocks.add(const MarkdownBlock(raw: '', type: 'paragraph'));
    final index = _blocks.length - 1;
    _active = index;
    _activeController.value = const TextEditingValue(
      text: '',
      selection: TextSelection.collapsed(offset: 0),
    );
    _syncing = false;
    _syncParent();
    _notifyActive();
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _activeFocus.requestFocus();
    });
  }

  void _toggleTask(int index, bool checked) {
    final block = _blocks[index];
    _blocks[index] = MarkdownBlock(
      raw: toggleTaskRaw(block.raw, checked),
      type: 'task',
    );
    _syncParent();
    setState(() {});
  }

  void _onTableChanged(String raw) {
    if (_active < 0 || _active >= _blocks.length) return;
    _blocks[_active] = MarkdownBlock(raw: raw, type: 'table');
    _syncParent();
  }

  String _groupKind(String type) {
    if (type == 'bullet' || type == 'task' || type == 'ordered') return 'list';
    if (type == 'quote') return 'quote';
    return '';
  }

  Widget _buildBlock(int index) {
    final block = _blocks[index];
    final active = _active == index;
    final previousKind = index > 0 ? _groupKind(_blocks[index - 1].type) : '';
    final nextKind = index + 1 < _blocks.length
        ? _groupKind(_blocks[index + 1].type)
        : '';
    final kind = _groupKind(block.type);
    final tightBottom = kind.isNotEmpty && kind == nextKind;
    final Widget content;
    if (active && block.type == 'table') {
      content = _TableBlockEditor(
        raw: block.raw,
        onChanged: _onTableChanged,
      );
    } else if (active) {
      content = TextField(
        controller: _activeController,
        focusNode: _activeFocus,
        maxLines: null,
        minLines: 1,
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
          isDense: true,
        ),
      );
    } else if (block.isTask) {
      content = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: SizedBox(
              width: 24,
              height: 24,
              child: Transform.scale(
                scale: 0.86,
                child: Checkbox(
                  value: taskChecked(block.raw),
                  onChanged: (value) => _toggleTask(index, value ?? false),
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: const VisualDensity(
                    horizontal: -4,
                    vertical: -4,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _activate(index),
              child: MarkdownView(
                data: taskContent(block.raw).isEmpty
                    ? ' '
                    : taskContent(block.raw),
                selectable: false,
                compact: true,
                resolveLocalImage: widget.resolveLocalImage,
              ),
            ),
          ),
        ],
      );
    } else {
      content = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _activate(index),
        child: MarkdownView(
          data: block.raw.isEmpty ? ' ' : block.raw,
          selectable: false,
          compact: true,
          resolveLocalImage: widget.resolveLocalImage,
        ),
      );
    }
    final bottom = tightBottom
        ? 0.0
        : (kind.isNotEmpty ? 10.0 : (previousKind.isNotEmpty ? 4.0 : 0.0));
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: content,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_blocks.isEmpty) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _addBlock,
        child: const SizedBox.expand(
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, 14, 20, 30),
            child: Align(
              alignment: Alignment.topLeft,
              child: Text(
                '用 Markdown 写点什么…',
                style: TextStyle(fontSize: 16, color: Color(0xFF9AAAB5)),
              ),
            ),
          ),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 30),
      children: [
        for (var i = 0; i < _blocks.length; i++) _buildBlock(i),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _addBlock,
          child: const SizedBox(height: 64),
        ),
      ],
    );
  }
}

class _TableBlockEditor extends StatefulWidget {
  const _TableBlockEditor({required this.raw, required this.onChanged});

  final String raw;
  final ValueChanged<String> onChanged;

  @override
  State<_TableBlockEditor> createState() => _TableBlockEditorState();
}

class _TableBlockEditorState extends State<_TableBlockEditor> {
  late MarkdownTable _table;
  final Map<String, TextEditingController> _controllers = {};
  final List<TextEditingController> _retired = [];

  @override
  void initState() {
    super.initState();
    _table = MarkdownTable.parse(widget.raw);
  }

  @override
  void didUpdateWidget(covariant _TableBlockEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    final incoming = MarkdownTable.parse(widget.raw).toMarkdown();
    if (incoming != _table.toMarkdown()) {
      _retired.addAll(_controllers.values);
      _controllers.clear();
      _table = MarkdownTable.parse(widget.raw);
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    for (final controller in _retired) {
      controller.dispose();
    }
    super.dispose();
  }

  void _commit() => widget.onChanged(_table.toMarkdown());

  TextEditingController _controller(String key, String text) {
    return _controllers.putIfAbsent(
      key,
      () => TextEditingController(text: text),
    );
  }

  Widget _cellField(
    String key,
    String text, {
    required ValueChanged<String> onChanged,
    bool header = false,
  }) {
    return TextField(
      controller: _controller(key, text),
      maxLines: null,
      style: TextStyle(
        fontSize: 14,
        height: 1.4,
        fontWeight: header ? FontWeight.w600 : FontWeight.w400,
        color: AppColors.ink,
      ),
      decoration: InputDecoration(
        isDense: true,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        filled: false,
        hintText: header ? '列名' : '内容',
        hintStyle: const TextStyle(fontSize: 13, color: AppColors.muted),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 8,
          vertical: 7,
        ),
      ),
      onChanged: onChanged,
    );
  }

  void _addRow() {
    _table.addRow();
    _commit();
    setState(() {});
  }

  void _removeRow() {
    if (!_table.removeRow()) return;
    _commit();
    setState(() {});
  }

  void _addColumn() {
    _table.addColumn();
    _commit();
    setState(() {});
  }

  void _removeColumn() {
    if (!_table.removeColumn()) return;
    _commit();
    setState(() {});
  }

  Widget _action(
    IconData icon,
    String label,
    VoidCallback onTap, {
    bool danger = false,
  }) {
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 15),
      label: Text(label, style: const TextStyle(fontSize: 12)),
      style: OutlinedButton.styleFrom(
        foregroundColor: danger ? AppColors.danger : AppColors.accentDeep,
        side: BorderSide(
          color: danger ? AppColors.dangerSoft : AppColors.blueBorder,
        ),
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        minimumSize: const Size(0, 34),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final columns = _table.headers.length;
    final table = Table(
      border: TableBorder.all(color: AppColors.line, width: 1),
      defaultColumnWidth: const FixedColumnWidth(132),
      children: [
        TableRow(
          decoration: const BoxDecoration(color: AppColors.accentSoft),
          children: [
            for (var c = 0; c < columns; c++)
              _cellField(
                'h:$c',
                _table.headers[c],
                header: true,
                onChanged: (value) {
                  _table.setHeader(c, value);
                  _commit();
                },
              ),
          ],
        ),
        for (var r = 0; r < _table.rows.length; r++)
          TableRow(
            children: [
              for (var c = 0; c < columns; c++)
                _cellField(
                  'r:$r:$c',
                  _table.rows[r][c],
                  onChanged: (value) {
                    _table.setCell(r, c, value);
                    _commit();
                  },
                ),
            ],
          ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: table,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            _action(Icons.add, '添加行', _addRow),
            _action(Icons.add, '添加列', _addColumn),
            _action(
              Icons.remove,
              '删除行',
              _removeRow,
              danger: _table.rows.isNotEmpty,
            ),
            _action(
              Icons.remove,
              '删除列',
              _removeColumn,
              danger: _table.headers.length > 1,
            ),
          ],
        ),
      ],
    );
  }
}
