import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../widgets/markdown_view.dart';
import 'markdown_blocks.dart';

typedef ActiveEditorChanged = void Function(
  TextEditingController? controller,
  FocusNode? focusNode,
);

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
    this.onBeforeStructureChange,
    this.onSelectAll,
    this.onSelectRange,
    this.onOpenEntry,
    this.initialScrollAnchor,
    this.initialScrollFraction = 0,
  });

  final TextEditingController controller;

  /// 从详情预览进入编辑时，按正文块锚点恢复滚动位置（B13）。
  final MarkdownScrollAnchor? initialScrollAnchor;

  /// 拿不到块锚点时的兜底：按正文滚动比例恢复滚动位置（0–1；0 表示从顶部开始）。
  final double initialScrollFraction;
  final ActiveEditorChanged? onActiveEditorChanged;
  final LocalImageResolver? resolveLocalImage;
  final VoidCallback? onBeforeStructureChange;

  /// 按 Ctrl+A 时回调，由宿主改成整篇全选；为空时保持单块默认全选。
  final VoidCallback? onSelectAll;

  /// 长按某个渲染块时回调，参数是该块在整篇正文中的 [start, end) 偏移；
  /// 宿主据此切到原文模式并设好选区，用户继续拖动就能跨行选择、复制或剪切。
  final void Function(int start, int end)? onSelectRange;

  /// 点击内部文档链接时回调（#25）。
  final void Function(String entryId)? onOpenEntry;

  @override
  State<LiveMarkdownEditor> createState() => LiveMarkdownEditorState();
}

class LiveMarkdownEditorState extends State<LiveMarkdownEditor> {
  final TextEditingController _activeController = TextEditingController();
  final FocusNode _activeFocus = FocusNode();
  final GlobalKey _activeEditorKey = GlobalKey();
  final GlobalKey _listKey = GlobalKey();
  final Map<int, GlobalKey> _blockKeys = {};
  final ScrollController _scroll = ScrollController();

  late List<MarkdownBlock> _blocks;
  int _active = -1;
  bool _syncing = false;
  bool _scrollRestored = false;
  int _scrollRestoreAttempts = 0;
  int? _anchorTargetIndex;
  double _anchorBlockOffset = 0;
  bool _anchorPending = false;
  bool _anchorStabilized = false;
  bool _alignScheduled = false;
  int _anchorAttempts = 0;

  @override
  void initState() {
    super.initState();
    _blocks = splitMarkdownBlocks(widget.controller.text);
    _activeController.addListener(_onActiveChanged);
    widget.controller.addListener(_onExternalChanged);
    final anchor = widget.initialScrollAnchor;
    if (anchor != null) {
      _startAnchorRestore(anchor);
    } else if (widget.initialScrollFraction > 0) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _restoreInitialScroll(),
      );
    }
  }

  int _resolveAnchorBlock(MarkdownScrollAnchor anchor) {
    if (anchor.blockIndex >= 0 &&
        anchor.blockIndex < _blocks.length &&
        _blocks[anchor.blockIndex].raw == anchor.blockRaw) {
      return anchor.blockIndex;
    }
    final matched = _blocks.indexWhere((block) => block.raw == anchor.blockRaw);
    if (matched >= 0) return matched;
    if (anchor.blockIndex < 0) return 0;
    if (anchor.blockIndex >= _blocks.length) return _blocks.length - 1;
    return anchor.blockIndex;
  }

  void _startAnchorRestore(MarkdownScrollAnchor anchor) {
    if (_blocks.isEmpty) {
      _scrollRestored = true;
      return;
    }
    _anchorTargetIndex = _resolveAnchorBlock(anchor);
    _anchorBlockOffset = anchor.blockOffset.clamp(0.0, 1.0);
    _anchorPending = true;
    _anchorStabilized = false;
    _anchorAttempts = 0;
    WidgetsBinding.instance.addPostFrameCallback((_) => _alignToAnchor());
  }

  void _scheduleAnchorAlign() {
    if (!mounted || !_anchorPending || _alignScheduled) return;
    _alignScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _alignScheduled = false;
      _alignToAnchor();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _cancelAnchor() {
    _anchorPending = false;
    _anchorStabilized = false;
    _anchorTargetIndex = null;
  }

  void _finishAnchor() {
    _cancelAnchor();
    _scrollRestored = true;
  }

  /// 把锚点块按块内比例对齐到视口顶部；编辑页 ListView 懒构建，
  /// 目标块未挂载时先按方向翻页，挂载后再精确修正（B13）。
  void _alignToAnchor() {
    if (!mounted || !_anchorPending) return;
    final target = _anchorTargetIndex;
    if (target == null || target < 0 || target >= _blocks.length) {
      _finishAnchor();
      return;
    }
    if (!_scroll.hasClients) {
      _finishAnchor();
      return;
    }
    if (_anchorAttempts >= 80) {
      _finishAnchor();
      return;
    }
    _anchorAttempts++;
    final position = _scroll.position;
    if (position.maxScrollExtent <= 0) {
      if (_anchorAttempts < 6) {
        _scheduleAnchorAlign();
      } else {
        _finishAnchor();
      }
      return;
    }
    final box =
        _blockKeys[target]?.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) {
      final mountedIndices = <int>[];
      for (final entry in _blockKeys.entries) {
        final ctx = entry.value.currentContext;
        if (ctx == null) continue;
        final rb = ctx.findRenderObject();
        if (rb is RenderBox && rb.attached && rb.hasSize) {
          mountedIndices.add(entry.key);
        }
      }
      double next;
      if (mountedIndices.isEmpty) {
        final ratio = _blocks.length <= 1 ? 0.0 : target / (_blocks.length - 1);
        next = ratio * position.maxScrollExtent;
      } else {
        mountedIndices.sort();
        final viewport = position.viewportDimension <= 0
            ? 300.0
            : position.viewportDimension;
        if (target > mountedIndices.last) {
          next = position.pixels + viewport * 0.75;
        } else if (target < mountedIndices.first) {
          next = position.pixels - viewport * 0.75;
        } else {
          _scheduleAnchorAlign();
          return;
        }
      }
      next = next
          .clamp(position.minScrollExtent, position.maxScrollExtent)
          .toDouble();
      if ((next - position.pixels).abs() < 0.5) {
        _finishAnchor();
        return;
      }
      _scroll.jumpTo(next);
      _scheduleAnchorAlign();
      return;
    }
    final listBox = _listKey.currentContext?.findRenderObject() as RenderBox?;
    if (listBox == null || !listBox.attached || !listBox.hasSize) {
      _scheduleAnchorAlign();
      return;
    }
    final viewportTop = listBox.localToGlobal(Offset.zero).dy;
    final blockTop = box.localToGlobal(Offset.zero).dy;
    final blockHeight = box.size.height;
    final desiredTop = viewportTop - _anchorBlockOffset * blockHeight;
    final delta = blockTop - desiredTop;
    if (delta.abs() <= 0.5) {
      _anchorStabilized = true;
      _anchorAttempts = 0;
      return;
    }
    final next = (position.pixels + delta)
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    if ((next - position.pixels).abs() < 0.5) {
      _anchorStabilized = true;
      return;
    }
    _scroll.jumpTo(next);
    _scheduleAnchorAlign();
  }

  /// 从详情页进来时按比例把编辑页滚到对应正文位置；只在首次进入尝试一次。
  void _restoreInitialScroll([double? fractionOverride]) {
    if (!mounted || _scrollRestored) return;
    final fraction = fractionOverride ?? widget.initialScrollFraction;
    if (fraction <= 0) {
      _scrollRestored = true;
      return;
    }
    if (!_scroll.hasClients || _blocks.isEmpty) {
      _scrollRestored = true;
      return;
    }
    final position = _scroll.position;
    if (position.maxScrollExtent <= 0) {
      if (_scrollRestoreAttempts < 2) {
        _scrollRestoreAttempts++;
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _restoreInitialScroll(fraction),
        );
      } else {
        _scrollRestored = true;
      }
      return;
    }
    _scrollRestored = true;
    final target = (fraction * position.maxScrollExtent).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    _scroll.jumpTo(target);
  }

  /// 当前视口顶部对应的块锚点（#28 原文/渲染切换后恢复位置用）。
  MarkdownScrollAnchor? currentScrollAnchor() {
    if (!mounted || _blocks.isEmpty || !_scroll.hasClients) return null;
    final listBox = _listKey.currentContext?.findRenderObject() as RenderBox?;
    if (listBox == null || !listBox.attached || !listBox.hasSize) return null;
    final viewportTop = listBox.localToGlobal(Offset.zero).dy;
    int? bestIndex;
    double bestDistance = double.infinity;
    double bestOffset = 0;
    for (var i = 0; i < _blocks.length; i++) {
      final ctx = _blockKeys[i]?.currentContext;
      final box = ctx?.findRenderObject() as RenderBox?;
      if (box == null ||
          !box.attached ||
          !box.hasSize ||
          box.size.height <= 0) {
        continue;
      }
      final top = box.localToGlobal(Offset.zero).dy;
      final bottom = top + box.size.height;
      if (top <= viewportTop + 0.5 && bottom > viewportTop + 0.5) {
        bestIndex = i;
        bestOffset = ((viewportTop - top) / box.size.height)
            .clamp(0.0, 1.0)
            .toDouble();
        break;
      }
      final distance = top > viewportTop
          ? top - viewportTop
          : viewportTop - bottom;
      if (distance < bestDistance) {
        bestDistance = distance;
        bestIndex = i;
        bestOffset = top > viewportTop ? 0 : 1;
      }
    }
    if (bestIndex == null) return null;
    return MarkdownScrollAnchor(
      blockIndex: bestIndex,
      blockRaw: _blocks[bestIndex].raw,
      blockOffset: bestOffset,
    );
  }

  /// 当前滚动比例（0–1），拿不到块锚点时兜底。
  double currentScrollFraction() {
    if (!_scroll.hasClients) return 0;
    final max = _scroll.position.maxScrollExtent;
    if (max <= 0) return 0;
    return (_scroll.position.pixels / max).clamp(0.0, 1.0).toDouble();
  }

  /// 切换回渲染模式或目录跳转时，按块锚点重新定位（不复用首次进页门闩）。
  void restoreScrollAnchor(MarkdownScrollAnchor anchor) {
    if (!mounted || _blocks.isEmpty) return;
    _cancelAnchor();
    _scrollRestored = false;
    _anchorAttempts = 0;
    _startAnchorRestore(anchor);
  }

  /// 拿不到块锚点时按滚动比例恢复。
  void restoreScrollFraction(double fraction) {
    if (!mounted || _blocks.isEmpty) return;
    _cancelAnchor();
    _scrollRestored = false;
    _scrollRestoreAttempts = 0;
    if (fraction <= 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
      });
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _restoreInitialScroll(fraction),
    );
  }

  /// 目录跳转：把指定块滚动到视口顶部（[offset] 为块内比例，0 表示块首）。
  void jumpToBlock(int index, {double offset = 0}) {
    if (!mounted || index < 0 || index >= _blocks.length) return;
    _cancelAnchor();
    _scrollRestored = false;
    _anchorAttempts = 0;
    _startAnchorRestore(
      MarkdownScrollAnchor(
        blockIndex: index,
        blockRaw: _blocks[index].raw,
        blockOffset: offset.clamp(0.0, 1.0).toDouble(),
      ),
    );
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
    _scroll.dispose();
    super.dispose();
  }

  String get _joined => joinMarkdownBlocks(_blocks);

  /// 结束当前块的源码编辑，让它回到渲染状态。
  void finishEditing() {
    if (_active < 0) return;
    _active = -1;
    _activeFocus.unfocus();
    _notifyActive();
    // 编辑期间按回车可能留下相邻的同类列表块，离开编辑时重新按整篇切一次，
    // 让它们合并回一块（与详情页整篇渲染的结构一致）。
    final normalized = splitMarkdownBlocks(_joined);
    if (!_sameBlockLayout(normalized)) {
      _blocks = normalized;
    }
    if (mounted) setState(() {});
  }

  bool _sameBlockLayout(List<MarkdownBlock> next) {
    if (next.length != _blocks.length) return false;
    for (var i = 0; i < next.length; i++) {
      if (next[i].raw != _blocks[i].raw || next[i].type != _blocks[i].type) {
        return false;
      }
    }
    return true;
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
    final anchor = widget.initialScrollAnchor;
    if (_anchorPending && anchor != null) {
      if (_blocks.isEmpty) {
        _finishAnchor();
      } else {
        _anchorTargetIndex = _resolveAnchorBlock(anchor);
      }
    }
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
    final value = _activeController.value;
    final text = value.text;
    final next = MarkdownBlock.fromRaw(text);
    final newlineAdded = _newlineCount(text) > _newlineCount(current.raw);
    final changedType = next.type != current.type;
    if (!current.isAtomic &&
        (newlineAdded || (changedType && text.length < current.raw.length))) {
      _handleMultiline(current, text);
      return;
    }
    final deletedToEmpty = text.isEmpty && current.raw.isNotEmpty;
    _blocks[_active] = next;
    _syncParent();
    if (deletedToEmpty) _mergeWithPrevious();
  }

  int _newlineCount(String text) => '\n'.allMatches(text).length;

  bool get _hasContent => _blocks.any((block) => block.raw.trim().isNotEmpty);

  KeyEventResult _onActiveKeyEvent(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (event.logicalKey != LogicalKeyboardKey.backspace) {
      return KeyEventResult.ignored;
    }
    final selection = _activeController.selection;
    if (!selection.isValid ||
        !selection.isCollapsed ||
        selection.baseOffset != 0) {
      return KeyEventResult.ignored;
    }
    if (_active <= 0) return KeyEventResult.ignored;
    _mergeWithPrevious();
    return KeyEventResult.handled;
  }

  /// 在块首退格时把当前块并回上一块；空块则直接删掉并回到上一块。
  void _mergeWithPrevious() {
    if (_active <= 0 || _active >= _blocks.length) return;
    final current = _blocks[_active];
    final previous = _blocks[_active - 1];
    if (current.isAtomic || previous.isAtomic) return;
    final caret = previous.raw.length;
    final merged = '${previous.raw}${current.raw}';
    _syncing = true;
    _blocks[_active - 1] = MarkdownBlock.fromRaw(merged);
    _blocks.removeAt(_active);
    _active -= 1;
    _activeController.value = TextEditingValue(
      text: merged,
      selection: TextSelection.collapsed(offset: caret),
    );
    _syncing = false;
    _syncParent();
    _notifyActive();
    if (mounted) setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _activeFocus.requestFocus();
    });
  }

  void _handleMultiline(MarkdownBlock original, String value) {
    final trailingNewline = value.endsWith('\n');
    final parsed = splitMarkdownBlocks(value);
    final replacement = <MarkdownBlock>[...parsed];
    if (trailingNewline &&
        replacement.isNotEmpty &&
        replacement.last.raw.isEmpty) {
      final previous = replacement.length > 1
          ? replacement[replacement.length - 2]
          : original;
      final prefix = nextBlockPrefix(previous.type);
      if (prefix != null) {
        if (_plainContent(previous.type, previous.raw).trim().isEmpty) {
          // 空列表项/空引用再回车：退出列表，回到普通段落。
          replacement
            ..clear()
            ..add(const MarkdownBlock(raw: '', type: 'paragraph'));
        } else {
          replacement[replacement.length - 1] = MarkdownBlock.fromRaw(prefix);
        }
      }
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

  String _plainContent(String type, String raw) =>
      plainMarkdownContent(type, raw);

  /// 只有标记没有正文的块（如 `# `、`## `、`- `、`1. `、`> `）。
  /// 渲染态不显示标记字符，按对应样式的空行高度占位，并保留点击回到编辑。
  bool _isMarkerOnly(MarkdownBlock block) => isMarkerOnlyBlock(block);

  /// 把渲染块上的点击位置换算成块内字符 offset（“点哪落哪”）。
  /// 排版按 `MarkdownView` 的字号近似：正文 16/1.6、标题按层级、
  /// 引用 16/1.65，列表左侧有 22 的缩进。含行内标记（`**`、链接）时按纯文本
  /// 前缀回推；测不出来就退回块尾，保持旧行为不会更差。
  int _caretOffsetForTap(int index, Offset local, double width) {
    final block = _blocks[index];
    final raw = block.raw;
    if (raw.isEmpty) return 0;
    final plain = _plainContent(block.type, raw);
    if (plain.isEmpty) return raw.length;
    final prefix = raw.length - plain.length;
    final leftInset = switch (block.type) {
      'bullet' || 'ordered' => 22.0,
      'quote' => 14.0,
      _ => 0.0,
    };
    final maxWidth = width > leftInset ? width - leftInset : width;
    if (maxWidth <= 0) return raw.length;
    final painter = TextPainter(
      text: TextSpan(text: plain, style: _measureStyle(block)),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: null,
    )..layout(maxWidth: maxWidth);
    final dx = local.dx - leftInset;
    final position = painter.getPositionForOffset(
      Offset(dx < 0 ? 0 : dx, local.dy < 0 ? 0 : local.dy),
    );
    return (prefix + position.offset).clamp(0, raw.length);
  }

  TextStyle _measureStyle(MarkdownBlock block) {
    if (block.type == 'heading') {
      final level =
          RegExp(r'^\s{0,3}(#{1,6})').firstMatch(block.raw)?.group(1)?.length ??
          1;
      final size = switch (level) {
        1 => 25.0,
        2 => 21.0,
        3 => 18.0,
        4 => 16.0,
        5 => 15.0,
        _ => 14.0,
      };
      final height = switch (level) {
        1 => 1.35,
        2 => 1.4,
        3 => 1.45,
        _ => 1.5,
      };
      return TextStyle(
        fontSize: size,
        height: height,
        fontWeight: level <= 4 ? FontWeight.w700 : FontWeight.w600,
      );
    }
    if (block.type == 'quote') {
      return const TextStyle(fontSize: 16, height: 1.65);
    }
    return const TextStyle(
      fontSize: markdownBodyFontSize,
      height: markdownBodyLineHeight,
    );
  }

  Widget _tapToEdit(int index, Widget child, {bool locateCaret = true}) {
    return LayoutBuilder(
      builder: (context, constraints) {
        Offset? tappedAt;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: locateCaret
              ? (details) => tappedAt = details.localPosition
              : null,
          onTap: () {
            final at = tappedAt;
            _activate(
              index,
              offset: locateCaret && at != null
                  ? _caretOffsetForTap(index, at, constraints.maxWidth)
                  : null,
            );
          },
          onLongPress: widget.onSelectRange == null
              ? null
              : () => _requestSelection(index),
          child: child,
        );
      },
    );
  }

  /// 第 [index] 块在整篇正文里的起始偏移（块之间用 `\n` 拼接）。
  int _blockStartOffset(int index) {
    var offset = 0;
    for (var i = 0; i < index && i < _blocks.length; i++) {
      offset += _blocks[i].raw.length + 1;
    }
    return offset;
  }

  /// 长按渲染块：把该块的正文区间交给宿主去设选区（宿主通常切到原文模式）。
  void _requestSelection(int index) {
    final onSelectRange = widget.onSelectRange;
    if (onSelectRange == null) return;
    if (index < 0 || index >= _blocks.length) return;
    final start = _blockStartOffset(index);
    final raw = _blocks[index].raw;
    onSelectRange(start, raw.isEmpty ? start : start + raw.length);
  }

  Widget _renderedBlock(Widget child) =>
      Align(alignment: Alignment.centerLeft, child: child);

  void _activate(int index, {int? offset}) {
    if (index < 0 || index >= _blocks.length) return;
    _cancelAnchor();
    if (_active == index) {
      if (offset != null) {
        final raw = _blocks[index].raw;
        _activeController.selection = TextSelection.collapsed(
          offset: offset.clamp(0, raw.length),
        );
      }
      _activeFocus.requestFocus();
      return;
    }
    _syncing = true;
    _active = index;
    final raw = _blocks[index].raw;
    _activeController.value = TextEditingValue(
      text: raw,
      selection: TextSelection.collapsed(
        offset: (offset ?? raw.length).clamp(0, raw.length),
      ),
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
    _cancelAnchor();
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

  void _toggleTaskAt(int index, int taskIndex, bool checked) {
    _cancelAnchor();
    final block = _blocks[index];
    final nextRaw = toggleTaskRawAt(block.raw, taskIndex, checked);
    if (nextRaw == block.raw) return;
    _blocks[index] = MarkdownBlock(raw: nextRaw, type: 'task');
    _syncParent();
    setState(() {});
  }

  GlobalKey _blockKeyFor(int index) =>
      _blockKeys.putIfAbsent(index, () => GlobalKey());

  Widget _buildBlock(int index) {
    final block = _blocks[index];
    final active = _active == index;
    final Widget content;
    if (active) {
      content = KeyedSubtree(
        key: _activeEditorKey,
        child: Focus(
          onKeyEvent: _onActiveKeyEvent,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (block.type == 'table')
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    '表格：直接编辑 Markdown 源码（用 | 分列，第二行用 --- 分隔表头）',
                    style: TextStyle(fontSize: 11, color: AppColors.muted),
                  ),
                ),
              TextField(
                controller: _activeController,
                focusNode: _activeFocus,
                maxLines: null,
                minLines: 1,
                keyboardType: TextInputType.multiline,
                style: TextStyle(
                  fontSize: markdownBodyFontSize,
                  height: markdownBodyLineHeight,
                  color: AppColors.ink,
                ),
                decoration: InputDecoration(
                  hintText: _hasContent ? null : '用 Markdown 写点什么…',
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  contentPadding: EdgeInsets.zero,
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
      );
    } else if (block.isTask) {
      // 任务块交给 MarkdownView 自己画列表项与勾选框，尺寸/缩进/基线
      // 与详情页完全同源（B3），多行任务也按同一套行距排列。
      content = _tapToEdit(
        index,
        _renderedBlock(
          MarkdownView(
            data: block.raw,
            selectable: false,
            resolveLocalImage: widget.resolveLocalImage,
            onOpenEntry: widget.onOpenEntry,
            onToggleTask: (taskIndex, checked) =>
                _toggleTaskAt(index, taskIndex, checked),
          ),
        ),
      );
    } else if (_isMarkerOnly(block)) {
      content = _tapToEdit(
        index,
        SizedBox(
          key: ValueKey('marker-placeholder:$index'),
          height: MediaQuery.textScalerOf(context)
              .scale(markerOnlyBlockHeight(block)),
          width: double.infinity,
        ),
        locateCaret: false,
      );
    } else if (block.raw.trim().isEmpty) {
      content = _tapToEdit(
        index,
        SizedBox(
          key: ValueKey('blank-block:$index'),
          height: MediaQuery.textScalerOf(context)
              .scale(markdownBlankLineHeight),
          width: double.infinity,
        ),
        locateCaret: false,
      );
    } else {
      content = _tapToEdit(
        index,
        _renderedBlock(
          MarkdownView(
            data: block.raw,
            selectable: false,
            resolveLocalImage: widget.resolveLocalImage,
            onOpenEntry: widget.onOpenEntry,
          ),
        ),
      );
    }
    return content;
  }

  @override
  Widget build(BuildContext context) {
    final onSelectAll = widget.onSelectAll;
    final Widget body = _buildBody();
    if (onSelectAll == null) return body;
    return Actions(
      actions: <Type, Action<Intent>>{
        SelectAllTextIntent: CallbackAction<SelectAllTextIntent>(
          onInvoke: (intent) {
            onSelectAll();
            return null;
          },
        ),
      },
      child: body,
    );
  }

  Widget _buildBody() {
    if (_blocks.isEmpty) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _addBlock,
        child: SizedBox.expand(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 30),
            child: Align(
              alignment: Alignment.topLeft,
              child: Text(
                '用 Markdown 写点什么…',
                style: TextStyle(fontSize: 16, color: AppColors.muted),
              ),
            ),
          ),
        ),
      );
    }
    final children = <Widget>[];
    var previousBlank = false;
    for (var i = 0; i < _blocks.length; i++) {
      final block = _blocks[i];
      // 每个空行/空格行单独渲染一行高度，连续空行不再折叠（B11）。
      final isBlank = _active != i && block.raw.trim().isEmpty;
      if (children.isNotEmpty && !isBlank && !previousBlank) {
        // 块间距与详情页的 MarkdownView.blockSpacing 同一个值（B3）。
        children.add(const SizedBox(height: MarkdownView.blockSpacing));
      }
      final blockKey = _blockKeyFor(i);
      children.add(KeyedSubtree(key: blockKey, child: _buildBlock(i)));
      previousBlank = isBlank;
    }
    children.add(
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _addBlock,
        child: const SizedBox(height: 64),
      ),
    );
    final list = ListView(
      key: _listKey,
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 30),
      children: children,
    );
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) {
        // 图片异步加载等导致内容高度变化时，保持锚点对齐（B13）。
        if (_anchorPending && _anchorStabilized) _scheduleAnchorAlign();
        return false;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (_anchorPending) {
            final userScrolling =
                (notification is ScrollStartNotification &&
                    notification.dragDetails != null) ||
                (notification is UserScrollNotification &&
                    notification.direction != ScrollDirection.idle);
            if (userScrolling) _cancelAnchor();
          }
          return false;
        },
        child: list,
      ),
    );
  }
}
