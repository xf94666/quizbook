import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app_scope.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../data/share/entry_share.dart';
import '../../state/inbox_controller.dart';

class InboxPage extends StatefulWidget {
  const InboxPage({super.key});

  @override
  State<InboxPage> createState() => _InboxPageState();
}

class _InboxPageState extends State<InboxPage> {
  final Set<String> _selected = {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AppScope.of(context).session.inbox.load();
    });
  }

  Future<void> _pasteFromClipboard() async {
    final inbox = AppScope.of(context).session.inbox;
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('剪贴板里没有文字')));
      return;
    }
    final item = await inbox.addBytes('剪贴板.txt', utf8.encode(text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(item == null ? '导入失败' : '已从剪贴板加入待导入')),
    );
  }

  Future<String?> _pickCategory() async {
    final entries = AppScope.of(context).entries;
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '加入哪个分类',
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
                      _CategoryChoice(
                        label: '未分类',
                        onTap: () => Navigator.of(context).pop(''),
                      ),
                      for (final category in entries.categories)
                        _CategoryChoice(
                          label: category,
                          onTap: () => Navigator.of(context).pop(category),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                '导入后会生成资料条目，原件复制到资料库；缓存文件随后删除。',
                style: TextStyle(fontSize: 11, color: AppColors.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _importSelected() async {
    if (_busy) return;
    final inbox = AppScope.of(context).session.inbox;
    final items = inbox.items
        .where((item) => _selected.contains(item.path))
        .toList();
    if (items.isEmpty) return;
    final entryItems = items
        .where((item) => EntrySharePayload.isEntryShareName(item.name))
        .toList();
    final fileItems = items
        .where((item) => !EntrySharePayload.isEntryShareName(item.name))
        .toList();
    var category = '';
    if (fileItems.isNotEmpty) {
      final picked = await _pickCategory();
      if (picked == null || !mounted) return;
      category = picked;
    }
    setState(() => _busy = true);
    try {
      final session = AppScope.of(context).session;
      final importedEntries = await session.importSharedEntries(
        entryItems.map((item) => item.path).toList(),
      );
      final importedFiles = fileItems.isEmpty
          ? 0
          : await session.importFiles(
              fileItems.map((item) => item.path).toList(),
              category: category,
            );
      final importedPaths = <String>{
        ...importedEntries,
        if (fileItems.isNotEmpty) ...fileItems.map((item) => item.path),
      };
      await inbox.removePaths(importedPaths);
      if (!mounted) return;
      setState(() => _selected.removeWhere(importedPaths.contains));
      final parts = <String>[
        if (importedEntries.isNotEmpty) '${importedEntries.length} 条条目',
        if (importedFiles > 0) '$importedFiles 份资料',
      ];
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(parts.isEmpty ? '没有可导入的内容' : '已导入 ${parts.join('、')}'),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _clear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清空待导入？'),
        content: const Text('缓存文件会被删除，已导入的资料不受影响。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await AppScope.of(context).session.inbox.clear();
    if (mounted) setState(() => _selected.clear());
  }

  @override
  Widget build(BuildContext context) {
    final inbox = AppScope.of(context).session.inbox;
    return Scaffold(
      backgroundColor: AppColors.paper,
      appBar: AppBar(
        leading: IconButton(
          tooltip: '返回',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back),
        ),
        title: const Text('待导入'),
        actions: [
          IconButton(
            tooltip: '从剪贴板导入',
            onPressed: _pasteFromClipboard,
            icon: const Icon(Icons.content_paste),
          ),
          IconButton(
            tooltip: '刷新',
            onPressed: inbox.load,
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: '清空缓存',
            color: AppColors.danger,
            onPressed: inbox.count == 0 ? null : _clear,
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListenableBuilder(
            listenable: inbox,
            builder: (context, _) {
              if (inbox.loading) {
                return const Center(
                  child: CircularProgressIndicator(strokeWidth: 2),
                );
              }
              if (inbox.items.isEmpty) {
                return const _EmptyInbox();
              }
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${inbox.count} 份文件在缓存里，选中后再决定加入资料库。',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.muted,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            setState(() {
                              if (_selected.length == inbox.count) {
                                _selected.clear();
                              } else {
                                _selected
                                  ..clear()
                                  ..addAll(
                                    inbox.items.map((item) => item.path),
                                  );
                              }
                            });
                          },
                          child: Text(
                            _selected.length == inbox.count ? '取消全选' : '全选',
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
                      itemCount: inbox.items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 9),
                      itemBuilder: (context, index) {
                        final item = inbox.items[index];
                        final checked = _selected.contains(item.path);
                        return _InboxTile(
                          item: item,
                          checked: checked,
                          onTap: () {
                            setState(() {
                              if (checked) {
                                _selected.remove(item.path);
                              } else {
                                _selected.add(item.path);
                              }
                            });
                          },
                          onDelete: () async {
                            await inbox.remove(item);
                            if (mounted) {
                              setState(() => _selected.remove(item.path));
                            }
                          },
                        );
                      },
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
      bottomNavigationBar: ListenableBuilder(
        listenable: inbox,
        builder: (context, _) {
          if (inbox.items.isEmpty) return const SizedBox.shrink();
          final selected = _selected.length;
          return SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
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
                onPressed: _busy || selected == 0 ? null : _importSelected,
                child: Text(_busy ? '正在导入…' : '导入选中（$selected）'),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _InboxTile extends StatelessWidget {
  const _InboxTile({
    required this.item,
    required this.checked,
    required this.onTap,
    required this.onDelete,
  });

  final InboxItem item;
  final bool checked;
  final VoidCallback onTap;
  final Future<void> Function() onDelete;

  @override
  Widget build(BuildContext context) {
    final isEntry = EntrySharePayload.isEntryShareName(item.name);
    final title = isEntry
        ? item.name
              .replaceFirst(
                RegExp(r'\.slipbook-entry$', caseSensitive: false),
                '',
              )
              .replaceFirst(RegExp(r'-\d{10,}$'), '')
        : item.name;
    return Material(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: checked ? AppColors.blueBorder : AppColors.line,
            ),
          ),
          child: Row(
            children: [
              Icon(
                checked ? Icons.check_circle : Icons.radio_button_unchecked,
                color: checked ? AppColors.accentDeep : AppColors.muted,
                size: 21,
              ),
              const SizedBox(width: 9),
              if (isEntry) ...[
                Icon(
                  Icons.sticky_note_2_outlined,
                  size: 18,
                  color: AppColors.accentDeep,
                ),
                const SizedBox(width: 7),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title.isEmpty ? '未命名条目' : title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${isEntry ? '条目 · ' : ''}'
                      '${_sizeLabel(item.size)} · ${formatFullDate(item.receivedAt)}',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '删除缓存',
                color: AppColors.danger,
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline, size: 19),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _sizeLabel(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }
}

class _CategoryChoice extends StatelessWidget {
  const _CategoryChoice({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.paper,
      shape: StadiumBorder(side: BorderSide(color: AppColors.line)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          child: Text(
            label,
            style: TextStyle(fontSize: 12, color: AppColors.ink2),
          ),
        ),
      ),
    );
  }
}

class _EmptyInbox extends StatelessWidget {
  const _EmptyInbox();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.inbox_outlined, size: 40, color: AppColors.muted),
            SizedBox(height: 12),
            Text(
              '没有待导入内容',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: AppColors.ink,
              ),
            ),
            SizedBox(height: 6),
            Text(
              '从别的应用分享、局域网收到的条目或文件会先放在这里。',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: AppColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}
