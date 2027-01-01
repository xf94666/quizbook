import 'package:material_ui/material_ui.dart';

import '../../app_scope.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../data/models/entry.dart';
import '../../state/entries_controller.dart';
import 'entry_filter_bar.dart';
import 'filter_sheet.dart';

/// 编辑页工具栏「插入文档」使用的选择器：与主页/分享页同一套搜索与筛选，
/// 单选后把条目作为本设备内部链接插入正文。
class EntryLinkPickerPage extends StatefulWidget {
  const EntryLinkPickerPage({super.key, this.excludeEntryId});

  final String? excludeEntryId;

  @override
  State<EntryLinkPickerPage> createState() => _EntryLinkPickerPageState();
}

class _EntryLinkPickerPageState extends State<EntryLinkPickerPage> {
  final TextEditingController _query = TextEditingController();
  EntryFilter _filter = const EntryFilter();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  /// 与主页同一套筛选状态：只影响本页列表，不改主页的筛选。
  void _applyFilter(EntryFilter next) {
    if (_query.text != next.query) _query.text = next.query;
    setState(() => _filter = next);
  }

  void _openFilter(EntriesController entries) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => FilterSheet(
        filter: _filter,
        onChanged: _applyFilter,
        categories: entries.categories,
        tags: entries.tags,
      ),
    );
  }

  List<Entry> _filtered(List<Entry> all) {
    final candidates = all
        .where((entry) => entry.id != widget.excludeEntryId)
        .toList(growable: false);
    return filterEntries(candidates, _filter);
  }

  @override
  Widget build(BuildContext context) {
    final entries = AppScope.of(context).entries;
    final all = entries.all;
    final visible = _filtered(all);
    final hasOther = all.any((entry) => entry.id != widget.excludeEntryId);

    return Scaffold(
      backgroundColor: AppColors.paper,
      appBar: AppBar(
        leading: IconButton(
          tooltip: '返回',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back),
        ),
        title: const Text('插入文档'),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: EntrySearchField(
                fieldKey: const ValueKey('doc-link-search'),
                controller: _query,
                onChanged: (value) =>
                    _applyFilter(_filter.copyWith(query: value)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: EntryFilterBar(
                filter: _filter,
                quickCategories: entries.quickCategories,
                allTags: entries.tags,
                horizontalPadding: 16,
                onChanged: _applyFilter,
                onMore: () => _openFilter(entries),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 6, 18, 2),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  visible.isEmpty
                      ? '没有符合条件的文档'
                      : '找到 ${visible.length} 篇，点一篇插入链接',
                  style: TextStyle(fontSize: 11, color: AppColors.muted),
                ),
              ),
            ),
            Expanded(
              child: visible.isEmpty
                  ? Center(
                      child: Text(
                        hasOther ? '没有符合条件的文档' : '还没有其他文档可以插入',
                        style: TextStyle(fontSize: 13, color: AppColors.muted),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
                      itemCount: visible.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final entry = visible[index];
                        return _EntryPickerRow(
                          key: ValueKey('doc-link-entry:${entry.id}'),
                          entry: entry,
                          onTap: () => Navigator.of(context).pop(entry),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EntryPickerRow extends StatelessWidget {
  const _EntryPickerRow({super.key, required this.entry, required this.onTap});

  final Entry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final meta = [
      formatDateLabel(entry.createdAt),
      if (entry.category.trim().isNotEmpty) entry.category.trim(),
      if (entry.tags.isNotEmpty)
        entry.tags.take(3).map((tag) => '#$tag').join(' '),
    ].join(' · ');
    return Material(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(
                  Icons.article_outlined,
                  size: 20,
                  color: AppColors.accent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppColors.ink,
                      ),
                    ),
                    if (entry.snippet.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        entry.snippet,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.5,
                          color: AppColors.ink2,
                        ),
                      ),
                    ],
                    const SizedBox(height: 5),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: AppColors.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(
                  Icons.chevron_right,
                  size: 19,
                  color: AppColors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
