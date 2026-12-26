import 'package:material_ui/material_ui.dart';

import '../../app_scope.dart';
import '../../core/theme/app_theme.dart';
import '../../state/entries_controller.dart';
import '../../widgets/name_input_dialog.dart';

class FilterSheet extends StatelessWidget {
  const FilterSheet({super.key});

  Future<void> _addTaxonomy(
    BuildContext context,
    EntriesController controller, {
    required bool isTag,
  }) async {
    final label = isTag ? '标签' : '分类';
    final value = await showNameInputDialog(
      context,
      title: '新建$label',
      hint: '$label名称',
      confirmLabel: '创建',
    );
    if (value == null || !context.mounted) return;
    final added = isTag
        ? await controller.createTag(value)
        : await controller.createCategory(value);
    if (added || !context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('这个$label已经存在')));
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context).entries;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.72,
        ),
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          '筛选',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: controller.clearFilters,
                        child: const Text('重置'),
                      ),
                    ],
                  ),
                  const Text(
                    '按分类和标签筛选，可多选。',
                    style: TextStyle(fontSize: 12, color: AppColors.muted),
                  ),
                  const SizedBox(height: 18),
                  _SectionTitle(
                    title: '分类',
                    count: controller.categories.length,
                    onAdd: () =>
                        _addTaxonomy(context, controller, isTag: false),
                  ),
                  const SizedBox(height: 8),
                  if (controller.categories.isEmpty)
                    const Text(
                      '还没有分类，点「新建」添加。',
                      style: TextStyle(fontSize: 12, color: AppColors.muted),
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: controller.categories
                          .map(
                            (category) => _FilterPill(
                              label: category,
                              selected: controller.filter.categories.contains(
                                category,
                              ),
                              onTap: () => controller.toggleCategory(category),
                            ),
                          )
                          .toList(),
                    ),
                  const SizedBox(height: 20),
                  _SectionTitle(
                    title: '标签',
                    count: controller.tags.length,
                    onAdd: () => _addTaxonomy(context, controller, isTag: true),
                  ),
                  const SizedBox(height: 8),
                  if (controller.tags.isEmpty)
                    const Text(
                      '还没有标签，点「新建」添加。',
                      style: TextStyle(fontSize: 12, color: AppColors.muted),
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: controller.tags
                          .map(
                            (tag) => _FilterPill(
                              label: '#$tag',
                              selected: controller.filter.tags.contains(tag),
                              onTap: () => controller.toggleTag(tag),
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
                          side: const BorderSide(color: AppColors.blueBorder),
                        ),
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('完成'),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({
    required this.title,
    required this.count,
    required this.onAdd,
  });

  final String title;
  final int count;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(width: 6),
        Text(
          '$count',
          style: const TextStyle(fontSize: 11, color: AppColors.muted),
        ),
        const Spacer(),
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
                const Icon(Icons.check, size: 14, color: AppColors.accentDeep),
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
