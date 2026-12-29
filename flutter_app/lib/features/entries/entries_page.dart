import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app_scope.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../data/models/entry.dart';
import '../../data/models/library_file.dart';
import '../../state/entries_controller.dart';
import '../../widgets/entry_history_sheet.dart';
import '../editor/entry_editor_page.dart';
import '../share/share_page.dart';
import 'entry_card.dart';
import 'entry_detail_page.dart';
import 'filter_sheet.dart';

class EntriesPage extends StatefulWidget {
  const EntriesPage({super.key});

  /// 桌面快捷键 Ctrl+F 请求打开并聚焦搜索框。
  static final ValueNotifier<int> focusSearchRequest = ValueNotifier<int>(0);

  /// 桌面菜单「文件 → 导入文件」请求打开文件选择器。
  static final ValueNotifier<int> importFileRequest = ValueNotifier<int>(0);

  @override
  State<EntriesPage> createState() => _EntriesPageState();
}

class _EntriesPageState extends State<EntriesPage> {
  final TextEditingController _searchController = TextEditingController();
  bool _searchOpen = false;
  bool _dragging = false;

  bool get _desktopDropSupported =>
      Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  @override
  void initState() {
    super.initState();
    EntriesPage.focusSearchRequest.addListener(_onFocusSearchRequest);
    EntriesPage.importFileRequest.addListener(_onImportFileRequest);
  }

  @override
  void dispose() {
    EntriesPage.focusSearchRequest.removeListener(_onFocusSearchRequest);
    EntriesPage.importFileRequest.removeListener(_onImportFileRequest);
    _searchController.dispose();
    super.dispose();
  }

  void _onFocusSearchRequest() {
    if (!mounted) return;
    if (!_searchOpen) setState(() => _searchOpen = true);
  }

  void _onImportFileRequest() {
    if (!mounted) return;
    _pickFiles();
  }

  void _openEditor([Entry? entry]) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => EntryEditorPage(entry: entry)),
    );
  }

  void _openDetail(Entry entry) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EntryDetailPage(entryId: entry.id),
      ),
    );
  }

  void _share(Entry entry) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SharePage(initialEntryId: entry.id),
      ),
    );
  }

  Future<void> _delete(Entry entry) async {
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
    if (confirmed != true || !mounted) return;
    await AppScope.of(context).entries.trashEntry(entry.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('已移入垃圾站')));
  }

  Future<void> _togglePin(Entry entry) async {
    await AppScope.of(context).entries.togglePinned(entry);
  }

  Future<void> _copyBody(Entry entry) async {
    final text = entry.body;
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

  void _showHistory(Entry entry) {
    showEntryHistorySheet(context, entry);
  }

  Future<void> _openExternal(Entry entry) async {
    final scope = AppScope.of(context);
    LibraryFile? file;
    for (final id in entry.linkedFileIds) {
      for (final item in scope.files.files) {
        if (item.id == id) {
          file = item;
          break;
        }
      }
      if (file != null) break;
    }
    if (file == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('关联资料已丢失，无法用其他应用打开')),
        );
      }
      return;
    }
    try {
      await scope.files.open(file);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }

  Future<void> _pickFiles() async {
    try {
      final picked = await FilePicker.pickFiles();
      final paths = picked
          .map((file) => file.path)
          .whereType<String>()
          .toList();
      if (paths.isEmpty || !mounted) return;
      await _importPaths(paths);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('导入失败：$error')));
    }
  }

  Future<void> _importPaths(List<String> paths) async {
    if (paths.isEmpty || !mounted) return;
    try {
      final result = await AppScope.of(
        context,
      ).session.importDocumentsDetailed(paths);
      if (!mounted) return;
      final extra = result.errors.isEmpty ? '' : '（${result.errors.first}）';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('${result.label}$extra')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('导入失败：$error')));
    }
  }

  void _toggleSearch() {
    setState(() => _searchOpen = !_searchOpen);
    if (!_searchOpen) {
      _searchController.clear();
      AppScope.of(context).entries.clearQuery();
    }
  }

  void _openFilter() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const FilterSheet(),
    );
  }

  Widget _wrapDropTarget(Widget child) {
    if (!_desktopDropSupported) return child;
    return DropTarget(
      enable: true,
      onDragEntered: (_) {
        if (mounted && !_dragging) setState(() => _dragging = true);
      },
      onDragExited: (_) {
        if (mounted && _dragging) setState(() => _dragging = false);
      },
      onDragDone: (details) {
        if (mounted && _dragging) setState(() => _dragging = false);
        final paths = details.files
            .map((file) => file.path)
            .where((path) => path.isNotEmpty)
            .toList();
        _importPaths(paths);
      },
      child: Stack(
        children: [
          child,
          if (_dragging)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  key: const ValueKey('entries-drop-overlay'),
                  color: AppColors.accentDeep.withValues(alpha: 0.12),
                  alignment: Alignment.center,
                  child: Container(
                    margin: const EdgeInsets.all(24),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 20,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.card,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: AppColors.accent, width: 2),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.file_download_outlined,
                          size: 34,
                          color: AppColors.accentDeep,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '松开导入文档',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Markdown 生成普通条目，其他文件作为资料并可外部打开',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context).entries;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final contentMaxWidth = screenWidth >= 900 ? 1100.0 : 760.0;
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton(
        heroTag: 'entries-fab',
        tooltip: '新建条目',
        onPressed: () => _openEditor(),
        child: const Icon(Icons.add, size: 26),
      ),
      body: _wrapDropTarget(
        SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: contentMaxWidth),
              child: ListenableBuilder(
              listenable: controller,
              builder: (context, _) {
                final visible = controller.visible;
                return RefreshIndicator(
                  color: AppColors.accent,
                  onRefresh: controller.load,
                  child: CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverToBoxAdapter(
                        child: _buildHeader(controller, visible),
                      ),
                      SliverToBoxAdapter(child: _buildFilterBar(controller)),
                      if (controller.loading)
                        const SliverFillRemaining(
                          hasScrollBody: false,
                          child: Center(
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      else if (controller.error != null)
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: _ErrorState(
                            message: controller.error!,
                            onRetry: controller.load,
                          ),
                        )
                      else if (visible.isEmpty)
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: _EmptyState(
                            filtered: controller.filter.isActive,
                            hasEntries: controller.all.isNotEmpty,
                            onNew: () => _openEditor(),
                            onClear: controller.clearFilters,
                          ),
                        )
                      else
                        ..._buildGroups(controller, visible),
                      const SliverToBoxAdapter(child: SizedBox(height: 96)),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildHeader(EntriesController controller, List<Entry> visible) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 12, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '条目',
                  style: TextStyle(
                    fontSize: 30,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                    letterSpacing: -0.7,
                  ),
                ),
              ),
              IconButton(
                tooltip: '导入文件',
                onPressed: _pickFiles,
                icon: Icon(Icons.attach_file, color: AppColors.ink2),
              ),
              IconButton(
                tooltip: _searchOpen ? '关闭搜索' : '搜索',
                onPressed: _toggleSearch,
                icon: Icon(
                  _searchOpen ? Icons.close : Icons.search,
                  color: AppColors.ink2,
                ),
              ),
              _FilterButton(
                active: controller.filter.tags.isNotEmpty,
                onTap: _openFilter,
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            controller.loading ? '正在读取…' : '${visible.length} 条 · 按更新时间',
            style: TextStyle(fontSize: 12, color: AppColors.muted),
          ),
          if (_searchOpen) ...[
            const SizedBox(height: 14),
            TextField(
              controller: _searchController,
              autofocus: true,
              onChanged: controller.setQuery,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: '搜索标题、正文、分类或标签',
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _searchController.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: '清空',
                        onPressed: () {
                          _searchController.clear();
                          controller.clearQuery();
                          setState(() {});
                        },
                        icon: const Icon(Icons.close, size: 18),
                      ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFilterBar(EntriesController controller) {
    final selected = controller.filter.categories;
    final leading = controller.quickCategories.take(4).toList();
    final shown = <String>[
      ...leading,
      ...selected.where((category) => !leading.contains(category)),
    ];
    if (shown.isEmpty && controller.tags.isEmpty) {
      return const SizedBox(height: 12);
    }
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 2),
      child: SizedBox(
        height: 38,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          children: [
            _CategoryPill(
              label: '全部',
              selected: !controller.filter.isActive,
              onTap: controller.clearFilters,
            ),
            for (final category in shown) ...[
              const SizedBox(width: 7),
              _CategoryPill(
                label: category,
                selected: selected.contains(category),
                onTap: () => controller.toggleCategory(category),
              ),
            ],
            for (final tag in controller.filter.tags) ...[
              const SizedBox(width: 7),
              _CategoryPill(
                label: '#$tag',
                selected: true,
                onTap: () => controller.toggleTag(tag),
              ),
            ],
            const SizedBox(width: 7),
            _MoreFilterButton(
              active: controller.filter.tags.isNotEmpty,
              count: controller.filter.tags.length,
              onTap: _openFilter,
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildGroups(EntriesController controller, List<Entry> visible) {
    final pinned = visible.where((entry) => entry.pinned).toList();
    final rest = visible.where((entry) => !entry.pinned).toList();
    final groups = <String, List<Entry>>{};
    for (final entry in rest) {
      groups.putIfAbsent(dateKey(entry.updatedAt), () => []).add(entry);
    }
    final widgets = <Widget>[];
    if (pinned.isNotEmpty) {
      widgets.add(
        SliverToBoxAdapter(child: _PinnedHeader(count: pinned.length)),
      );
      widgets.add(_entrySliver(pinned));
    }
    for (final group in groups.entries) {
      widgets.add(
        SliverToBoxAdapter(
          child: _DateHeader(
            label: formatDateLabelFromKey(group.key),
            count: group.value.length,
          ),
        ),
      );
      widgets.add(_entrySliver(group.value));
    }
    return widgets;
  }

  Widget _entrySliver(List<Entry> entries) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      sliver: SliverList.builder(
        itemCount: entries.length,
        itemBuilder: (context, index) {
          final entry = entries[index];
          return EntryCard(
            entry: entry,
            onTap: () => _openDetail(entry),
            onEdit: () => _openEditor(entry),
            onDelete: () => _delete(entry),
            onPin: () => _togglePin(entry),
            onShare: () => _share(entry),
            onCopy: () => _copyBody(entry),
            onShowHistory: () => _showHistory(entry),
            onOpenExternal: entry.linkedFileIds.isEmpty
                ? null
                : () => _openExternal(entry),
          );
        },
      ),
    );
  }
}

class _FilterButton extends StatelessWidget {
  const _FilterButton({required this.active, required this.onTap});

  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        IconButton(
          tooltip: '筛选',
          onPressed: onTap,
          icon: Icon(
            Icons.tune,
            color: active ? AppColors.accentDeep : AppColors.ink2,
          ),
        ),
        if (active)
          Positioned(
            right: 9,
            top: 8,
            child: Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: AppColors.accentDeep,
                shape: BoxShape.circle,
              ),
            ),
          ),
      ],
    );
  }
}

class _MoreFilterButton extends StatelessWidget {
  const _MoreFilterButton({
    required this.active,
    required this.count,
    required this.onTap,
  });

  final bool active;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Tooltip(
        message: '更多筛选',
        child: Material(
          color: active ? AppColors.blueFill2 : AppColors.card,
          shape: StadiumBorder(
            side: BorderSide(
              color: active ? AppColors.blueBorder : AppColors.line,
            ),
          ),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: onTap,
            child: SizedBox(
              width: 34,
              height: 34,
              child: Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  Icon(
                    Icons.tune,
                    size: 17,
                    color: active ? AppColors.accentDeep : AppColors.ink2,
                  ),
                  if (active)
                    Positioned(
                      right: 2,
                      top: 2,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.accentDeep,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '$count',
                          style: TextStyle(
                            fontSize: 8,
                            height: 1.2,
                            fontWeight: FontWeight.w700,
                            color: AppColors.paper,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CategoryPill extends StatelessWidget {
  const _CategoryPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Material(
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
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? AppColors.accentDeep : AppColors.ink2,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PinnedHeader extends StatelessWidget {
  const _PinnedHeader({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 9),
      child: Row(
        children: [
          Icon(Icons.push_pin, size: 14, color: AppColors.accentDeep),
          const SizedBox(width: 6),
          Text(
            '置顶',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.accentDeep,
            ),
          ),
          const SizedBox(width: 7),
          Text(
            '$count',
            style: TextStyle(fontSize: 11, color: AppColors.muted),
          ),
          const SizedBox(width: 10),
          const Expanded(child: Divider(height: 1)),
        ],
      ),
    );
  }
}

class _DateHeader extends StatelessWidget {
  const _DateHeader({required this.label, required this.count});

  final String label;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 9),
      child: Row(
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: AppColors.accent,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.ink2,
            ),
          ),
          const SizedBox(width: 7),
          Text(
            '$count',
            style: TextStyle(fontSize: 11, color: AppColors.muted),
          ),
          const SizedBox(width: 10),
          const Expanded(child: Divider(height: 1)),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.filtered,
    required this.hasEntries,
    required this.onNew,
    required this.onClear,
  });

  final bool filtered;
  final bool hasEntries;
  final VoidCallback onNew;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final title = filtered ? '没有匹配的条目' : '还没有条目';
    final text = filtered ? '换个关键词，或清除分类和标签筛选。' : '把资料、记录和想法放在同一条时间轴里。';
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 40, 28, 80),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: AppColors.accentSoft,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.article_outlined,
              size: 32,
              color: AppColors.accent,
            ),
          ),
          const SizedBox(height: 18),
          Text(
            title,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w600,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: AppColors.muted),
          ),
          const SizedBox(height: 22),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.blueFill,
              foregroundColor: AppColors.accentDeep,
              elevation: 0,
              minimumSize: const Size(150, 44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: AppColors.blueBorder),
              ),
            ),
            onPressed: filtered && hasEntries ? onClear : onNew,
            child: Text(filtered && hasEntries ? '清除筛选' : '写第一条'),
          ),
        ],
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.error_outline, size: 32, color: AppColors.danger),
          const SizedBox(height: 12),
          const Text(
            '读取失败',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: AppColors.muted),
          ),
          const SizedBox(height: 18),
          OutlinedButton(onPressed: onRetry, child: const Text('重试')),
        ],
      ),
    );
  }
}
