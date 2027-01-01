import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app_scope.dart';
import '../../core/theme/app_theme.dart';
import '../../state/settings_controller.dart';
import '../calendar/calendar_page.dart';
import '../editor/entry_editor_page.dart';
import '../entries/entries_page.dart';
import '../logs/run_log_page.dart';
import '../me/me_page.dart';
import '../update/update_page.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  /// 宽屏（桌面/横屏平板）启用左侧导航栏的断点。
  static const double wideBreakpoint = 900;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkUpdates());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      AppScope.of(context).session.inbox.load();
    }
  }

  Future<void> _checkUpdates() async {
    if (!mounted) return;
    final updates = AppScope.of(context).updates;
    final found = await updates.checkIfDue();
    if (!mounted || !found) return;
    final version = updates.latest?.version ?? '';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('发现新版本 $version'),
        action: SnackBarAction(
          label: '查看',
          onPressed: () => Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => const UpdatePage())),
        ),
      ),
    );
  }

  void _select(int index) {
    if (index == _index) return;
    setState(() => _index = index);
  }

  void _newEntry() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const EntryEditorPage()),
    );
  }

  void _focusSearch() {
    _select(0);
    EntriesPage.focusSearchRequest.value += 1;
  }

  void _importFiles() {
    _select(0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) EntriesPage.importFileRequest.value += 1;
    });
  }

  void _openUpdate() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const UpdatePage()));
  }

  void _openLogs() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const RunLogPage()));
  }

  bool get _isDesktop =>
      Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  Widget _shortcuts(Widget child) {
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): _newEntry,
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            _focusSearch,
        const SingleActivator(LogicalKeyboardKey.digit1, control: true): () =>
            _select(0),
        const SingleActivator(LogicalKeyboardKey.digit2, control: true): () =>
            _select(1),
        const SingleActivator(LogicalKeyboardKey.digit3, control: true): () =>
            _select(2),
        const SingleActivator(LogicalKeyboardKey.escape): () {
          final navigator = Navigator.of(context);
          if (navigator.canPop()) navigator.maybePop();
        },
      },
      child: Focus(autofocus: true, child: child),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final wide =
        MediaQuery.sizeOf(context).width >= AppShell.wideBreakpoint;
    final showDesktopChrome = wide && _isDesktop;
    final body = IndexedStack(
      index: _index,
      children: const [EntriesPage(), CalendarPage(), MePage()],
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
        statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
        systemStatusBarContrastEnforced: false,
        systemNavigationBarColor: AppColors.paper,
        systemNavigationBarDividerColor: AppColors.paper,
        systemNavigationBarIconBrightness: isDark
            ? Brightness.light
            : Brightness.dark,
        systemNavigationBarContrastEnforced: false,
      ),
      child: _shortcuts(
        Scaffold(
          backgroundColor: AppColors.paper,
          body: wide
              ? Column(
                  children: [
                    if (showDesktopChrome)
                      _DesktopMenuBar(
                        index: _index,
                        onSelect: _select,
                        onNewEntry: _newEntry,
                        onImportFiles: _importFiles,
                        onFocusSearch: _focusSearch,
                        onOpenUpdate: _openUpdate,
                        onOpenLogs: _openLogs,
                      ),
                    Expanded(
                      child: Row(
                        children: [
                          _SideRail(
                            index: _index,
                            onChanged: (value) => setState(() => _index = value),
                          ),
                          VerticalDivider(width: 1, color: AppColors.line),
                          Expanded(child: body),
                        ],
                      ),
                    ),
                  ],
                )
              : body,
          bottomNavigationBar: wide
              ? null
              : _BottomBar(
                  index: _index,
                  onChanged: (value) => setState(() => _index = value),
                ),
        ),
      ),
    );
  }
}

/// 桌面顶部菜单栏：只在桌面宽屏出现，把已有能力收拢成常见桌面菜单。
///
/// 菜单项复用现有快捷键与路由（新建、导入、搜索、切页、检查更新、运行日志），
/// 不改变手机/平板布局，也不引入新的数据字段。
class _DesktopMenuBar extends StatelessWidget {
  const _DesktopMenuBar({
    required this.index,
    required this.onSelect,
    required this.onNewEntry,
    required this.onImportFiles,
    required this.onFocusSearch,
    required this.onOpenUpdate,
    required this.onOpenLogs,
  });

  final int index;
  final ValueChanged<int> onSelect;
  final VoidCallback onNewEntry;
  final VoidCallback onImportFiles;
  final VoidCallback onFocusSearch;
  final VoidCallback onOpenUpdate;
  final VoidCallback onOpenLogs;

  MenuStyle get _barStyle => const MenuStyle(
    backgroundColor: WidgetStatePropertyAll(Colors.transparent),
    surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
    shadowColor: WidgetStatePropertyAll(Colors.transparent),
    elevation: WidgetStatePropertyAll(0),
    padding: WidgetStatePropertyAll(EdgeInsets.zero),
    shape: WidgetStatePropertyAll(RoundedRectangleBorder()),
  );

  MenuStyle get _popupMenuStyle => MenuStyle(
    backgroundColor: WidgetStatePropertyAll(AppColors.card),
    surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
    shadowColor: WidgetStatePropertyAll(AppColors.shadow),
    elevation: const WidgetStatePropertyAll(6),
    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 6)),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: AppColors.line),
      ),
    ),
  );

  ButtonStyle get _topButtonStyle => TextButton.styleFrom(
    foregroundColor: AppColors.ink,
    padding: const EdgeInsets.symmetric(horizontal: 10),
    minimumSize: const Size(0, 28),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    visualDensity: VisualDensity.compact,
    textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
  );

  ButtonStyle get _menuItemStyle => TextButton.styleFrom(
    foregroundColor: AppColors.ink,
    alignment: Alignment.centerLeft,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    minimumSize: const Size(212, 34),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    visualDensity: VisualDensity.compact,
    textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w400),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
  );

  Widget _shortcut(String label) => Text(
    label,
    style: TextStyle(fontSize: 11, color: AppColors.muted),
  );

  Widget _check(bool selected) => SizedBox(
    width: 16,
    child: selected
        ? Icon(Icons.check, size: 16, color: AppColors.accentDeep)
        : null,
  );

  Widget _submenu({
    required Key key,
    required String label,
    required List<Widget> children,
    IconData? leadingIcon,
  }) {
    return SubmenuButton(
      key: key,
      style: _topButtonStyle,
      menuStyle: _popupMenuStyle,
      leadingIcon: leadingIcon == null
          ? null
          : Icon(leadingIcon, size: 16, color: AppColors.muted),
      menuChildren: children,
      child: Text(label),
    );
  }

  Widget _item({
    Key? key,
    required String label,
    required VoidCallback? onPressed,
    IconData? leadingIcon,
    bool leadingSelected = false,
    bool reserveLeading = false,
    String? shortcut,
    Widget? trailing,
  }) {
    final Widget? leading = leadingSelected || leadingIcon != null || reserveLeading
        ? (leadingSelected
              ? _check(true)
              : leadingIcon != null
              ? Icon(leadingIcon, size: 16, color: AppColors.muted)
              : _check(false))
        : null;
    return MenuItemButton(
      key: key,
      onPressed: onPressed,
      style: _menuItemStyle,
      leadingIcon: leading,
      trailingIcon: shortcut == null ? trailing : _shortcut(shortcut),
      child: Text(label),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppScope.of(context).settings;
    return Container(
      key: const ValueKey('desktop-menu-bar'),
      height: 36,
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: AppColors.card,
        border: Border(bottom: BorderSide(color: AppColors.line)),
      ),
      child: Padding(
        padding: const EdgeInsets.only(left: 8),
        child: AnimatedBuilder(
          animation: settings,
          builder: (context, _) {
            final fontOptions = <Widget>[
              for (final option in SettingsController.bodyFontScaleOptions)
                MenuItemButton(
                  key: ValueKey(
                    'desktop-menu-font-${option.toStringAsFixed(2)}',
                  ),
                  onPressed: () => settings.setBodyFontScale(option),
                  style: _menuItemStyle,
                  leadingIcon: _check(
                    (settings.bodyFontScale - option).abs() < 0.001,
                  ),
                  trailingIcon: Text(
                    '${(option * 100).round()}%',
                    style: TextStyle(fontSize: 11, color: AppColors.muted),
                  ),
                  child: Text(SettingsController.bodyFontScaleLabel(option)),
                ),
            ];
            return MenuBar(
              style: _barStyle,
              children: [
                _submenu(
                  key: const ValueKey('desktop-menu-file'),
                  label: '文件',
                  children: [
                    _item(
                      key: const ValueKey('desktop-menu-new'),
                      label: '新建条目',
                      leadingIcon: Icons.add,
                      shortcut: 'Ctrl+N',
                      onPressed: onNewEntry,
                    ),
                    _item(
                      key: const ValueKey('desktop-menu-import'),
                      label: '导入文件',
                      leadingIcon: Icons.file_upload_outlined,
                      onPressed: onImportFiles,
                    ),
                  ],
                ),
                _submenu(
                  key: const ValueKey('desktop-menu-edit'),
                  label: '编辑',
                  children: [
                    _item(
                      key: const ValueKey('desktop-menu-find'),
                      label: '查找',
                      leadingIcon: Icons.search,
                      shortcut: 'Ctrl+F',
                      onPressed: onFocusSearch,
                    ),
                  ],
                ),
                _submenu(
                  key: const ValueKey('desktop-menu-view'),
                  label: '视图',
                  children: [
                    _item(
                      key: const ValueKey('desktop-menu-tab-0'),
                      label: '条目',
                      leadingSelected: index == 0,
                      reserveLeading: true,
                      shortcut: 'Ctrl+1',
                      onPressed: () => onSelect(0),
                    ),
                    _item(
                      key: const ValueKey('desktop-menu-tab-1'),
                      label: '日历',
                      leadingSelected: index == 1,
                      reserveLeading: true,
                      shortcut: 'Ctrl+2',
                      onPressed: () => onSelect(1),
                    ),
                    _item(
                      key: const ValueKey('desktop-menu-tab-2'),
                      label: '我的',
                      leadingSelected: index == 2,
                      reserveLeading: true,
                      shortcut: 'Ctrl+3',
                      onPressed: () => onSelect(2),
                    ),
                    SubmenuButton(
                      key: const ValueKey('desktop-menu-font-scale'),
                      style: _menuItemStyle,
                      menuStyle: _popupMenuStyle,
                      leadingIcon: Icon(
                        Icons.format_size,
                        size: 16,
                        color: AppColors.muted,
                      ),
                      menuChildren: fontOptions,
                      child: const Text('阅读字号'),
                    ),
                  ],
                ),
                _submenu(
                  key: const ValueKey('desktop-menu-help'),
                  label: '帮助',
                  children: [
                    _item(
                      key: const ValueKey('desktop-menu-update'),
                      label: '检查更新',
                      leadingIcon: Icons.system_update_alt,
                      onPressed: onOpenUpdate,
                    ),
                    _item(
                      key: const ValueKey('desktop-menu-logs'),
                      label: '运行日志',
                      leadingIcon: Icons.receipt_long_outlined,
                      onPressed: onOpenLogs,
                    ),
                    _item(
                      key: const ValueKey('desktop-menu-about'),
                      label: '关于SlipBook',
                      leadingIcon: Icons.info_outline,
                      onPressed: () => onSelect(2),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// 宽屏左侧导航栏：图标 + 文字，选中项用浅色胶囊底，避免桌面端仍像
/// 被拉宽的手机界面。
class _SideRail extends StatelessWidget {
  const _SideRail({required this.index, required this.onChanged});

  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final items = <({IconData icon, IconData active, String label})>[
      (
        icon: Icons.article_outlined,
        active: Icons.article,
        label: '条目',
      ),
      (
        icon: Icons.calendar_month_outlined,
        active: Icons.calendar_month,
        label: '日历',
      ),
      (icon: Icons.person_outline, active: Icons.person, label: '我的'),
    ];
    return Container(
      width: 104,
      color: AppColors.card,
      child: SafeArea(
        right: false,
        child: Column(
          children: [
            const SizedBox(height: 22),
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: AppColors.accentDeep,
                borderRadius: BorderRadius.circular(13),
              ),
              alignment: Alignment.center,
              child: const Icon(Icons.menu_book_rounded, color: Colors.white),
            ),
            const SizedBox(height: 8),
            Text(
              'SlipBook',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 22),
            for (var i = 0; i < items.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: _SideRailItem(
                  index: i,
                  icon: items[i].icon,
                  activeIcon: items[i].active,
                  label: items[i].label,
                  selected: index == i,
                  onTap: () => onChanged(i),
                ),
              ),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(
                'Ctrl+N 新建',
                style: TextStyle(fontSize: 10, color: AppColors.muted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SideRailItem extends StatelessWidget {
  const _SideRailItem({
    required this.index,
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final int index;
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      button: true,
      label: '导航-$label',
      child: Tooltip(
        message: label,
        child: InkWell(
          key: ValueKey('shell-nav-$index'),
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: selected
                  ? AppColors.accentDeep.withValues(alpha: 0.11)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  selected ? activeIcon : icon,
                  size: 23,
                  color: selected ? AppColors.accentDeep : AppColors.muted,
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected ? AppColors.accentDeep : AppColors.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.index, required this.onChanged});

  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Container(
      padding: EdgeInsets.only(bottom: bottom),
      decoration: BoxDecoration(
        color: AppColors.card,
        border: Border(top: BorderSide(color: AppColors.line)),
      ),
      child: SizedBox(
        height: 62,
        child: Row(
          children: [
            _NavItem(
              icon: Icons.article_outlined,
              activeIcon: Icons.article,
              label: '条目',
              selected: index == 0,
              onTap: () => onChanged(0),
            ),
            _NavItem(
              icon: Icons.calendar_month_outlined,
              activeIcon: Icons.calendar_month,
              label: '日历',
              selected: index == 1,
              onTap: () => onChanged(1),
            ),
            _NavItem(
              icon: Icons.person_outline,
              activeIcon: Icons.person,
              label: '我的',
              selected: index == 2,
              onTap: () => onChanged(2),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Semantics(
        selected: selected,
        button: true,
        label: label,
        child: InkWell(
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                selected ? activeIcon : icon,
                size: 22,
                color: selected ? AppColors.accentDeep : AppColors.muted,
              ),
              const SizedBox(height: 3),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  color: selected ? AppColors.accentDeep : AppColors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}