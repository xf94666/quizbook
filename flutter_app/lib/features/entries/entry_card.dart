import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../data/models/entry.dart';
import '../../widgets/entry_more_menu.dart';

class EntryCard extends StatelessWidget {
  const EntryCard({
    super.key,
    required this.entry,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
    required this.onPin,
    required this.onShare,
    this.onCopy,
    this.onShowHistory,
    this.onOpenExternal,
  });

  final Entry entry;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onPin;
  final VoidCallback onShare;
  final VoidCallback? onCopy;
  final VoidCallback? onShowHistory;
  final VoidCallback? onOpenExternal;

  @override
  Widget build(BuildContext context) {
    final hasTitle = entry.title.trim().isNotEmpty;
    return Container(
      margin: EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: entry.pinned ? AppColors.blueBorder : AppColors.line,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow,
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(15, 13, 10, 13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          if (entry.pinned) ...[
                            Icon(
                              Icons.push_pin,
                              size: 14,
                              color: AppColors.accentDeep,
                            ),
                            const SizedBox(width: 5),
                          ],
                          if (entry.category.trim().isNotEmpty)
                            Flexible(
                              child: _CategoryBadge(name: entry.category),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      formatTime(entry.updatedAt),
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.muted,
                      ),
                    ),
                    EntryMoreMenu(
                      pinned: entry.pinned,
                      actions: entryMenuActions(
                        page: EntryMenuPage.card,
                        hasHistory: entry.history.isNotEmpty,
                        hasLinkedFiles:
                            entry.linkedFileIds.isNotEmpty &&
                            onOpenExternal != null,
                      ),
                      onSelected: (action) {
                        switch (action) {
                          case EntryMenuAction.pin:
                            onPin();
                          case EntryMenuAction.edit:
                            onEdit();
                          case EntryMenuAction.share:
                            onShare();
                          case EntryMenuAction.copy:
                            onCopy?.call();
                          case EntryMenuAction.history:
                            onShowHistory?.call();
                          case EntryMenuAction.openExternal:
                            onOpenExternal?.call();
                          case EntryMenuAction.delete:
                            onDelete();
                          case EntryMenuAction.pickTemplate:
                          case EntryMenuAction.saveTemplate:
                            break;
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  hasTitle ? entry.displayTitle : '无标题',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 17,
                    height: 1.35,
                    fontWeight: FontWeight.w600,
                    color: hasTitle ? AppColors.ink : AppColors.muted,
                  ),
                ),
                if (entry.snippet.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(
                    entry.snippet,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.55,
                      color: AppColors.muted,
                    ),
                  ),
                ],
                if (entry.tags.isNotEmpty ||
                    entry.linkedFileIds.isNotEmpty ||
                    entry.history.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      if (entry.tags.isNotEmpty)
                        Expanded(
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: entry.tags
                                .take(3)
                                .map((tag) => _TagBadge(tag: tag))
                                .toList(),
                          ),
                        )
                      else
                        const Spacer(),
                      if (entry.linkedFileIds.isNotEmpty) ...[
                        Icon(
                          Icons.attach_file,
                          size: 13,
                          color: AppColors.muted,
                        ),
                        const SizedBox(width: 2),
                        Text(
                          '${entry.linkedFileIds.length}',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.muted,
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      if (entry.history.isNotEmpty)
                        Text(
                          entry.history.length == 1 && entry.history.first.first
                              ? '首次写入'
                              : '编辑 ${entry.history.length} 次',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.muted,
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CategoryBadge extends StatelessWidget {
  const _CategoryBadge({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.accentSoft,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w500,
          color: AppColors.accentDeep,
        ),
      ),
    );
  }
}

class _TagBadge extends StatelessWidget {
  const _TagBadge({required this.tag});

  final String tag;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.paper,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.line),
      ),
      child: Text(
        '#$tag',
        style: TextStyle(fontSize: 10, color: AppColors.muted),
      ),
    );
  }
}
