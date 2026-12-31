import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../app_scope.dart';
import '../../core/theme/app_theme.dart';
import '../../data/backup/auto_backup.dart';
import '../../data/backup/backup_bridge.dart';
import '../../data/backup/data_exporter.dart';
import '../../data/storage/file_store.dart';
import '../../state/settings_controller.dart';
import '../legacy/legacy_import_page.dart';

class BackupPage extends StatefulWidget {
  const BackupPage({super.key});

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  bool _busy = false;
  ExportResult? _result;
  String? _error;
  List<AutoBackupEntry> _backups = const [];
  String _backupLocation = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshBackupState());
  }

  Future<void> _refreshBackupState() async {
    if (!mounted) return;
    final session = AppScope.of(context).session;
    try {
      final location = await session.autoBackupDirectoryDisplay();
      final backups = await session.listAutoBackups();
      if (!mounted) return;
      setState(() {
        _backupLocation = location;
        _backups = backups;
      });
    } catch (_) {}
  }

  Future<void> _exportAll() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final scope = AppScope.of(context);
      final session = scope.session;
      final exporter = DataExporter(
        entries: scope.entries.all,
        files: scope.files.files,
        categories: scope.entries.categories,
        templates: session.templates.templates,
        store: FileStore.instance,
        accountName: session.account?.name ?? '本机',
      );
      final result = await exporter.buildResult();
      final uri = await FilePicker.saveFile(
        fileName: result.fileName,
        bytes: result.bytes,
        mimeType: 'application/zip',
        dialogTitle: '导出全部数据',
      );
      if (!mounted) return;
      setState(() => _result = result);
      if (uri == null) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              '已导出 ${result.manifest.entryCount} 条条目 · '
              '${result.manifest.originalCount} 份原件',
            ),
          ),
        );
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _backupNow() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final session = AppScope.of(context).session;
      final result = await session.backupNow();
      await _refreshBackupState();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              result == null
                  ? '当前没有可备份的数据库'
                  : '已自动备份 ${result.export.manifest.entryCount} 条条目',
            ),
          ),
        );
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickBackupInterval(BuildContext context) async {
    final settings = AppScope.of(context).settings;
    final picked = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('自动备份周期'),
        children: [
          for (final hours in SettingsController.autoBackupIntervalOptions)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(hours),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(
                      settings.autoBackupIntervalHours == hours
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      size: 18,
                      color: settings.autoBackupIntervalHours == hours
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
                          SettingsController.autoBackupIntervalLabel(hours),
                          style: TextStyle(fontSize: 14, color: AppColors.ink),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '保留最近 ${AutoBackupService.keepCountFor(hours)} 份',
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
    await settings.setAutoBackupIntervalHours(picked);
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final entries = scope.entries;
    final files = scope.files;
    final templates = scope.session.templates;
    return Scaffold(
      backgroundColor: AppColors.paper,
      appBar: AppBar(
        leading: IconButton(
          tooltip: '返回',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back),
        ),
        title: const Text('导入与导出'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width >= 900 ? 1100 : 760,
          ),
          child: ListenableBuilder(
            listenable: Listenable.merge([
              entries,
              files,
              templates,
              scope.session,
              scope.settings,
            ]),
            builder: (context, _) {
              final last = scope.session.lastAutoBackupAt;
              final intervalHours = scope.settings.autoBackupIntervalHours;
              final intervalLabel = SettingsController.autoBackupIntervalLabel(
                intervalHours,
              );
              return ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 30),
                children: [
                  Text(
                    '备份与恢复',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '导出包会附带 manifest 校验清单；导入时会逐项核对并列出失败原因。',
                    style: TextStyle(fontSize: 12, color: AppColors.muted),
                  ),
                  const SizedBox(height: 16),
                  _Card(
                    title: '当前数据',
                    child: Column(
                      children: [
                        _StatRow(label: '条目数', value: entries.all.length),
                        _StatRow(label: '资料', value: files.files.length),
                        _StatRow(label: '分类', value: entries.categoryCount),
                        _StatRow(label: '标签', value: entries.tagCount),
                        _StatRow(label: '模板', value: templates.count),
                      ],
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    _Banner(text: _error!, danger: true),
                  ],
                  const SizedBox(height: 12),
                  _Card(
                    title: '导出',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '把当前全部条目、分类、模板和资料原件打包为 ZIP。',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.muted,
                          ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _busy ? null : _exportAll,
                          icon: const Icon(Icons.file_upload_outlined),
                          label: Text(_busy ? '正在处理…' : '导出 ZIP'),
                        ),
                        if (_result != null) ...[
                          const SizedBox(height: 12),
                          _Banner(
                            text:
                                '已导出 ${_result!.manifest.entryCount} 条条目 · '
                                '${_result!.manifest.recordCount} 条记录 · '
                                '${_result!.manifest.fileCount} 份资料 · '
                                '${_result!.manifest.originalCount} 份原件',
                            danger: false,
                          ),
                          for (final warning in _result!.warnings) ...[
                            const SizedBox(height: 6),
                            Text(
                              '· $warning',
                              style: TextStyle(
                                fontSize: 11,
                                color: AppColors.amber,
                              ),
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  _Card(
                    title: '导入',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '选择旧版或本应用导出的 ZIP，导入前会自动备份数据库，并核对压缩包里的全部记录与原件。',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.muted,
                          ),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: _busy
                              ? null
                              : () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => const LegacyImportPage(),
                                  ),
                                ),
                          icon: const Icon(Icons.file_download_outlined),
                          label: const Text('选择 ZIP 导入'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  _Card(
                    title: '自动备份',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          last == null
                              ? '$intervalLabel自动备份一次，保留最近 ${AutoBackupService.keepCountFor(intervalHours)} 份。'
                              : '$intervalLabel自动备份一次 · 最近：${_formatTime(last)}',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.muted,
                          ),
                        ),
                        const SizedBox(height: 4),
                        SelectableText(
                          _backupLocation.isEmpty
                              ? '保存位置：读取中…'
                              : '保存位置：$_backupLocation',
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.5,
                            color: AppColors.muted,
                          ),
                        ),
                        const SizedBox(height: 6),
                        InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => _pickBackupInterval(context),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.schedule_outlined,
                                  size: 18,
                                  color: AppColors.muted,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '备份周期',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: AppColors.ink,
                                    ),
                                  ),
                                ),
                                Text(
                                  intervalLabel,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: AppColors.accentDeep,
                                  ),
                                ),
                                const SizedBox(width: 2),
                                Icon(
                                  Icons.chevron_right,
                                  size: 18,
                                  color: AppColors.muted,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        OutlinedButton.icon(
                          onPressed: _busy || scope.session.autoBackupRunning
                              ? null
                              : _backupNow,
                          icon: const Icon(Icons.backup_outlined),
                          label: Text(
                            scope.session.autoBackupRunning ? '正在备份…' : '立即备份',
                          ),
                        ),
                        if (_backups.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          const Divider(height: 1),
                          const SizedBox(height: 10),
                          Text(
                            '备份记录',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppColors.ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          for (final backup in _backups)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              leading: Icon(
                                Icons.archive_outlined,
                                size: 20,
                                color: AppColors.accent,
                              ),
                              title: Text(
                                backup.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.ink,
                                ),
                              ),
                              subtitle: Text(
                                '${_formatTime(backup.modified)} · ${_formatSize(backup.size)}',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppColors.muted,
                                ),
                              ),
                              trailing: Icon(
                                Icons.chevron_right,
                                size: 18,
                                color: AppColors.muted,
                              ),
                              onTap: () => _showBackupInfo(backup),
                            ),
                        ],
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  String _formatTime(DateTime value) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${value.year}-${two(value.month)}-${two(value.day)} '
        '${two(value.hour)}:${two(value.minute)}';
  }

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  void _showBackupInfo(AutoBackupEntry backup) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '备份详情',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 14),
              _InfoLine(label: '文件', value: backup.name),
              _InfoLine(label: '时间', value: _formatTime(backup.modified)),
              _InfoLine(label: '大小', value: _formatSize(backup.size)),
              const SizedBox(height: 6),
              Text(
                '保存位置',
                style: TextStyle(fontSize: 11, color: AppColors.muted),
              ),
              const SizedBox(height: 2),
              SelectableText(
                backup.location,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.5,
                  color: AppColors.ink2,
                ),
              ),
              if (Platform.isWindows && File(backup.location).existsSync()) ...[
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: () {
                    Process.start('explorer.exe', [
                      '/select,',
                      backup.location,
                    ], mode: ProcessStartMode.detached);
                    Navigator.of(sheetContext).pop();
                  },
                  icon: const Icon(Icons.folder_open_outlined, size: 18),
                  label: const Text('打开所在位置'),
                ),
              ] else if (Platform.isAndroid) ...[
                const SizedBox(height: 10),
                Text(
                  BackupBridge.backupLocationHint(backup.location),
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.5,
                    color: AppColors.muted,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 48,
            child: Text(
              label,
              style: TextStyle(fontSize: 12, color: AppColors.muted),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(fontSize: 13, color: AppColors.ink),
            ),
          ),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

class _StatRow extends StatelessWidget {
  const _StatRow({required this.label, required this.value});

  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: 13, color: AppColors.ink2),
            ),
          ),
          Text(
            '$value',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppColors.ink,
            ),
          ),
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text, required this.danger});

  final String text;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: danger ? AppColors.dangerSoft : AppColors.accentSoft,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          height: 1.5,
          color: danger ? AppColors.danger : AppColors.accentDeep,
        ),
      ),
    );
  }
}
