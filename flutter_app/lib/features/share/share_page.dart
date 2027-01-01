import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app_scope.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../data/models/entry.dart';
import '../../data/share/system_share.dart';
import '../nearby/nearby_page.dart';

/// 分享选择页：先在应用内挑内容（多选 + 搜索 + 分类筛选），再选去向。
///
/// 去向包括：发到其他应用（系统分享面板）、复制为 Markdown、发送到附近设备。
/// 从某条目的「更多 → 分享」进入时默认勾选这一条。
class SharePage extends StatefulWidget {
  const SharePage({super.key, this.initialEntryId});

  final String? initialEntryId;

  @override
  State<SharePage> createState() => _SharePageState();
}

class _SharePageState extends State<SharePage> {
  final TextEditingController _query = TextEditingController();
  final Set<String> _selected = <String>{};
  String _category = '';

  @override
  void initState() {
    super.initState();
    final initial = widget.initialEntryId;
    if (initial != null && initial.isNotEmpty) _selected.add(initial);
    _query.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  List<Entry> _filtered(List<Entry> all) {
    final query = _query.text.trim().toLowerCase();
    return all.where((entry) {
      if (_category.isNotEmpty && entry.category != _category) return false;
      if (query.isEmpty) return true;
      final haystack =
          '${entry.title}\n${entry.body}\n${entry.category}\n${entry.tags.join(' ')}'
              .toLowerCase();
      return haystack.contains(query);
    }).toList();
  }

  List<Entry> _selectedEntries(List<Entry> all) {
    final picked = all.where((entry) => _selected.contains(entry.id)).toList();
    picked.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return picked;
  }

  void _toggle(String id) {
    setState(() {
      if (!_selected.remove(id)) _selected.add(id);
    });
  }

  void _toggleAll(List<Entry> visible) {
    final ids = visible.map((entry) => entry.id).toSet();
    final allPicked = ids.isNotEmpty && ids.every(_selected.contains);
    setState(() {
      if (allPicked) {
        _selected.removeAll(ids);
      } else {
        _selected.addAll(ids);
      }
    });
  }

  Future<void> _next(List<Entry> all) async {
    final picked = _selectedEntries(all);
    if (picked.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('先勾选要分享的条目')));
      return;
    }
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColors.paper,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                  child: Text(
                    '分享 ${picked.length} 条到',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.ink,
                    ),
                  ),
                ),
                _ShareTarget(
                  icon: Icons.ios_share,
                  title: '发到其他应用',
                  subtitle: '飞书、微信、邮件等（系统分享面板）',
                  onTap: () => Navigator.of(context).pop('system'),
                ),
                _ShareTarget(
                  icon: Icons.copy_all_outlined,
                  title: '复制为 Markdown',
                  subtitle: '整段粘贴到任意编辑器',
                  onTap: () => Navigator.of(context).pop('copy'),
                ),
                _ShareTarget(
                  icon: Icons.wifi_tethering,
                  title: '发送到附近设备',
                  subtitle: '同一 Wi-Fi 下另一台装了SlipBook的设备',
                  onTap: () => Navigator.of(context).pop('nearby'),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'system':
        final text = SystemShare.entriesToMarkdown(picked);
        final ok = await SystemShare.text(
          text,
          subject: picked.length == 1 ? picked.first.displayTitle : 'SlipBook ${picked.length} 条',
        );
        if (!mounted) return;
        if (!ok) {
          await Clipboard.setData(ClipboardData(text: text));
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('这台设备没有系统分享面板，已复制为 Markdown')),
          );
        }
        break;
      case 'copy':
        await Clipboard.setData(
          ClipboardData(text: SystemShare.entriesToMarkdown(picked)),
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('已复制 ${picked.length} 条为 Markdown')));
        break;
      case 'nearby':
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => NearbyPage(shareEntries: picked),
          ),
        );
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = AppScope.of(context).session;
    final all = session.entries.all;
    final visible = _filtered(all);
    final picked = _selectedEntries(all);
    final categories = session.entries.categories;

    return Scaffold(
      backgroundColor: AppColors.paper,
      appBar: AppBar(
        leading: IconButton(
          tooltip: '返回',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back),
        ),
        title: const Text('分享'),
        actions: [
          TextButton(
            onPressed: visible.isEmpty ? null : () => _toggleAll(visible),
            child: Text(
              visible.isNotEmpty && visible.every((e) => _selected.contains(e.id))
                  ? '取消全选'
                  : '全选',
              style: TextStyle(color: AppColors.accentDeep),
            ),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: TextField(
                controller: _query,
                decoration: InputDecoration(
                  hintText: '搜索标题、正文、分类、标签',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  isDense: true,
                  filled: true,
                  fillColor: AppColors.card,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: AppColors.line),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: AppColors.line),
                  ),
                ),
              ),
            ),
            if (categories.isNotEmpty)
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    _CategoryChip(
                      label: '全部',
                      selected: _category.isEmpty,
                      onTap: () => setState(() => _category = ''),
                    ),
                    for (final category in categories)
                      _CategoryChip(
                        label: category,
                        selected: _category == category,
                        onTap: () => setState(() => _category = category),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: visible.isEmpty
                  ? Center(
                      child: Text(
                        all.isEmpty ? '还没有可以分享的条目' : '没有符合条件的条目',
                        style: TextStyle(fontSize: 13, color: AppColors.muted),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                      itemCount: visible.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final entry = visible[index];
                        return _ShareRow(
                          entry: entry,
                          selected: _selected.contains(entry.id),
                          onTap: () => _toggle(entry.id),
                        );
                      },
                    ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              decoration: BoxDecoration(
                color: AppColors.card,
                border: Border(top: BorderSide(color: AppColors.line)),
              ),
              child: Row(
                children: [
                  Text(
                    '已选 ${picked.length} 条',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.ink,
                    ),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: picked.isEmpty ? null : () => _next(all),
                    child: const Text('下一步'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShareRow extends StatelessWidget {
  const _ShareRow({
    required this.entry,
    required this.selected,
    required this.onTap,
  });

  final Entry entry;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 14, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Checkbox(
                value: selected,
                onChanged: (_) => onTap(),
                visualDensity: VisualDensity.compact,
              ),
              const SizedBox(width: 2),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppColors.ink,
                      ),
                    ),
                    if (entry.snippet.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        entry.snippet,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: AppColors.ink2),
                      ),
                    ],
                    const SizedBox(height: 4),
                    Text(
                      '${formatDateLabel(entry.createdAt)}'
                      '${entry.category.isEmpty ? '' : '　${entry.category}'}',
                      style: TextStyle(fontSize: 11, color: AppColors.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: selected ? AppColors.accentSoft : AppColors.card,
        shape: StadiumBorder(
          side: BorderSide(color: selected ? AppColors.accent : AppColors.line),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: selected ? AppColors.accentDeep : AppColors.ink2,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ShareTarget extends StatelessWidget {
  const _ShareTarget({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(icon, size: 20, color: AppColors.accent),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(fontSize: 11, color: AppColors.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}