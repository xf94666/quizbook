import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../state/entries_controller.dart';
import '../../widgets/name_input_dialog.dart';

/// 分类 + 标签多选筛选面板。
///
/// 两种用法：
/// - 主页：传 [controller]，直接读写 [EntriesController.filter]，并允许「新建」分类/标签；
/// - 选择页（分享、插入文档）：传 [filter] + [onChanged] + [categories] + [tags]，
///   只改调用方自己的局部筛选状态，不影响主页筛选，也不提供「新建」。
class FilterSheet extends StatefulWidget {
  const FilterSheet({
    super.key,
    this.controller,
    this.filter,
    this.onChanged,
    this.categories = const [],
    this.tags = const [],
  }) : assert(controller != null || filter != null);

  final EntriesController? controller;
  final EntryFilter? filter;
  final ValueChanged<EntryFilter>? onChanged;
  final List<String> categories;
  final List<String> tags;

  @override
  State<FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<FilterSheet> {
  EntryFilter? _local;

  bool get _usesController => widget.controller != null;

  @override
  void initState() {
    super.initState();
    _local = widget.filter;
    widget.controller?.addListener(_onControllerChanged);
  }

  @override
  void dispose() {
    widget.controller?.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});
  }

  EntryFilter get _filter => widget.controller?.filter ?? _local!;

  List<String> get _categories =>
      widget.controller?.categories ?? widget.categories;

  List<String> get _tags => widget.controller?.tags ?? widget.tags;

  void _toggleCategory(String category) {
    final controller = widget.controller;
    if (controller != null) {
      controller.toggleCategory(category);
      return;
    }
    final next = Set<String>.from(_local!.categories);
    if (!next.add(category)) next.remove(category);
    setState(() => _local = _local!.copyWith(categories: next));
    widget.onChanged?.call(_local!);
  }

  void _toggleTag(String tag) {
    final controller = widget.controller;
    if (controller != null) {
      controller.toggleTag(tag);
      return;
    }
    final next = Set<String>.from(_local!.tags);
    if (!next.add(tag)) next.remove(tag);
    setState(() => _local = _local!.copyWith(tags: next));
    widget.onChanged?.call(_local!);
  }

  void _reset() {
    final controller = widget.controller;
    if (controller != null) {
      controller.clearFilters();
      return;
    }
    setState(() => _local = const EntryFilter());
    widget.onChanged?.call(_local!);
  }

  Future<void> _addTaxonomy({required bool isTag}) async {
    final controller = widget.controller;
    if (controller == null) return;
    final label = isTag ? '标签' : '分类';
    final value = await showNameInputDialog(
      context,
      title: '新建$label',
      hint: '$label名称',
      confirmLabel: '创建',
    );
    if (value == null || !mounted) return;
    final added = isTag
        ? await controller.createTag(value)
        : await controller.createCategory(value);
    if (added || !mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('这个$label已经存在')));
  }

  @override
  Widget build(BuildContext context) {
    final allowCreate = _usesController;
    final categories = _categories;
    final tags = _tags;
    final filter = _filter;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.72,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '筛选',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                  TextButton(onPressed: _reset, child: const Text('重置')),
                ],
              ),
              Text(
                '按分类和标签筛选，可多选。',
                style: TextStyle(fontSize: 12, color: AppColors.muted),
              ),
              const SizedBox(height: 18),
              _SectionTitle(
                title: '分类',
                count: categories.length,
                onAdd: allowCreate ? () => _addTaxonomy(isTag: false) : null,
              ),
              const SizedBox(height: 8),
              if (categories.isEmpty)
                Text(
                  allowCreate ? '还没有分类，点「新建」添加。' : '还没有分类。',
                  style: TextStyle(fontSize: 12, color: AppColors.muted),
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: categories
                      .map(
                        (category) => _FilterPill(
                          key: ValueKey('filter-sheet-category:$category'),
                          label: category,
                          selected: filter.categories.contains(category),
                          onTap: () => _toggleCategory(category),
                        ),
                      )
                      .toList(),
                ),
              const SizedBox(height: 20),
              _SectionTitle(
                title: '标签',
                count: tags.length,
                onAdd: allowCreate ? () => _addTaxonomy(isTag: true) : null,
              ),
              const SizedBox(height: 8),
              if (tags.isEmpty)
                Text(
                  allowCreate ? '还没有标签，点「新建」添加。' : '还没有标签。',
                  style: TextStyle(fontSize: 12, color: AppColors.muted),
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: tags
                      .map(
                        (tag) => _FilterPill(
                          key: ValueKey('filter-sheet-tag:$tag'),
                          label: '#$tag',
                          selected: filter.tags.contains(tag),
                          onTap: () => _toggleTag(tag),
                        ),
                      )
                      .toList(),
                ),
              const SizedBox(height: 24),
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
                      side: BorderSide(color: AppColors.blueBorder),
                    ),
                  ),
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('完成'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, required this.count, this.onAdd});

  final String title;
  final int count;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(width: 6),
        Text('$count', style: TextStyle(fontSize: 11, color: AppColors.muted)),
        const Spacer(),
        if (onAdd != null)
          TextButton(
            onPressed: onAdd,
            style: TextButton.styleFrom(
              minimumSize: const Size(44, 32),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('新建'),
          ),
      ],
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
    return Material(
      color: selected ? AppColors.blueFill2 : AppColors.paper,
      shape: StadiumBorder(
        side: BorderSide(
          color: selected ? AppColors.blueBorder : AppColors.line,
        ),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected) ...[
                Icon(Icons.check, size: 14, color: AppColors.accentDeep),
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
