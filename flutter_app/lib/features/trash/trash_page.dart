import 'package:material_ui/material_ui.dart';

import '../../app_scope.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../data/models/entry.dart';

class TrashPage extends StatelessWidget {
  const TrashPage({super.key});

  int _daysLeft(Entry entry) {
    final at = entry.trashedAt;
    if (at == null) return 30;
    final left = 30 - DateTime.now().difference(at).inDays;
    return left < 0 ? 0 : left;
  }

  Future<void> _restore(BuildContext context, Entry entry) async {
    await AppScope.of(context).entries.restoreEntry(entry.id);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('已还原')));
  }

  Future<void> _purge(BuildContext context, Entry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('彻底删除？'),
        content: Text('「${entry.displayTitle}」删除后无法恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('彻底删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await AppScope.of(context).entries.purgeEntry(entry.id);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('已彻底删除')));
  }

  @override
  Widget build(BuildContext context) {
    final entries = AppScope.of(context).entries;
    return Scaffold(
      backgroundColor: AppColors.paper,
      appBar: AppBar(
        backgroundColor: AppColors.paper,
        surfaceTintColor: Colors.transparent,
        title: const Text('垃圾站'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListenableBuilder(
            listenable: entries,
            builder: (context, _) {
              final list = entries.trash;
              if (list.isEmpty) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.delete_outline,
                          size: 40,
                          color: AppColors.muted,
                        ),
                        SizedBox(height: 12),
                        Text(
                          '垃圾站为空',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: AppColors.ink,
                          ),
                        ),
                        SizedBox(height: 6),
                        Text(
                          '删掉的条目会先放这里，30 天内可以还原。',
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.muted,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                itemCount: list.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final entry = list[index];
                  final left = _daysLeft(entry);
                  return Container(
                    padding: const EdgeInsets.fromLTRB(14, 13, 8, 13),
                    decoration: BoxDecoration(
                      color: AppColors.card,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.line),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                entry.displayTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.ink,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '删除于 ${formatFullDate(entry.trashedAt ?? entry.updatedAt)} · '
                                '${left == 0 ? '即将清理' : '剩 $left 天'}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: left <= 3
                                      ? AppColors.danger
                                      : AppColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: () => _restore(context, entry),
                          child: const Text('还原'),
                        ),
                        IconButton(
                          tooltip: '彻底删除',
                          color: AppColors.danger,
                          onPressed: () => _purge(context, entry),
                          icon: const Icon(Icons.delete_outline, size: 20),
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}
