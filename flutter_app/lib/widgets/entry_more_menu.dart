import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';

/// “更多”菜单中的动作，顺序即展示顺序。
enum EntryMenuAction {
  pin,
  edit,
  share,
  copy,
  history,
  openExternal,
  pickTemplate,
  saveTemplate,
  delete,
}

enum EntryMenuPage { card, detail, editorExisting, editorNew }

/// 列表、详情与编辑页共用的动作矩阵，避免同一个三个点在三个页面各写一套。
List<EntryMenuAction> entryMenuActions({
  required EntryMenuPage page,
  bool hasHistory = false,
  bool hasLinkedFiles = false,
}) {
  switch (page) {
    case EntryMenuPage.card:
    case EntryMenuPage.detail:
      return [
        EntryMenuAction.pin,
        EntryMenuAction.edit,
        EntryMenuAction.share,
        EntryMenuAction.copy,
        if (hasHistory) EntryMenuAction.history,
        if (hasLinkedFiles) EntryMenuAction.openExternal,
        EntryMenuAction.delete,
      ];
    case EntryMenuPage.editorExisting:
      return [
        EntryMenuAction.pin,
        EntryMenuAction.share,
        EntryMenuAction.copy,
        if (hasHistory) EntryMenuAction.history,
        if (hasLinkedFiles) EntryMenuAction.openExternal,
        EntryMenuAction.saveTemplate,
        EntryMenuAction.delete,
      ];
    case EntryMenuPage.editorNew:
      return const [
        EntryMenuAction.share,
        EntryMenuAction.copy,
        EntryMenuAction.pickTemplate,
        EntryMenuAction.saveTemplate,
      ];
  }
}

/// 条目相关页面共用的“更多”菜单。
class EntryMoreMenu extends StatelessWidget {
  const EntryMoreMenu({
    super.key,
    required this.actions,
    required this.onSelected,
    this.pinned = false,
    this.copyLabel = '复制全文',
    this.iconSize = 19,
  });

  final List<EntryMenuAction> actions;
  final ValueChanged<EntryMenuAction> onSelected;
  final bool pinned;
  final String copyLabel;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<EntryMenuAction>(
      tooltip: '更多',
      position: PopupMenuPosition.under,
      padding: EdgeInsets.zero,
      onSelected: onSelected,
      itemBuilder: (context) => [
        for (final action in actions) _itemFor(action),
      ],
      child: SizedBox(
        width: 36,
        height: 36,
        child: Icon(Icons.more_vert, size: iconSize, color: AppColors.muted),
      ),
    );
  }

  PopupMenuItem<EntryMenuAction> _itemFor(EntryMenuAction action) {
    return switch (action) {
      EntryMenuAction.pin => _item(
        value: action,
        label: pinned ? '取消置顶' : '置顶',
        icon: pinned ? Icons.push_pin : Icons.push_pin_outlined,
      ),
      EntryMenuAction.edit => _item(
        value: action,
        label: '编辑',
        icon: Icons.edit_outlined,
      ),
      EntryMenuAction.share => _item(
        value: action,
        label: '分享',
        icon: Icons.ios_share_outlined,
      ),
      EntryMenuAction.copy => _item(
        value: action,
        label: copyLabel,
        icon: Icons.copy_all_outlined,
      ),
      EntryMenuAction.history => _item(
        value: action,
        label: '编辑历史',
        icon: Icons.history,
      ),
      EntryMenuAction.openExternal => _item(
        value: action,
        label: '在其他应用打开',
        icon: Icons.open_in_new,
      ),
      EntryMenuAction.pickTemplate => _item(
        value: action,
        label: '选择模板',
        icon: Icons.dashboard_customize_outlined,
      ),
      EntryMenuAction.saveTemplate => _item(
        value: action,
        label: '存为模板',
        icon: Icons.bookmark_add_outlined,
      ),
      EntryMenuAction.delete => _item(
        value: action,
        label: '删除',
        icon: Icons.delete_outline,
        danger: true,
      ),
    };
  }

  PopupMenuItem<EntryMenuAction> _item({
    required EntryMenuAction value,
    required String label,
    required IconData icon,
    bool danger = false,
  }) {
    final color = danger ? AppColors.danger : AppColors.ink2;
    return PopupMenuItem<EntryMenuAction>(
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