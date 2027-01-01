import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../state/entries_controller.dart';

/// 统一的条目搜索框（带清空按钮）：主页、分享页与插入文档选择器共用。
class EntrySearchField extends StatefulWidget {
  const EntrySearchField({
    super.key,
    required this.controller,
    this.onChanged,
    this.autofocus = false,
    this.fieldKey,
  });

  final TextEditingController controller;
  final ValueChanged<String>? onChanged;
  final bool autofocus;
  final Key? fieldKey;

  @override
  State<EntrySearchField> createState() => _EntrySearchFieldState();
}

class _EntrySearchFieldState extends State<EntrySearchField> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onTextChanged);
  }

  @override
  void didUpdateWidget(covariant EntrySearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onTextChanged);
      widget.controller.addListener(_onTextChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTextChanged);
    super.dispose();
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: widget.fieldKey,
      controller: widget.controller,
      autofocus: widget.autofocus,
      onChanged: widget.onChanged,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: '搜索标题、正文、分类或标签',
        prefixIcon: const Icon(Icons.search, size: 20),
        suffixIcon: widget.controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: '清空',
                onPressed: () {
                  widget.controller.clear();
                  widget.onChanged?.call('');
                },
                icon: const Icon(Icons.close, size: 18),
              ),
      ),
    );
  }
}

/// 统一的筛选条：全部 + 常用分类（最多 4 个）+ 已选分类/标签 + 更多筛选。
///
/// 与主页一致，不再把全部分类平铺出来；标签与其余分类在「更多筛选」面板中选择。
class EntryFilterBar extends StatelessWidget {
  const EntryFilterBar({
    super.key,
    required this.filter,
    required this.quickCategories,
    required this.allTags,
    required this.onChanged,
    required this.onMore,
    this.horizontalPadding = 20,
  });

  final EntryFilter filter;
  final List<String> quickCategories;
  final List<String> allTags;
  final ValueChanged<EntryFilter> onChanged;
  final VoidCallback onMore;
  final double horizontalPadding;

  void _toggleCategory(String category) {
    final next = Set<String>.from(filter.categories);
    if (!next.add(category)) next.remove(category);
    onChanged(filter.copyWith(categories: next));
  }

  void _toggleTag(String tag) {
    final next = Set<String>.from(filter.tags);
    if (!next.add(tag)) next.remove(tag);
    onChanged(filter.copyWith(tags: next));
  }

  @override
  Widget build(BuildContext context) {
    final leading = quickCategories.take(4).toList();
    final shown = <String>[
      ...leading,
      ...filter.categories.where((category) => !leading.contains(category)),
    ];
    if (shown.isEmpty && allTags.isEmpty) {
      return const SizedBox(height: 12);
    }
    return SizedBox(
      height: 38,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
        children: [
          _FilterPill(
            key: const ValueKey('entry-filter-all'),
            label: '全部',
            selected: !filter.isActive,
            onTap: () => onChanged(const EntryFilter()),
          ),
          for (final category in shown) ...[
            const SizedBox(width: 7),
            _FilterPill(
              key: ValueKey('entry-filter-category:$category'),
              label: category,
              selected: filter.categories.contains(category),
              onTap: () => _toggleCategory(category),
            ),
          ],
          for (final tag in filter.tags) ...[
            const SizedBox(width: 7),
            _FilterPill(
              key: ValueKey('entry-filter-tag:$tag'),
              label: '#$tag',
              selected: true,
              onTap: () => _toggleTag(tag),
            ),
          ],
          const SizedBox(width: 7),
          _MoreFilterButton(
            active: filter.tags.isNotEmpty,
            count: filter.tags.length,
            onTap: onMore,
          ),
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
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
