import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app_scope.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../data/models/entry.dart';
import '../../data/models/library_file.dart';
import '../../widgets/markdown_view.dart';
import '../../widgets/entry_more_menu.dart';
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
  bool _tocExpanded = false;
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _listKey = GlobalKey();
  final GlobalKey _bodyKey = GlobalKey();
  final Map<int, GlobalKey> _bodyBlockKeys = {};

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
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
        return _DetailBody(
          entry: entry,
          raw: _raw,
          onToggleRaw: () => setState(() => _raw = !_raw),
          tocExpanded: _tocExpanded,
          onToggleToc: () => setState(() => _tocExpanded = !_tocExpanded),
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
    required this.onToggleRaw,
    required this.tocExpanded,
    required this.onToggleToc,
    required this.scrollController,
    required this.listKey,
    required this.bodyKey,
    required this.blockKeys,
  });

  final Entry entry;
  final bool raw;
  final VoidCallback onToggleRaw;
  final bool tocExpanded;
  final VoidCallback onToggleToc;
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
    if (bodyBox == null || listBox == null || !bodyBox.hasSize || !listBox.hasSize) {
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

  Future<void> _jumpToHeading(MarkdownHeading heading) async {
    final key = blockKeys[heading.blockIndex];
    if (key == null) return;
    if (tocExpanded) {
      onToggleToc();
      await WidgetsBinding.instance.endOfFrame;
    }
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

  /// 查看页直接点任务勾选框：切换正文里第 index 个任务项并保存。
  Future<void> _toggleTask(BuildContext context, int index, bool checked) async {
    final next = toggleTaskAtIndex(entry.body, index, checked);
    if (next == null || next == entry.body) return;
    final now = DateTime.now();
    final history = [
      ...entry.history,
      EntryHistory(
        at: now,
        delta: next.length - entry.body.length,
        size: next.length,
      ),
    ];
    if (history.length > 60) {
      history.removeRange(0, history.length - 60);
    }
    await AppScope.of(context).entries.saveEntry(
      entry.copyWith(body: next, updatedAt: now, history: history),
    );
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
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('关联资料已丢失，无法用其他应用打开')),
        );
      }
      return;
    }
    try {
      await files.open(file);
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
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
    final list = entry.history.reversed.toList();
    showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '编辑历史 · ${list.length} 次',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 12),
              if (list.isEmpty)
                Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    '还没有编辑历史。',
                    style: TextStyle(fontSize: 13, color: AppColors.muted),
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final item = list[index];
                      final delta = item.first
                          ? '首次写入'
                          : item.delta == 0
                          ? '无变化'
                          : '${item.delta > 0 ? '+' : ''}${item.delta} 字';
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          delta,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: AppColors.ink,
                          ),
                        ),
                        subtitle: Text(
                          '${formatFullDate(item.at)} · 共 ${item.size} 字',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.muted,
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildToc(BuildContext context, List<MarkdownHeading> headings) {
    final expanded = tocExpanded;
    return Container(
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            key: const ValueKey('toc-toggle'),
            borderRadius: BorderRadius.circular(12),
            onTap: onToggleToc,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              child: Row(
                children: [
                  Icon(Icons.toc, size: 17, color: AppColors.accent),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      '目录（${headings.length}）',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.ink2,
                      ),
                    ),
                  ),
                  Icon(
                    expanded ? Icons.expand_less : Icons.expand_more,
                    size: 18,
                    color: AppColors.muted,
                  ),
                ],
              ),
            ),
          ),
          if (expanded) ...[
            const Divider(height: 1),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.4,
              ),
              child: ListView.builder(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 4),
                itemCount: headings.length,
                itemBuilder: (context, index) {
                  final heading = headings[index];
                  final indent = (heading.level - 1).clamp(0, 5) * 14.0;
                  final label = heading.text.trim().isEmpty
                      ? '（无标题）'
                      : heading.text;
                  return InkWell(
                    key: ValueKey('toc-item:$index'),
                    onTap: () => _jumpToHeading(heading),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(12 + indent, 7, 12, 7),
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
              ),
            ),
          ],
        ],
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
    return Scaffold(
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
          IconButton(
            tooltip: raw ? '原文' : '渲染',
            onPressed: onToggleRaw,
            icon: Icon(raw ? Icons.code : Icons.visibility_outlined, size: 21),
          ),
          EntryMoreMenu(
            pinned: entry.pinned,
            showHistory: entry.history.isNotEmpty,
            showCopy: true,
            showOpenExternal: entry.linkedFileIds.isNotEmpty,
            onSelected: (value) {
              if (value == 'pin') _togglePin(context);
              if (value == 'edit') _openEditor(context);
              if (value == 'share') _share(context);
              if (value == 'copy') _copyBody(context);
              if (value == 'history') _showHistory(context);
              if (value == 'open_external') _openExternal(context);
              if (value == 'delete') _delete(context);
            },
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width >= 900 ? 1100 : 760),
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
                        entry.history.length == 1 && entry.history.first.first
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
                          constraints: const BoxConstraints(maxWidth: 240),
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              try {
                                await files.open(linkedById[id]!);
                              } catch (error) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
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
              if (!raw && headings.isNotEmpty) ...[
                _buildToc(context, headings),
                const SizedBox(height: 12),
              ],
              if (entry.body.trim().isEmpty)
                Padding(
                  padding: EdgeInsets.symmetric(vertical: 30),
                  child: Center(
                    child: Text(
                      '这条还没有正文。',
                      style: TextStyle(fontSize: 13, color: AppColors.muted),
                    ),
                  ),
                )
              else if (raw)
                KeyedSubtree(
                  key: bodyKey,
                  child: SelectableText(
                    entry.body,
                    style: TextStyle(
                      fontSize: 16,
                      height: markdownBodyLineHeight,
                      color: AppColors.ink,
                    ),
                  ),
                )
              else
                KeyedSubtree(
                  key: bodyKey,
                  child: MarkdownView(
                    data: entry.body,
                    resolveLocalImage: files.localFile,
                    blockKeys: blockKeys,
                    onToggleTask: (index, checked) =>
                        _toggleTask(context, index, checked),
                  ),
                ),
              ],
          ),
        ),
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
  const _TagPill({
    super.key,
    required this.label,
    required this.onTap,
  });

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
