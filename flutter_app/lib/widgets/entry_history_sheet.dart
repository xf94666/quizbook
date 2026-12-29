import 'package:material_ui/material_ui.dart';

import '../core/theme/app_theme.dart';
import '../core/utils/formatters.dart';
import '../data/models/entry.dart';

/// 列表、详情和编辑页共用的编辑历史底部弹层。
void showEntryHistorySheet(BuildContext context, Entry entry) {
  final list = entry.history.reversed.toList();
  showModalBottomSheet<void>(
    context: context,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '编辑历史 · ${list.length} 次',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 12),
            if (list.isEmpty)
              Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  '还没有编辑历史。',
                  style: TextStyle(fontSize: 13, color: AppColors.muted),
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final item = list[index];
                    final delta = item.first
                        ? '首次写入'
                        : item.delta == 0
                        ? '无变化'
                        : '${item.delta > 0 ? '+' : ''}${item.delta} 字';
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        delta,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: AppColors.ink,
                        ),
                      ),
                      subtitle: Text(
                        '${formatFullDate(item.at)} · 共 ${item.size} 字',
                        style: TextStyle(fontSize: 11, color: AppColors.muted),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    ),
  );
}