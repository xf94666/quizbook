import 'package:material_ui/material_ui.dart';

import '../../app_scope.dart';
import '../../core/theme/app_theme.dart';
import '../../data/storage/image_processor.dart';
import '../../state/session_controller.dart';
import '../../state/settings_controller.dart';
import '../../widgets/name_input_dialog.dart';
import '../account/account_page.dart';
import '../backup/backup_page.dart';
import '../categories/category_manager_page.dart';
import '../inbox/inbox_page.dart';
import '../logs/run_log_page.dart';
import '../nearby/nearby_page.dart';
import '../tags/tag_manager_page.dart';
import '../templates/template_manager_page.dart';
import '../trash/trash_page.dart';
import '../update/update_page.dart';

class MePage extends StatelessWidget {
  const MePage({super.key});

  String _themeLabel(ThemeMode mode) {
    return switch (mode) {
      ThemeMode.light => '浅色',
      ThemeMode.dark => '深色',
      ThemeMode.system => '跟随系统',
    };
  }

  Future<void> _pickTheme(BuildContext context) async {
    final settings = AppScope.of(context).settings;
    final picked = await showDialog<ThemeMode>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('主题'),
        children: [
          for (final option in const [
            (ThemeMode.system, '跟随系统'),
            (ThemeMode.light, '浅色'),
            (ThemeMode.dark, '深色'),
          ])
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(option.$1),
              child: Row(
                children: [
                  Icon(
                    settings.themeMode == option.$1
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    size: 18,
                    color: settings.themeMode == option.$1
                        ? AppColors.accentDeep
                        : AppColors.muted,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    option.$2,
                    style: TextStyle(fontSize: 14, color: AppColors.ink),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    if (picked == null) return;
    await settings.setThemeMode(picked);
  }

  Future<void> _pickFontScale(BuildContext context) async {
    final settings = AppScope.of(context).settings;
    final picked = await showDialog<double>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('阅读字号'),
        children: [
          for (final option in SettingsController.bodyFontScaleOptions)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(option),
              child: Row(
                children: [
                  Icon(
                    (settings.bodyFontScale - option).abs() < 0.001
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    size: 18,
                    color: (settings.bodyFontScale - option).abs() < 0.001
                        ? AppColors.accentDeep
                        : AppColors.muted,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '${SettingsController.bodyFontScaleLabel(option)}（${(option * 100).round()}%）',
                    style: TextStyle(fontSize: 14, color: AppColors.ink),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    if (picked == null) return;
    await settings.setBodyFontScale(picked);
  }

  Future<void> _pickImageQuality(BuildContext context) async {
    final settings = AppScope.of(context).settings;
    final picked = await showDialog<ImageImportQuality>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('图片导入质量'),
        children: [
          for (final option in ImageImportQuality.values)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(option),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(
                      settings.imageImportQuality == option
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      size: 18,
                      color: settings.imageImportQuality == option
                          ? AppColors.accentDeep
                          : AppColors.muted,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          option.label,
                          style: TextStyle(
                            fontSize: 14,
                            color: AppColors.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          option.detail,
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    if (picked == null) return;
    await settings.setImageImportQuality(picked);
  }

  Future<void> _renameDevice(
    BuildContext context,
    SessionController session,
  ) async {
    final value = await showNameInputDialog(
      context,
      title: '本机名称',
      initialValue: session.deviceName,
      hint: '用来区分多台设备',
      maxLength: 24,
    );
    if (value == null || !context.mounted) return;
    await session.renameDevice(value);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('本机名称已更新')));
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final entries = scope.entries;
    final files = scope.files;
    final session = scope.session;
    final updates = scope.updates;
    final inbox = session.inbox;
    final templates = session.templates;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width >= 900 ? 1100 : 760),
            child: ListenableBuilder(
              listenable: Listenable.merge([
                session,
                entries,
                files,
                updates,
                inbox,
                templates,
              ]),
              builder: (context, _) {
                return ListView(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 40),
                  children: [
                    Text(
                      '我的',
                      style: TextStyle(
                        fontSize: 30,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                        letterSpacing: -0.7,
                      ),
                    ),
                    const SizedBox(height: 16),
                    _ProfileCard(
                      entryCount: entries.all.length,
                      categoryCount: entries.categoryCount,
                      name: session.account?.name ?? '本机',
                      subtitle: session.loggedIn
                          ? session.account!.server
                          : '数据只保存在这台设备',
                      avatar: session.account?.name.isNotEmpty == true
                          ? session.account!.name.substring(0, 1)
                          : '拾',
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const AccountPage(),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    const _SectionLabel('账号与同步'),
                    _SettingsGroup(
                      children: [
                        _InfoRow(
                          icon: Icons.person_outline,
                          title: session.loggedIn ? '账号' : '登录账号',
                          value: session.loggedIn
                              ? session.account!.name
                              : '本机',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const AccountPage(),
                            ),
                          ),
                        ),
                        if (session.loggedIn) ...[
                          const Divider(height: 1, indent: 44),
                          _InfoRow(
                            icon: Icons.cloud_outlined,
                            title: '同步',
                            value: session.sync.label,
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const AccountPage(),
                              ),
                            ),
                          ),
                        ],
                        const Divider(height: 1, indent: 44),
                        _InfoRow(
                          icon: Icons.devices_outlined,
                          title: '本机名称',
                          value: session.deviceName,
                          onTap: () => _renameDevice(context, session),
                        ),
                        const Divider(height: 1, indent: 44),
                        _InfoRow(
                          icon: Icons.wifi_tethering,
                          title: '附近设备',
                          value: '局域网传输',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const NearbyPage(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    const _SectionLabel('外观'),
                    _SettingsGroup(
                      children: [
                        _InfoRow(
                          icon: Icons.palette_outlined,
                          title: '主题',
                          value: _themeLabel(scope.settings.themeMode),
                          onTap: () => _pickTheme(context),
                        ),
                        const Divider(height: 1, indent: 44),
                        _InfoRow(
                          icon: Icons.format_size,
                          title: '阅读字号',
                          value: SettingsController.bodyFontScaleLabel(
                            scope.settings.bodyFontScale,
                          ),
                          onTap: () => _pickFontScale(context),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    const _SectionLabel('数据'),
                    _SettingsGroup(
                      children: [
                        _InfoRow(
                          icon: Icons.inbox_outlined,
                          title: '待导入',
                          value: inbox.count == 0 ? '空' : '${inbox.count} 项',
                          valueColor: inbox.count == 0
                              ? null
                              : AppColors.accentDeep,
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const InboxPage(),
                            ),
                          ),
                        ),
                        const Divider(height: 1, indent: 44),
                        _InfoRow(
                          icon: Icons.article_outlined,
                          title: '条目',
                          value: '${entries.all.length} 条',
                        ),
                        const Divider(height: 1, indent: 44),
                        _InfoRow(
                          icon: Icons.import_export_outlined,
                          title: '导入 / 导出',
                          value: 'ZIP',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const BackupPage(),
                            ),
                          ),
                        ),
                        const Divider(height: 1, indent: 44),
                        _InfoRow(
                          icon: Icons.folder_outlined,
                          title: '分类',
                          value: '${entries.categoryCount} 个',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const CategoryManagerPage(),
                            ),
                          ),
                        ),
                        const Divider(height: 1, indent: 44),
                        _InfoRow(
                          icon: Icons.local_offer_outlined,
                          title: '标签',
                          value: '${entries.tagCount} 个',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const TagManagerPage(),
                            ),
                          ),
                        ),
                        const Divider(height: 1, indent: 44),
                        _InfoRow(
                          icon: Icons.bookmarks_outlined,
                          title: '模板',
                          value: '${templates.count} 个',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const TemplateManagerPage(),
                            ),
                          ),
                        ),
                        const Divider(height: 1, indent: 44),
                        _InfoRow(
                          icon: Icons.delete_outline,
                          title: '垃圾站',
                          value: '${entries.trash.length} 项',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const TrashPage(),
                            ),
                          ),
                        ),
                        const Divider(height: 1, indent: 44),
                        _InfoRow(
                          icon: Icons.photo_size_select_large_outlined,
                          title: '图片导入',
                          value: scope.settings.imageImportQuality.label,
                          onTap: () => _pickImageQuality(context),
                        ),
                        const Divider(height: 1, indent: 44),
                        const _InfoRow(
                          icon: Icons.storage_outlined,
                          title: '存储',
                          value: 'SQLite · 本机',
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    const _SectionLabel('关于'),
                    _SettingsGroup(
                      children: [
                        _InfoRow(
                          icon: Icons.auto_stories_outlined,
                          title: '拾笺',
                          value: updates.currentVersion,
                        ),
                        const Divider(height: 1, indent: 44),
                        _InfoRow(
                          icon: Icons.system_update_alt,
                          title: '检查更新',
                          value: updates.hasUpdate
                              ? '有新版本 ${updates.latest!.version}'
                              : updates.latest == null
                              ? '检查'
                              : '已是最新',
                          valueColor: updates.hasUpdate
                              ? AppColors.accentDeep
                              : null,
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const UpdatePage(),
                            ),
                          ),
                        ),
                        const Divider(height: 1, indent: 44),
                        const _InfoRow(
                          icon: Icons.code,
                          title: '运行环境',
                          value: 'Flutter',
                        ),
                        const Divider(height: 1, indent: 44),
                        _InfoRow(
                          icon: Icons.receipt_long_outlined,
                          title: '运行日志',
                          value: '查看',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const RunLogPage(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 26),
                    Center(
                      child: Text(
                        '拾笺 · 把资料、记录和想法放在一条时间轴上',
                        style: TextStyle(fontSize: 11, color: AppColors.muted),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({
    required this.entryCount,
    required this.categoryCount,
    required this.name,
    required this.subtitle,
    required this.avatar,
    required this.onTap,
  });

  final int entryCount;
  final int categoryCount;
  final String name;
  final String subtitle;
  final String avatar;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.line),
            boxShadow: [
              BoxShadow(
                color: AppColors.shadow,
                blurRadius: 20,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.accentSoft,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  avatar,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: AppColors.accentDeep,
                  ),
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: AppColors.ink,
                      ),
                    ),
                    SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '$entryCount',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: AppColors.accentDeep,
                    ),
                  ),
                  Text(
                    '$categoryCount 个分类',
                    style: TextStyle(
                      fontSize: 10,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 7),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: AppColors.muted,
        ),
      ),
    );
  }
}

class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(children: children),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.title,
    required this.value,
    this.onTap,
    this.valueColor,
  });

  final IconData icon;
  final String title;
  final String value;
  final VoidCallback? onTap;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      child: Row(
        children: [
          Icon(icon, size: 19, color: AppColors.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              style: TextStyle(fontSize: 14, color: AppColors.ink),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 12,
              color: valueColor ?? AppColors.muted,
              fontWeight: valueColor == null
                  ? FontWeight.w400
                  : FontWeight.w600,
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 3),
            Icon(Icons.chevron_right, size: 17, color: AppColors.muted),
          ],
        ],
      ),
    );
    if (onTap == null) return row;
    return InkWell(onTap: onTap, child: row);
  }
}
