import 'package:material_ui/material_ui.dart';

import '../../app_scope.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/name_input_dialog.dart';

class CategoryManagerPage extends StatefulWidget {
  const CategoryManagerPage({super.key});

  @override
  State<CategoryManagerPage> createState() => _CategoryManagerPageState();
}

class _CategoryManagerPageState extends State<CategoryManagerPage> {
  bool _saving = false;

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _create() async {
    if (_saving) return;
    final value = await showNameInputDialog(
      context,
      title: '新建分类',
      hint: '分类名称',
      confirmLabel: '创建',
    );
    if (value == null || !mounted) return;
    setState(() => _saving = true);
    final added = await AppScope.of(context).entries.createCategory(value);
    if (!mounted) return;
    setState(() => _saving = false);
    _toast(added ? '已创建分类「$value」' : '这个分类已经存在');
  }

  Future<void> _rename(String name) async {
    final next = await showNameInputDialog(
      context,
      title: '分类改名',
      initialValue: name,
      hint: '分类名称',
      confirmLabel: '保存',
    );
    if (next == null || next == name || !mounted) return;
    final renamed = await AppScope.of(context).entries
        .renameCategory(name, next);
    if (!mounted) return;
    _toast(renamed ? '已改名为「$next」' : '已经有同名分类了');
  }

  Future<void> _delete(String name, int count) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('删除分类「$name」？'),
        content: Text('$count 条条目的分类会被清空，条目本身不会删除。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await AppScope.of(context).entries.deleteCategory(name);
    if (!mounted) return;
    _toast('已删除分类「$name」');
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context).entries;
    return Scaffold(
      backgroundColor: AppColors.paper,
      floatingActionButton: FloatingActionButton(
        heroTag: 'category-manager-add',
        tooltip: '新建',
        onPressed: _create,
        child: const Icon(Icons.add, size: 24),
      ),
      appBar: AppBar(
        leading: IconButton(
          tooltip: '返回',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back),
        ),
        title: const Text('分类管理'),
      ),
      body: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final categories = controller.categories;
          if (categories.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 30),
                child: Text(
                  '还没有分类。\n点右下角的 + 新建。',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: AppColors.muted),
                ),
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 96),
            itemCount: categories.length,
            separatorBuilder: (_, _) => const SizedBox(height: 9),
            itemBuilder: (context, index) {
              final name = categories[index];
              final count = controller.all
                  .where((entry) => entry.category == name)
                  .length;
              return Container(
                padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                decoration: BoxDecoration(
                  color: AppColors.card,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.line),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.folder_outlined,
                      size: 19,
                      color: AppColors.accent,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              color: AppColors.ink,
                            ),
                          ),
                          Text(
                            '$count 条',
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: '改名',
                      onPressed: () => _rename(name),
                      icon: const Icon(Icons.edit_outlined, size: 18),
                    ),
                    IconButton(
                      tooltip: '删除',
                      onPressed: () => _delete(name, count),
                      icon: const Icon(
                        Icons.delete_outline,
                        size: 18,
                        color: AppColors.danger,
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
