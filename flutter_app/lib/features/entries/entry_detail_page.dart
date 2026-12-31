import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app_scope.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../data/models/entry.dart';
import '../../data/models/library_file.dart';
import '../../widgets/entry_history_sheet.dart';
import '../../widgets/entry_more_menu.dart';
import '../../widgets/markdown_view.dart';
import '../editor/entry_editor_page.dart';
import '../editor/markdown_blocks.dart';
import '../share/share_page.dart';
import '../taxonomy/taxonomy_pickers.dart';

class EntryDetailPage extends StatefulWidget {
  const EntryDetailPage({super.key, required this.entryId});

  final String entryId;

  @override
  State<EntryDetailPage> createState() => _EntryDetailPageState();
}

class _EntryDetailPageState extends State<EntryDetailPage> {
  bool _raw = false;
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _listKey = GlobalKey();
  final GlobalKey _bodyKey = GlobalKey();
  final Map<int, GlobalKey> _bodyBlockKeys = {};

  /// 预览页点任务勾选框后的乐观状态：点击立即生效，保存完成后若没有更新的点击再清空。
  Entry? _optimisticEntry;
  Future<void> _taskSaveQueue = Future<void>.value();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  /// 预览页直接点任务勾选框：基于最新正文（含尚未落盘的前一次点击）切换并排队保存。
  ///
  /// 连续快速点击时，后一次不能再用构建时捕获的旧正文覆盖前一次勾选；
  /// 点击后先更新本地状态，让同一项的再次点击按最新勾选状态取消。
  void _toggleTask(int index, bool checked) {
    final entries = AppScope.of(context).entries;
    Entry? current = _optimisticEntry;
    if (current == null || current.id != widget.entryId) {
      for (final item in entries.all) {
        if (item.id == widget.entryId) {
          current = item;
          break;
        }
      }
    }
    if (current == null) return;
    final next = toggleTaskAtIndex(current.body, index, checked);
    if (next == null || next == current.body) return;
    final now = DateTime.now();
    final history = [
      ...current.history,
      EntryHistory(
        at: now,
        delta: next.length - current.body.length,
        size: next.length,
      ),
    ];
    if (history.length > 60) {
      history.removeRange(0, history.length - 60);
    }
    final updated = current.copyWith(
      body: next,
      updatedAt: now,
      history: history,
    );
    setState(() => _optimisticEntry = updated);
    _taskSaveQueue = _taskSaveQueue.then((_) async {
      try {
        await entries.saveEntry(updated);
      } catch (_) {
        // 保存失败时清掉乐观状态，回退显示已持久化的内容。
      }
      if (!mounted) return;
      if (identical(_optimisticEntry, updated)) {
        setState(() => _optimisticEntry = null);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final entries = AppScope.of(context).entries;
    final files = AppScope.of(context).files;
    return ListenableBuilder(
      listenable: Listenable.merge([entries, files]),
      builder: (context, _) {
        Entry? entry;
        for (final item in entries.all) {
          if (item.id == widget.entryId) {
            entry = item;
            break;
          }
        }
        if (entry == null) {
          return Scaffold(
            backgroundColor: AppColors.paper,
            appBar: AppBar(),
            body: const Center(child: Text('这条内容已经不在了')),
          );
        }
        final pending = _optimisticEntry;
        final shown = pending != null && pending.id == entry.id
            ? pending
            : entry;
        return _DetailBody(
          entry: shown,
          raw: _raw,
          onToggleTask: _toggleTask,
          onToggleRaw: () => setState(() => _raw = !_raw),
          scaffoldKey: _scaffoldKey,
          scrollController: _scrollController,
          listKey: _listKey,
          bodyKey: _bodyKey,
          blockKeys: _bodyBlockKeys,
        );
      },
    );
  }
}

class _DetailBody extends StatelessWidget {
  const _DetailBody({
    required this.entry,
    required this.raw,
    required this.onToggleTask,
    required this.onToggleRaw,
    required this.scaffoldKey,
    required this.scrollController,
    required this.listKey,
    required this.bodyKey,
    required this.blockKeys,
  });

  final Entry entry;
  final bool raw;
  final void Function(int index, bool checked) onToggleTask;
  final VoidCallback onToggleRaw;
  final GlobalKey<ScaffoldState> scaffoldKey;
  final ScrollController scrollController;
  final GlobalKey listKey;
  final GlobalKey bodyKey;
  final Map<int, GlobalKey> blockKeys;

  /// 正文区已滚动比例（0–1）：用于从预览进入编辑时恢复滚动位置（B13）。
  double _contentScrollFraction() {
    if (!scrollController.hasClients) return 0;
    final position = scrollController.position;
    if (position.maxScrollExtent <= 0) return 0;
    final bodyBox = bodyKey.currentContext?.findRenderObject() as RenderBox?;
    final listBox = listKey.currentContext?.findRenderObject() as RenderBox?;
    if (bodyBox == null ||
        listBox == null ||
        !bodyBox.hasSize ||
        !listBox.hasSize) {
      return (position.pixels / position.maxScrollExtent).clamp(0.0, 1.0);
    }
    final bodyTop =
        position.pixels +
        bodyBox.localToGlobal(Offset.zero).dy -
        listBox.localToGlobal(Offset.zero).dy;
    final visibleInBody = position.pixels - bodyTop;
    if (visibleInBody <= 0) return 0;
    final span = bodyBox.size.height - listBox.size.height;
    if (span <= 0) return 0;
    return (visibleInBody / span).clamp(0.0, 1.0);
  }

  /// 视口顶部命中的正文块与块内比例（B13 块锚点）。
  ///
  /// 预览与编辑页的块切分规则一致（都用 [splitMarkdownBlocks]），按块下标准确定位，
  /// 图文混排或换行高度不同也不会像整体比例那样越滚越偏。
  MarkdownScrollAnchor? _contentScrollAnchor() {
    if (!scrollController.hasClients) return null;
    final position = scrollController.position;
    if (position.maxScrollExtent <= 0) return null;
    final listBox = listKey.currentContext?.findRenderObject() as RenderBox?;
    final bodyBox = bodyKey.currentContext?.findRenderObject() as RenderBox?;
    if (listBox == null ||
        bodyBox == null ||
        !listBox.hasSize ||
        !bodyBox.hasSize) {
      return null;
    }
    final viewportTop = listBox.localToGlobal(Offset.zero).dy;
    final bodyTop = bodyBox.localToGlobal(Offset.zero).dy;
    if (viewportTop <= bodyTop + 0.5) return null;
    final blocks = splitMarkdownBlocks(entry.body);
    if (blocks.isEmpty) return null;
    for (var i = 0; i < blocks.length; i++) {
      final box =
          blockKeys[i]?.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached || !box.hasSize) continue;
      final top = box.localToGlobal(Offset.zero).dy;
      final height = box.size.height;
      if (top + height <= viewportTop + 0.5) continue;
      final offset = height <= 0
          ? 0.0
          : ((viewportTop - top) / height).clamp(0.0, 1.0);
      return MarkdownScrollAnchor(
        blockIndex: i,
        blockRaw: blocks[i].raw,
        blockOffset: offset,
      );
    }
    final last = blocks.length - 1;
    return MarkdownScrollAnchor(
      blockIndex: last,
      blockRaw: blocks[last].raw,
      blockOffset: 1,
    );
  }

  void _openEditor(BuildContext context) {
    final anchor = raw ? null : _contentScrollAnchor();
    final fraction = anchor == null ? _contentScrollFraction() : 0.0;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EntryEditorPage(
          entry: entry,
          initialScrollAnchor: anchor,
          initialScrollFraction: fraction,
        ),
      ),
    );
  }

  Future<void> _copyBody(BuildContext context) async {
    final text = entry.body;
    final messenger = ScaffoldMessenger.of(context);
    if (text.trim().isEmpty) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('正文是空的，没有可复制的内容')));
      return;
    }
    await Clipboard.setData(ClipboardData(text: text));
    if (!context.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('已复制全文')));
  }

  Future<void> _jumpToHeading(
    MarkdownHeading heading, {
    bool closeDrawer = false,
  }) async {
    if (closeDrawer) {
      scaffoldKey.currentState?.closeEndDrawer();
      await WidgetsBinding.instance.endOfFrame;
    }
    final key = blockKeys[heading.blockIndex];
    if (key == null) return;
    final ctx = key.currentContext;
    if (ctx == null || !ctx.mounted) return;
    await Scrollable.ensureVisible(
      ctx,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      alignment: 0.05,
    );
  }

  Future<void> _saveCategory(BuildContext context, String category) async {
    final entries = AppScope.of(context).entries;
    await entries.saveEntry(
      entry.copyWith(category: category, updatedAt: DateTime.now()),
    );
  }

  Future<void> _pickCategory(BuildContext context) async {
    final selected = await showCategoryPicker(
      context,
      selected: entry.category,
    );
    if (selected == null || !context.mounted) return;
    if (selected == entry.category) return;
    await _saveCategory(context, selected);
  }

  Future<void> _pickTags(BuildContext context) async {
    final result = await showTagPicker(context, selected: entry.tags.toSet());
    if (result == null || !context.mounted) return;
    final next = result.toList()..sort();
    if (_sameTags(next, entry.tags)) return;
    final entries = AppScope.of(context).entries;
    await entries.saveEntry(
      entry.copyWith(tags: next, updatedAt: DateTime.now()),
    );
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

  /// 详情页直接给当前条目添加本机资料（#21）：Word/PDF 等原件只挂到
  /// linkedFileIds，打开仍交给系统外部应用，不解析正文、不改数据库结构。
  Future<void> _addMaterial(BuildContext context) async {
    try {
      final picked = await FilePicker.pickFiles();
      final paths = picked
          .map((file) => file.path)
          .whereType<String>()
          .toList();
      if (paths.isEmpty || !context.mounted) return;
      final scope = AppScope.of(context);
      final imported = await scope.session.importFilesDetailed(paths);
      if (imported.isEmpty || !context.mounted) return;
      Entry? latest;
      for (final item in scope.entries.all) {
        if (item.id == entry.id) {
          latest = item;
          break;
        }
      }
      if (latest == null) return;
      final nextIds = [...latest.linkedFileIds];
      for (final file in imported) {
        if (!nextIds.contains(file.id)) nextIds.add(file.id);
      }
      if (nextIds.length == latest.linkedFileIds.length) return;
      final now = DateTime.now();
      final history = [
        ...latest.history,
        EntryHistory(at: now, delta: 0, size: latest.body.length),
      ];
      if (history.length > 60) {
        history.removeRange(0, history.length - 60);
      }
      await scope.entries.saveEntry(
        latest.copyWith(
          linkedFileIds: nextIds,
          updatedAt: now,
          history: history,
        ),
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text('已添加 ${imported.length} 份资料')));
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }

  Future<void> _openExternal(BuildContext context) async {
    final files = AppScope.of(context).files;
    LibraryFile? file;
    for (final id in entry.linkedFileIds) {
      for (final item in files.files) {
        if (item.id == id) {
          file = item;
          break;
        }
      }
      if (file != null) break;
    }
    if (file == null) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('关联资料已丢失，无法用其他应用打开')));
      }
      return;
    }
    try {
      await files.open(file);
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }

  Future<void> _delete(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除条目？'),
        content: Text('「${entry.displayTitle}」会移入垃圾站，30 天内可以还原。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await AppScope.of(context).entries.trashEntry(entry.id);
    if (context.mounted) Navigator.of(context).pop();
  }

  Future<void> _togglePin(BuildContext context) async {
    await AppScope.of(context).entries.togglePinned(entry);
  }

  void _share(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SharePage(initialEntryId: entry.id),
      ),
    );
  }

  void _showHistory(BuildContext context) {
    showEntryHistorySheet(context, entry);
  }

  void _openEntryLink(BuildContext context, String entryId) {
    if (entryId == entry.id) {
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

  Widget _buildTocItems(
    List<MarkdownHeading> headings, {
    required bool inDrawer,
  }) {
    return ListView.builder(
      key: ValueKey(inDrawer ? 'toc-list-drawer' : 'toc-list-rail'),
      primary: false,
      padding: const EdgeInsets.symmetric(vertical: 6),
      itemCount: headings.length,
      itemBuilder: (context, index) {
        final heading = headings[index];
        final indent = (heading.level - 1).clamp(0, 5) * 14.0;
        final label = heading.text.trim().isEmpty ? '（无标题）' : heading.text;
        return InkWell(
          key: ValueKey('toc-item:$index'),
          onTap: () => _jumpToHeading(heading, closeDrawer: inDrawer),
          child: Padding(
            padding: EdgeInsets.fromLTRB(16 + indent, 9, 16, 9),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: heading.level <= 2 ? 13 : 12,
                fontWeight: heading.level <= 2
                    ? FontWeight.w600
                    : FontWeight.w400,
                color: AppColors.ink2,
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTocDrawer(BuildContext context, List<MarkdownHeading> headings) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    return Drawer(
      key: const ValueKey('toc-drawer'),
      width: math.min(320, screenWidth * 0.82),
      backgroundColor: AppColors.card,
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
              child: Row(
                children: [
                  Icon(Icons.toc, size: 18, color: AppColors.accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '目录 · ${headings.length}',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('toc-close'),
                    tooltip: '关闭目录',
                    onPressed: () => scaffoldKey.currentState?.closeEndDrawer(),
                    icon: const Icon(Icons.close, size: 19),
                    color: AppColors.muted,
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(child: _buildTocItems(headings, inDrawer: true)),
          ],
        ),
      ),
    );
  }

  Widget _buildTocRail(BuildContext context, List<MarkdownHeading> headings) {
    return Container(
      key: const ValueKey('toc-rail'),
      width: 232,
      decoration: BoxDecoration(
        color: AppColors.card,
        border: Border(left: BorderSide(color: AppColors.line)),
      ),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
              child: Row(
                children: [
                  Icon(Icons.toc, size: 17, color: AppColors.accent),
                  const SizedBox(width: 7),
                  Text(
                    '目录 · ${headings.length}',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(child: _buildTocItems(headings, inDrawer: false)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final files = AppScope.of(context).files;
    final linkedById = <String, LibraryFile>{
      for (final file in files.files) file.id: file,
    };
    final blocks = splitMarkdownBlocks(entry.body);
    for (var i = 0; i < blocks.length; i++) {
      blockKeys.putIfAbsent(i, () => GlobalKey());
    }
    final headings = extractHeadings(entry.body);
    final isWide = MediaQuery.sizeOf(context).width >= 900;
    final showToc = !raw && headings.isNotEmpty;
    return Scaffold(
      key: scaffoldKey,
      endDrawer: showToc && !isWide ? _buildTocDrawer(context, headings) : null,
      backgroundColor: AppColors.paper,
      floatingActionButton: FloatingActionButton(
        heroTag: 'entry-detail-edit',
        tooltip: '编辑',
        onPressed: () => _openEditor(context),
        child: const Icon(Icons.edit_outlined, size: 22),
      ),
      appBar: AppBar(
        leading: IconButton(
          tooltip: '返回',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back),
        ),
        title: const Text('条目'),
        actions: [
          if (showToc && !isWide)
            IconButton(
              key: const ValueKey('detail-toc-button'),
              tooltip: '目录',
              onPressed: () => scaffoldKey.currentState?.openEndDrawer(),
              icon: const Icon(Icons.toc, size: 21),
            ),
          IconButton(
            tooltip: raw ? '原文' : '渲染',
            onPressed: onToggleRaw,
            icon: Icon(raw ? Icons.code : Icons.visibility_outlined, size: 21),
          ),
          EntryMoreMenu(
            pinned: entry.pinned,
            actions: entryMenuActions(
              page: EntryMenuPage.detail,
              hasHistory: entry.history.isNotEmpty,
              hasLinkedFiles: entry.linkedFileIds.isNotEmpty,
            ),
            onSelected: (action) {
              switch (action) {
                case EntryMenuAction.pin:
                  _togglePin(context);
                case EntryMenuAction.edit:
                  _openEditor(context);
                case EntryMenuAction.share:
                  _share(context);
                case EntryMenuAction.copy:
                  _copyBody(context);
                case EntryMenuAction.history:
                  _showHistory(context);
                case EntryMenuAction.openExternal:
                  _openExternal(context);
                case EntryMenuAction.delete:
                  _delete(context);
                case EntryMenuAction.pickTemplate:
                case EntryMenuAction.saveTemplate:
                  break;
              }
            },
          ),
        ],
      ),
      body: Row(
        children: [
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: isWide ? (showToc ? 860 : 1100) : 760,
                ),
                child: ListView(
                  key: listKey,
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 104),
                  children: [
                    Text(
                      entry.displayTitle,
                      key: const ValueKey('detail-title'),
                      style: TextStyle(
                        fontSize: 27,
                        height: 1.3,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                        letterSpacing: -0.5,
                      ),
                    ),
                    if (entry.pinned ||
                        entry.history.isNotEmpty ||
                        entry.linkedFileIds.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          if (entry.pinned) ...[
                            Icon(
                              Icons.push_pin,
                              size: 13,
                              color: AppColors.accentDeep,
                            ),
                            const SizedBox(width: 4),
                          ],
                          if (entry.history.isNotEmpty) ...[
                            if (entry.pinned) const SizedBox(width: 6),
                            Text(
                              entry.history.length == 1 &&
                                      entry.history.first.first
                                  ? '首次写入'
                                  : '编辑 ${entry.history.length} 次',
                              style: TextStyle(
                                fontSize: 11,
                                color: AppColors.muted,
                              ),
                            ),
                          ],
                          if (entry.linkedFileIds.isNotEmpty) ...[
                            const SizedBox(width: 10),
                            Text(
                              '关联资料 ${entry.linkedFileIds.length} 篇',
                              style: TextStyle(
                                fontSize: 11,
                                color: AppColors.muted,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (entry.category.trim().isNotEmpty)
                          _MetaPill(
                            icon: Icons.folder_outlined,
                            label: entry.category,
                            onTap: () => _pickCategory(context),
                          )
                        else
                          _AddMetaPill(
                            key: const ValueKey('detail-add-category'),
                            icon: Icons.folder_outlined,
                            label: '添加分类',
                            onTap: () => _pickCategory(context),
                          ),
                        for (final tag in entry.tags)
                          _TagPill(
                            key: ValueKey('detail-tag-$tag'),
                            label: '#$tag',
                            onTap: () => _pickTags(context),
                          ),
                        if (entry.tags.isEmpty)
                          _AddMetaPill(
                            key: const ValueKey('detail-add-tags'),
                            icon: Icons.local_offer_outlined,
                            label: '添加标签',
                            onTap: () => _pickTags(context),
                          ),
                        _AddMetaPill(
                          key: const ValueKey('detail-add-material'),
                          icon: Icons.attach_file,
                          label: '添加资料',
                          onTap: () => _addMaterial(context),
                        ),
                        _MetaPill(
                          icon: Icons.schedule,
                          label: formatFullDate(entry.updatedAt),
                          onTap: null,
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    const Divider(height: 1),
                    const SizedBox(height: 18),
                    if (entry.linkedFileIds.isNotEmpty) ...[
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final id in entry.linkedFileIds)
                            if (linkedById[id] != null)
                              ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 240,
                                ),
                                child: OutlinedButton.icon(
                                  onPressed: () async {
                                    try {
                                      await files.open(linkedById[id]!);
                                    } catch (error) {
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                              SnackBar(content: Text('$error')),
                                            );
                                      }
                                    }
                                  },
                                  icon: const Icon(Icons.open_in_new, size: 18),
                                  label: Text(
                                    linkedById[id]!.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                            else
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 11,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.paper,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(color: AppColors.line),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.link_off,
                                      size: 15,
                                      color: AppColors.muted,
                                    ),
                                    SizedBox(width: 5),
                                    Text(
                                      '资料已丢失',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: AppColors.muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                        ],
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (entry.body.trim().isEmpty)
                      Padding(
                        padding: EdgeInsets.symmetric(vertical: 30),
                        child: Center(
                          child: Text(
                            entry.linkedFileIds.isEmpty
                                ? '这条还没有正文。'
                                : '原件已作为资料保存，点上方资料可用其他应用（如 WPS）打开。',
                            key: const ValueKey('detail-empty-body-hint'),
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.muted,
                            ),
                          ),
                        ),
                      )
                    else if (raw)
                      MediaQuery(
                        data: MediaQuery.of(context).copyWith(
                          textScaler: TextScaler.linear(
                            AppScope.of(context).settings.bodyFontScale,
                          ),
                        ),
                        child: KeyedSubtree(
                          key: bodyKey,
                          child: SelectableText(
                            entry.body,
                            style: TextStyle(
                              fontSize: 16,
                              height: markdownBodyLineHeight,
                              color: AppColors.ink,
                            ),
                          ),
                        ),
                      )
                    else
                      MediaQuery(
                        data: MediaQuery.of(context).copyWith(
                          textScaler: TextScaler.linear(
                            AppScope.of(context).settings.bodyFontScale,
                          ),
                        ),
                        child: KeyedSubtree(
                          key: bodyKey,
                          child: MarkdownView(
                            data: entry.body,
                            resolveLocalImage: files.localFile,
                            blockKeys: blockKeys,
                            onToggleTask: onToggleTask,
                            onOpenEntry: (entryId) =>
                                _openEntryLink(context, entryId),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (showToc && isWide) _buildTocRail(context, headings),
        ],
      ),
    );
  }
}

class _MetaPill extends StatelessWidget {
  const _MetaPill({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.card,
      shape: StadiumBorder(side: BorderSide(color: AppColors.line)),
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
                style: TextStyle(fontSize: 12, color: AppColors.ink2),
              ),
              if (onTap != null) ...[
                const SizedBox(width: 3),
                Icon(
                  Icons.keyboard_arrow_down,
                  size: 15,
                  color: AppColors.muted,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _TagPill extends StatelessWidget {
  const _TagPill({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.accentSoft,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: AppColors.accentDeep,
            ),
          ),
        ),
      ),
    );
  }
}

class _AddMetaPill extends StatelessWidget {
  const _AddMetaPill({
    super.key,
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
      color: Colors.transparent,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: AppColors.muted),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(fontSize: 12, color: AppColors.muted),
              ),
              const SizedBox(width: 1),
              Icon(Icons.add, size: 14, color: AppColors.muted),
            ],
          ),
        ),
      ),
    );
  }
}
