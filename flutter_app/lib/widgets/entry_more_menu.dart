import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';

/// 条目相关页面共用的“更多”菜单。
///
/// 顺序固定为：置顶、编辑、分享、复制全文、编辑历史、在其他应用打开、模板动作、删除。
/// 各页面只控制哪些动作可用，避免同一个三个点在列表、详情和编辑页
/// 出现完全不同的项目。
class EntryMoreMenu extends StatelessWidget {
  const EntryMoreMenu({
    super.key,
    required this.onSelected,
    this.pinned = false,
    this.showPin = true,
    this.showEdit = true,
    this.showShare = true,
    this.showCopy = false,
    this.copyLabel = '复制全文',
    this.showHistory = false,
    this.showOpenExternal = false,
    this.showTemplatePick = false,
    this.showTemplateSave = false,
    this.showDelete = true,
    this.iconSize = 19,
  });

  final ValueChanged<String> onSelected;
  final bool pinned;
  final bool showPin;
  final bool showEdit;
  final bool showShare;
  final bool showCopy;
  final String copyLabel;
  final bool showHistory;
  final bool showOpenExternal;
  final bool showTemplatePick;
  final bool showTemplateSave;
  final bool showDelete;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: '更多',
      position: PopupMenuPosition.under,
      padding: EdgeInsets.zero,
      onSelected: onSelected,
      itemBuilder: (context) => [
        if (showPin)
          _item(
            value: 'pin',
            label: pinned ? '取消置顶' : '置顶',
            icon: pinned ? Icons.push_pin : Icons.push_pin_outlined,
          ),
        if (showEdit)
          _item(value: 'edit', label: '编辑', icon: Icons.edit_outlined),
        if (showShare)
          _item(value: 'share', label: '分享', icon: Icons.ios_share_outlined),
        if (showCopy)
          _item(value: 'copy', label: copyLabel, icon: Icons.copy_all_outlined),
        if (showHistory)
          _item(value: 'history', label: '编辑历史', icon: Icons.history),
        if (showOpenExternal)
          _item(
            value: 'open_external',
            label: '在其他应用打开',
            icon: Icons.open_in_new,
          ),
        if (showTemplatePick)
          _item(
            value: 'pick',
            label: '选择模板',
            icon: Icons.dashboard_customize_outlined,
          ),
        if (showTemplateSave)
          _item(
            value: 'save',
            label: '存为模板',
            icon: Icons.bookmark_add_outlined,
          ),
        if (showDelete)
          _item(
            value: 'delete',
            label: '删除',
            icon: Icons.delete_outline,
            danger: true,
          ),
      ],
      child: SizedBox(
        width: 36,
        height: 36,
        child: Icon(Icons.more_vert, size: iconSize, color: AppColors.muted),
      ),
    );
  }

  PopupMenuItem<String> _item({
    required String value,
    required String label,
    required IconData icon,
    bool danger = false,
  }) {
    final color = danger ? AppColors.danger : AppColors.ink2;
    return PopupMenuItem<String>(
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Text(label, style: TextStyle(color: color)),
        ],
      ),
    );
  }
}
