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
  final _input = TextEditingController();
  final _inputFocus = FocusNode();
  bool _saving = false;

  @override
  void dispose() {
    _input.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _create() async {
    if (_saving) return;
    final value = _input.text.trim();
    if (value.isEmpty) {
      _inputFocus.requestFocus();
      return;
    }
    setState(() => _saving = true);
    final added = await AppScope.of(context).entries.createCategory(value);
    if (!mounted) return;
    setState(() => _saving = false);
    if (added) {
      _input.clear();
      _toast('已创建分类「$value」');
    } else {
      _toast('这个分类已经存在');
    }
    _inputFocus.requestFocus();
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
            style: TextButton.styleFrom(foregroundColor: AppColors.coral),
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
      appBar: AppBar(
        leading: IconButton(
          tooltip: '返回',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back),
        ),
        title: const Text('分类管理'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    focusNode: _inputFocus,
                    maxLength: 20,
                    textInputAction: TextInputAction.done,
                    decoration: const InputDecoration(
                      hintText: '快速新建分类',
                      counterText: '',
                      prefixIcon: Icon(Icons.add, size: 18),
                    ),
                    onSubmitted: (_) => _create(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.blueFill,
                    foregroundColor: AppColors.accentDeep,
                    elevation: 0,
                    minimumSize: const Size(64, 46),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: const BorderSide(color: AppColors.blueBorder),
                    ),
                  ),
                  onPressed: _saving ? null : _create,
                  child: const Text('添加'),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: controller,
              builder: (context, _) {
                final categories = controller.categories;
                if (categories.isEmpty) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 30),
                      child: Text(
                        '还没有分类。\n在上面的输入框里输入名称即可快速新建。',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, color: AppColors.muted),
                      ),
                    ),
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 30),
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
          ),
        ],
      ),
    );
  }
}
