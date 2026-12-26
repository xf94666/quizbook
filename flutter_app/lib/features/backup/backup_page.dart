import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../app_scope.dart';
import '../../core/theme/app_theme.dart';
import '../../data/backup/data_exporter.dart';
import '../../data/storage/file_store.dart';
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
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListenableBuilder(
            listenable: Listenable.merge([
              entries,
              files,
              templates,
              scope.session,
            ]),
            builder: (context, _) {
              final last = scope.session.lastAutoBackupAt;
              return ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 30),
                children: [
                  const Text(
                    '备份与恢复',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    '导出包会附带 manifest 校验清单；导入时会逐项核对并列出失败原因。',
                    style: TextStyle(fontSize: 12, color: AppColors.muted),
                  ),
                  const SizedBox(height: 16),
                  _Card(
                    title: '当前数据',
                    child: Column(
                      children: [
                        _StatRow(label: '条目', value: entries.all.length),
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
                        const Text(
                          '把当前全部条目、分类、模板和资料原件打包为 ZIP。',
                          style: TextStyle(fontSize: 12, color: AppColors.muted),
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
                              style: const TextStyle(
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
                        const Text(
                          '选择旧版或本应用导出的 ZIP，导入前会自动备份数据库，并核对压缩包里的全部记录与原件。',
                          style: TextStyle(fontSize: 12, color: AppColors.muted),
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
                              ? '每天自动备份一次，保留最近 5 份。'
                              : '每天自动备份一次 · 最近：${_formatTime(last)}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.muted,
                          ),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: _busy || scope.session.autoBackupRunning
                              ? null
                              : _backupNow,
                          icon: const Icon(Icons.backup_outlined),
                          label: Text(
                            scope.session.autoBackupRunning ? '正在备份…' : '立即备份',
                          ),
                        ),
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
            style: const TextStyle(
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
              style: const TextStyle(fontSize: 13, color: AppColors.ink2),
            ),
          ),
          Text(
            '$value',
            style: const TextStyle(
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
