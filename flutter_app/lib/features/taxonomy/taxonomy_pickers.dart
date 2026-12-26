import 'package:material_ui/material_ui.dart';

import '../../app_scope.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/name_input_dialog.dart';

Future<String?> showCategoryPicker(
  BuildContext context, {
  required String selected,
  bool allowEmpty = true,
}) async {
  final controller = AppScope.of(context).entries;
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) {
      Future<void> create() async {
        final name = await showNameInputDialog(
          sheetContext,
          title: '新建分类',
          hint: '分类名称',
          confirmLabel: '创建',
        );
        if (name == null || !sheetContext.mounted) return;
        await controller.createCategory(name);
        if (sheetContext.mounted) Navigator.of(sheetContext).pop(name);
      }

      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      '分类',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                  TextButton(onPressed: create, child: const Text('新建')),
                ],
              ),
              const SizedBox(height: 8),
              if (controller.categories.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    '还没有分类，点「新建」添加。',
                    style: TextStyle(fontSize: 12, color: AppColors.muted),
                  ),
                )
              else
                Flexible(
                  child: SingleChildScrollView(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (allowEmpty)
                          _PickerPill(
                            label: '未分类',
                            selected: selected.trim().isEmpty,
                            onTap: () => Navigator.of(sheetContext).pop(''),
                          ),
                        ...controller.categories.map(
                          (category) => _PickerPill(
                            label: category,
                            selected: selected == category,
                            onTap: () =>
                                Navigator.of(sheetContext).pop(category),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

Future<Set<String>?> showTagPicker(
  BuildContext context, {
  required Set<String> selected,
}) async {
  final controller = AppScope.of(context).entries;
  final result = <String>{...selected};
  return showModalBottomSheet<Set<String>>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) {
      return StatefulBuilder(
        builder: (context, setSheetState) {
          Future<void> create() async {
            final name = await showNameInputDialog(
              context,
              title: '新建标签',
              hint: '标签名称',
              confirmLabel: '创建',
            );
            if (name == null || !context.mounted) return;
            await controller.createTag(name);
            setSheetState(() => result.add(name));
          }

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          '标签',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                      ),
                      TextButton(onPressed: create, child: const Text('新建')),
                    ],
                  ),
                  if (controller.tags.isEmpty && result.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        '还没有标签，点「新建」添加。',
                        style: TextStyle(fontSize: 12, color: AppColors.muted),
                      ),
                    )
                  else
                    Flexible(
                      child: SingleChildScrollView(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: {...controller.tags, ...result}.map((tag) {
                            final on = result.contains(tag);
                            return _PickerPill(
                              label: '#$tag',
                              selected: on,
                              onTap: () {
                                setSheetState(() {
                                  if (on) {
                                    result.remove(tag);
                                  } else {
                                    result.add(tag);
                                  }
                                });
                              },
                            );
                          }).toList(),
                        ),
                      ),
                    ),
                  const SizedBox(height: 16),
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
                      onPressed: () => Navigator.of(sheetContext).pop(result),
                      child: const Text('保存'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

class _PickerPill extends StatelessWidget {
  const _PickerPill({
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
    );
  }
}
