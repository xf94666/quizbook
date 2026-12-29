import 'package:material_ui/material_ui.dart';

import '../../app_scope.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../data/models/entry.dart';

/// 编辑页工具栏「插入文档」使用的选择器：类似分享页，支持搜索与分类筛选，
/// 单选后把条目作为本设备内部链接插入正文。
class EntryLinkPickerPage extends StatefulWidget {
  const EntryLinkPickerPage({super.key, this.excludeEntryId});

  final String? excludeEntryId;

  @override
  State<EntryLinkPickerPage> createState() => _EntryLinkPickerPageState();
}

class _EntryLinkPickerPageState extends State<EntryLinkPickerPage> {
  final TextEditingController _query = TextEditingController();
  String _category = '';

  @override
  void initState() {
    super.initState();
    _query.addListener(_onQueryChanged);
  }

  @override
  void dispose() {
    _query
      ..removeListener(_onQueryChanged)
      ..dispose();
    super.dispose();
  }

  void _onQueryChanged() {
    if (mounted) setState(() {});
  }

  List<Entry> _filtered(List<Entry> all) {
    final query = _query.text.trim().toLowerCase();
    return all.where((entry) {
      if (entry.id == widget.excludeEntryId) return false;
      if (_category.isNotEmpty && entry.category != _category) return false;
      if (query.isEmpty) return true;
      final haystack =
          '${entry.title}\n${entry.body}\n${entry.category}\n${entry.tags.join(' ')}'
              .toLowerCase();
      return haystack.contains(query);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final entries = AppScope.of(context).entries;
    final all = entries.all;
    final visible = _filtered(all);
    final hasOther = all.any((entry) => entry.id != widget.excludeEntryId);
    final categories = entries.categories;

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
              child: TextField(
                key: const ValueKey('doc-link-search'),
                controller: _query,
                decoration: InputDecoration(
                  hintText: '搜索标题、正文、分类、标签',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  suffixIcon: _query.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: '清空搜索',
                          onPressed: _query.clear,
                          icon: const Icon(Icons.close, size: 18),
                        ),
                  isDense: true,
                  filled: true,
                  fillColor: AppColors.card,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: AppColors.line),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: AppColors.line),
                  ),
                ),
              ),
            ),
            if (categories.isNotEmpty)
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    _CategoryChip(
                      key: const ValueKey('doc-link-category:'),
                      label: '全部',
                      selected: _category.isEmpty,
                      onTap: () => setState(() => _category = ''),
                    ),
                    for (final category in categories)
                      _CategoryChip(
                        key: ValueKey('doc-link-category:$category'),
                        label: category,
                        selected: _category == category,
                        onTap: () => setState(() => _category = category),
                      ),
                  ],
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

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: selected ? AppColors.accentSoft : AppColors.card,
        shape: StadiumBorder(
          side: BorderSide(color: selected ? AppColors.accent : AppColors.line),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: selected ? AppColors.accentDeep : AppColors.ink2,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
