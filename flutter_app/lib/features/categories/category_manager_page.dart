import 'package:material_ui/material_ui.dart';

import '../../app_scope.dart';
import '../../core/theme/app_theme.dart';

class CategoryManagerPage extends StatelessWidget {
  const CategoryManagerPage({super.key});

  Future<void> _rename(BuildContext context, String name) async {
    final controller = TextEditingController(text: name);
    final next = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('分类改名'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 20,
          decoration: const InputDecoration(counterText: ''),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (next == null || !context.mounted) return;
    final value = next.trim();
    if (value.isEmpty || value == name) return;
    await AppScope.of(context).entries.renameCategory(name, value);
  }

  Future<void> _delete(BuildContext context, String name, int count) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('删除分类「$name」？'),
        content: Text('$count 条条目的分类会被清空，条目本身不会删除。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.coral),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await AppScope.of(context).entries.deleteCategory(name);
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context).entries;
    return Scaffold(
      backgroundColor: AppColors.paper,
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
              child: Text(
                '还没有分类。\n编辑条目时可以在分类里新建。',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: AppColors.muted),
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 30),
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
                      onPressed: () => _rename(context, name),
                      icon: const Icon(Icons.edit_outlined, size: 18),
                    ),
                    IconButton(
                      tooltip: '删除',
                      onPressed: () => _delete(context, name, count),
                      icon: const Icon(
                        Icons.delete_outline,
                        size: 18,
                        color: AppColors.coral,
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
