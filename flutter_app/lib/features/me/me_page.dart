import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../app_scope.dart';
import '../../core/theme/app_theme.dart';
import '../../data/backup/data_exporter.dart';
import '../../data/models/entry.dart';
import '../../data/models/library_file.dart';
import '../../data/storage/file_store.dart';
import '../../state/entries_controller.dart';
import '../../state/session_controller.dart';
import '../../widgets/name_input_dialog.dart';
import '../account/account_page.dart';
import '../categories/category_manager_page.dart';
import '../inbox/inbox_page.dart';
import '../legacy/legacy_import_page.dart';
import '../logs/run_log_page.dart';
import '../nearby/nearby_page.dart';
import '../tags/tag_manager_page.dart';
import '../trash/trash_page.dart';
import '../update/update_page.dart';

class MePage extends StatelessWidget {
  const MePage({super.key});

  Future<void> _exportAll(
    BuildContext context,
    SessionController session,
    List<Entry> entries,
    List<LibraryFile> files,
    List<String> categories,
  ) async {
    try {
      final exporter = DataExporter(
        entries: entries,
        files: files,
        categories: categories,
        store: FileStore.instance,
        accountName: session.account?.name ?? '本机',
      );
      final bytes = await exporter.build();
      final uri = await FilePicker.saveFile(
        fileName: exporter.fileName,
        bytes: bytes,
        mimeType: 'application/zip',
        dialogTitle: '导出全部数据',
      );
      if (uri == null || !context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('已导出 ${exporter.fileName}')));
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('导出失败：$error')));
    }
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

  Future<void> _createTaxonomy(
    BuildContext context,
    EntriesController entries, {
    required bool isTag,
  }) async {
    final label = isTag ? '标签' : '分类';
    final value = await showNameInputDialog(
      context,
      title: '新建$label',
      hint: '$label名称',
      confirmLabel: '创建',
    );
    if (value == null || !context.mounted) return;
    final added = isTag
        ? await entries.createTag(value)
        : await entries.createCategory(value);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(added ? '已创建$label「$value」' : '这个$label已经存在')),
      );
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final entries = scope.entries;
    final files = scope.files;
    final session = scope.session;
    final updates = scope.updates;
    final inbox = session.inbox;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListenableBuilder(
              listenable: Listenable.merge([
                session,
                entries,
                files,
                updates,
                inbox,
              ]),
              builder: (context, _) {
                return ListView(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 40),
                  children: [
                    const Text(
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
                      children: const [
                        _InfoRow(
                          icon: Icons.palette_outlined,
                          title: '主题',
                          value: '浅色',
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
                          icon: Icons.file_download_outlined,
                          title: '导入旧版数据',
                          value: 'ZIP',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const LegacyImportPage(),
                            ),
                          ),
                        ),
                        const Divider(height: 1, indent: 44),
                        _InfoRow(
                          icon: Icons.file_upload_outlined,
                          title: '导出全部数据',
                          value: 'ZIP',
                          onTap: () => _exportAll(
                            context,
                            session,
                            entries.all,
                            files.files,
                            entries.categories,
                          ),
                        ),
                        const Divider(height: 1, indent: 44),
                        _InfoRow(
                          icon: Icons.folder_outlined,
                          title: '分类',
                          value: '${entries.categoryCount} 个',
                          addTooltip: '新建分类',
                          onAdd: () =>
                              _createTaxonomy(context, entries, isTag: false),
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
                          addTooltip: '新建标签',
                          onAdd: () =>
                              _createTaxonomy(context, entries, isTag: true),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const TagManagerPage(),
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
                    const Center(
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
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.line),
            boxShadow: const [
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
                decoration: const BoxDecoration(
                  color: AppColors.accentSoft,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  avatar,
                  style: const TextStyle(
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
                      style: const TextStyle(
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
                      style: const TextStyle(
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
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: AppColors.accentDeep,
                    ),
                  ),
                  Text(
                    '$categoryCount 个分类',
                    style: const TextStyle(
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
        style: const TextStyle(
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
    this.onAdd,
    this.addTooltip,
  });

  final IconData icon;
  final String title;
  final String value;
  final VoidCallback? onTap;
  final Color? valueColor;
  final VoidCallback? onAdd;
  final String? addTooltip;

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
              style: const TextStyle(fontSize: 14, color: AppColors.ink),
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
          if (onAdd != null)
            IconButton(
              tooltip: addTooltip,
              onPressed: onAdd,
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.all(4),
              constraints: const BoxConstraints.tightFor(width: 32, height: 32),
              icon: const Icon(
                Icons.add,
                size: 18,
                color: AppColors.accentDeep,
              ),
            ),
          if (onTap != null) ...[
            const SizedBox(width: 3),
            const Icon(Icons.chevron_right, size: 17, color: AppColors.muted),
          ],
        ],
      ),
    );
    if (onTap == null) return row;
    return InkWell(onTap: onTap, child: row);
  }
}
