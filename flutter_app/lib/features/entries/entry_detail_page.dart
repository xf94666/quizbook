import 'package:material_ui/material_ui.dart';

import '../../app_scope.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../data/models/entry.dart';
import '../../data/models/library_file.dart';
import '../../widgets/markdown_view.dart';
import '../editor/entry_editor_page.dart';

class EntryDetailPage extends StatelessWidget {
  const EntryDetailPage({super.key, required this.entryId});

  final String entryId;

  @override
  Widget build(BuildContext context) {
    final entries = AppScope.of(context).entries;
    final files = AppScope.of(context).files;
    return ListenableBuilder(
      listenable: Listenable.merge([entries, files]),
      builder: (context, _) {
        Entry? entry;
        for (final item in entries.all) {
          if (item.id == entryId) {
            entry = item;
            break;
          }
        }
        if (entry == null) {
          return Scaffold(
            backgroundColor: AppColors.paper,
            appBar: AppBar(),
            body: const Center(child: Text('这条内容已经不在了')),
          );
        }
        return _DetailBody(entry: entry);
      },
    );
  }
}

class _DetailBody extends StatelessWidget {
  const _DetailBody({required this.entry});

  final Entry entry;

  Future<void> _saveCategory(BuildContext context, String category) async {
    final entries = AppScope.of(context).entries;
    await entries.saveEntry(
      entry.copyWith(category: category, updatedAt: DateTime.now()),
    );
  }

  Future<void> _pickCategory(BuildContext context) async {
    final controller = AppScope.of(context).entries;
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '选择分类',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: SingleChildScrollView(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _ChoicePill(
                          label: '未分类',
                          selected: entry.category.trim().isEmpty,
                          onTap: () => Navigator.of(sheetContext).pop(''),
                        ),
                        ...controller.categories.map(
                          (category) => _ChoicePill(
                            label: category,
                            selected: entry.category == category,
                            onTap: () =>
                                Navigator.of(sheetContext).pop(category),
                          ),
                        ),
                        _ChoicePill(
                          label: '＋ 新建分类',
                          selected: false,
                          onTap: () async {
                            final name = await _askText(
                              context,
                              title: '新建分类',
                              hint: '分类名称',
                            );
                            if (name != null && name.trim().isNotEmpty) {
                              if (sheetContext.mounted) {
                                Navigator.of(sheetContext).pop(name.trim());
                              }
                            }
                          },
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
    if (selected == null || !context.mounted) return;
    await _saveCategory(context, selected);
  }

  Future<void> _pickTags(BuildContext context) async {
    final controller = AppScope.of(context).entries;
    final selected = <String>{...entry.tags};
    final result = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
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
                        TextButton(
                          onPressed: () async {
                            final name = await _askText(
                              context,
                              title: '新建标签',
                              hint: '标签名称',
                            );
                            if (name != null && name.trim().isNotEmpty) {
                              setSheetState(() => selected.add(name.trim()));
                            }
                          },
                          child: const Text('新建'),
                        ),
                      ],
                    ),
                    if (controller.tags.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          '还没有标签，点「新建」添加。',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.muted,
                          ),
                        ),
                      )
                    else
                      Flexible(
                        child: SingleChildScrollView(
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: controller.tags.map((tag) {
                              final on = selected.contains(tag);
                              return _ChoicePill(
                                label: '#$tag',
                                selected: on,
                                onTap: () {
                                  setSheetState(() {
                                    if (on) {
                                      selected.remove(tag);
                                    } else {
                                      selected.add(tag);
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
                        onPressed: () =>
                            Navigator.of(sheetContext).pop(selected),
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
    if (result == null || !context.mounted) return;
    final entries = AppScope.of(context).entries;
    await entries.saveEntry(
      entry.copyWith(tags: result.toList()..sort(), updatedAt: DateTime.now()),
    );
  }

  Future<String?> _askText(
    BuildContext context, {
    required String title,
    required String hint,
  }) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 20,
          decoration: InputDecoration(hintText: hint, counterText: ''),
          onSubmitted: (value) => Navigator.of(context).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  Future<void> _delete(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除条目？'),
        content: Text('「${entry.displayTitle}」会移入垃圾站，30 天内可以还原。'),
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
    await AppScope.of(context).entries.trashEntry(entry.id);
    if (context.mounted) Navigator.of(context).pop();
  }

  Future<void> _togglePin(BuildContext context) async {
    await AppScope.of(context).entries.togglePinned(entry);
  }

  void _showHistory(BuildContext context) {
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
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 12),
              if (list.isEmpty)
                const Padding(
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
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: AppColors.ink,
                          ),
                        ),
                        subtitle: Text(
                          '${formatFullDate(item.at)} · 共 ${item.size} 字',
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.muted,
                          ),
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

  @override
  Widget build(BuildContext context) {
    final files = AppScope.of(context).files;
    LibraryFile? linkedFile;
    for (final id in entry.linkedFileIds) {
      for (final file in files.files) {
        if (file.id == id) {
          linkedFile = file;
          break;
        }
      }
      if (linkedFile != null) break;
    }
    return Scaffold(
      backgroundColor: AppColors.paper,
      floatingActionButton: FloatingActionButton(
        heroTag: 'entry-detail-edit',
        tooltip: '编辑',
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => EntryEditorPage(entry: entry),
          ),
        ),
        child: const Icon(Icons.edit_outlined, size: 22),
      ),
      appBar: AppBar(
        leading: IconButton(
          tooltip: '返回',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back),
        ),
        title: const Text('条目'),
        actions: [
          PopupMenuButton<String>(
            tooltip: '更多',
            onSelected: (value) {
              if (value == 'pin') _togglePin(context);
              if (value == 'history') _showHistory(context);
              if (value == 'delete') _delete(context);
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                value: 'pin',
                child: Row(
                  children: [
                    Icon(
                      entry.pinned ? Icons.push_pin : Icons.push_pin_outlined,
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    Text(entry.pinned ? '取消置顶' : '置顶'),
                  ],
                ),
              ),
              if (entry.history.isNotEmpty)
                const PopupMenuItem(
                  value: 'history',
                  child: Row(
                    children: [
                      Icon(Icons.history, size: 18),
                      SizedBox(width: 10),
                      Text('编辑历史'),
                    ],
                  ),
                ),
              PopupMenuItem(
                value: 'delete',
                child: Row(
                  children: [
                    const Icon(
                      Icons.delete_outline,
                      size: 18,
                      color: AppColors.coral,
                    ),
                    const SizedBox(width: 10),
                    Text('删除', style: TextStyle(color: AppColors.coral)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 104),
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _MetaPill(
                    icon: Icons.folder_outlined,
                    label: entry.category.trim().isEmpty
                        ? '未分类'
                        : entry.category,
                    onTap: () => _pickCategory(context),
                  ),
                  _MetaPill(
                    icon: Icons.local_offer_outlined,
                    label: entry.tags.isEmpty
                        ? '添加标签'
                        : '标签 ${entry.tags.length}',
                    onTap: () => _pickTags(context),
                  ),
                  _MetaPill(
                    icon: Icons.schedule,
                    label: formatFullDate(entry.updatedAt),
                    onTap: null,
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Text(
                entry.displayTitle,
                style: const TextStyle(
                  fontSize: 27,
                  height: 1.3,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  if (entry.pinned) ...[
                    const Icon(
                      Icons.push_pin,
                      size: 13,
                      color: AppColors.accentDeep,
                    ),
                    const SizedBox(width: 4),
                  ],
                  Text(
                    entry.kind.label,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.muted,
                    ),
                  ),
                  if (entry.history.isNotEmpty) ...[
                    const SizedBox(width: 10),
                    Text(
                      entry.history.length == 1 && entry.history.first.first
                          ? '首次写入'
                          : '编辑 ${entry.history.length} 次',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                  if (entry.linkedFileIds.isNotEmpty) ...[
                    const SizedBox(width: 10),
                    Text(
                      '关联资料 ${entry.linkedFileIds.length} 篇',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 14),
              const Divider(height: 1),
              const SizedBox(height: 18),
              if (linkedFile != null) ...[
                OutlinedButton.icon(
                  onPressed: () async {
                    try {
                      await files.open(linkedFile!);
                    } catch (error) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context)
                            .showSnackBar(SnackBar(content: Text('$error')));
                      }
                    }
                  },
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: const Text('打开资料原件'),
                ),
                const SizedBox(height: 14),
              ],
              if (entry.body.trim().isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 30),
                  child: Center(
                    child: Text(
                      '这条还没有正文。',
                      style: TextStyle(fontSize: 13, color: AppColors.muted),
                    ),
                  ),
                )
              else
                MarkdownView(data: entry.body),
              if (entry.tags.isNotEmpty) ...[
                const SizedBox(height: 22),
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  children: entry.tags
                      .map(
                        (tag) => Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.paper,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: AppColors.line),
                          ),
                          child: Text(
                            '#$tag',
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppColors.muted,
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MetaPill extends StatelessWidget {
  const _MetaPill({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.card,
      shape: StadiumBorder(side: BorderSide(color: AppColors.line)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: AppColors.accent),
              const SizedBox(width: 5),
              Text(
                label,
                style: const TextStyle(fontSize: 12, color: AppColors.ink2),
              ),
              if (onTap != null) ...[
                const SizedBox(width: 3),
                const Icon(
                  Icons.keyboard_arrow_down,
                  size: 15,
                  color: AppColors.muted,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ChoicePill extends StatelessWidget {
  const _ChoicePill({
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
