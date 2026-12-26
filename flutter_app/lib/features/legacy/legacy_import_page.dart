import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../app_scope.dart';
import '../../core/theme/app_theme.dart';
import '../../data/legacy/legacy_importer.dart';

class LegacyImportPage extends StatefulWidget {
  const LegacyImportPage({super.key});

  @override
  State<LegacyImportPage> createState() => _LegacyImportPageState();
}

class _LegacyImportPageState extends State<LegacyImportPage> {
  File? _file;
  LegacyInspection? _inspection;
  LegacyImportReport? _report;
  String? _error;
  bool _busy = false;

  Future<void> _pick() async {
    if (_busy) return;
    setState(() {
      _error = null;
      _report = null;
    });
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['zip'],
      );
      final path = result.isEmpty ? null : result.first.path;
      if (path == null || !mounted) return;
      final file = File(path);
      final inspection = await AppScope.of(context).session.inspectLegacy(file);
      if (!mounted) return;
      setState(() {
        _file = file;
        _inspection = inspection;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '$error');
    }
  }

  Future<void> _import() async {
    final file = _file;
    if (file == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final report = await AppScope.of(context).session.importLegacy(file);
      if (!mounted) return;
      setState(() => _report = report);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final inspection = _inspection;
    final report = _report;
    return Scaffold(
      backgroundColor: AppColors.paper,
      appBar: AppBar(
        leading: IconButton(
          tooltip: '返回',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back),
        ),
        title: const Text('导入旧版'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 30),
            children: [
              const Text(
                '导入旧版 ZIP',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                '选择旧版「我的 → 导出全部数据」生成的 ZIP。'
                '导入前会自动备份当前数据库；重复导入不会重复添加。',
                style: TextStyle(fontSize: 12, color: AppColors.muted),
              ),
              const SizedBox(height: 18),
              if (_error != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.dangerSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _error!,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.danger,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (report != null)
                _ReportCard(
                  report: report,
                  busy: _busy,
                  onRetry: _import,
                )
              else if (inspection != null)
                _InspectCard(
                  inspection: inspection,
                  busy: _busy,
                  onImport: _import,
                  onPickAnother: _pick,
                )
              else
                _PickCard(busy: _busy, onPick: _pick),
              if (inspection != null && report == null) ...[
                const SizedBox(height: 12),
                const Text(
                  '资料原件会复制到新版自己的目录，旧版文件不会被删除。',
                  style: TextStyle(fontSize: 11, color: AppColors.muted),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PickCard extends StatelessWidget {
  const _PickCard({required this.busy, required this.onPick});

  final bool busy;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.folder_zip_outlined,
            size: 42,
            color: AppColors.accent,
          ),
          const SizedBox(height: 12),
          const Text(
            '还没有选择 ZIP',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            '建议先在旧版里导出，文件名类似 QuizBook-export-20261225-201702.zip。',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: AppColors.muted),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: busy ? null : onPick,
            child: const Text('选择 ZIP'),
          ),
        ],
      ),
    );
  }
}

class _InspectCard extends StatelessWidget {
  const _InspectCard({
    required this.inspection,
    required this.busy,
    required this.onImport,
    required this.onPickAnother,
  });

  final LegacyInspection inspection;
  final bool busy;
  final VoidCallback onImport;
  final VoidCallback onPickAnother;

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
          const Text(
            '准备导入',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '账号：${inspection.accountName}'
            '${inspection.exportedAt.isEmpty ? '' : ' · ${inspection.exportedAt}'}',
            style: const TextStyle(fontSize: 12, color: AppColors.muted),
          ),
          const SizedBox(height: 12),
          _CountRow(label: '记录', value: inspection.records),
          _CountRow(label: '资料', value: inspection.files),
          _CountRow(label: '资料原件', value: inspection.originals),
          _CountRow(label: '分类', value: inspection.categories),
          _CountRow(label: '模板', value: inspection.templates),
          if (inspection.warnings.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final warning in inspection.warnings)
              Text(
                '· $warning',
                style: const TextStyle(fontSize: 11, color: AppColors.amber),
              ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: busy ? null : onPickAnother,
                  child: const Text('换一个'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: busy ? null : onImport,
                  child: Text(busy ? '正在导入…' : '开始导入'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ReportCard extends StatelessWidget {
  const _ReportCard({
    required this.report,
    required this.busy,
    required this.onRetry,
  });

  final LegacyImportReport report;
  final bool busy;
  final VoidCallback onRetry;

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
          Row(
            children: [
              Icon(
                report.verified && report.failed == 0
                    ? Icons.check_circle
                    : Icons.warning_amber_rounded,
                color: report.verified && report.failed == 0
                    ? AppColors.accent
                    : AppColors.amber,
              ),
              const SizedBox(width: 8),
              Text(
                report.verified && report.failed == 0
                    ? '导入完成，校验通过'
                    : '导入完成，有需要检查的项目',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _CountRow(label: '新增记录', value: report.records),
          _CountRow(label: '新增资料', value: report.files),
          _CountRow(label: '新增模板', value: report.templates),
          _CountRow(label: '新增分类', value: report.categories),
          _CountRow(label: '跳过重复', value: report.skipped),
          _CountRow(label: '失败', value: report.failed),
          _CountRow(label: '清单记录', value: report.expectedRecords),
          _CountRow(label: '清单资料', value: report.expectedFiles),
          if (report.missingFiles.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              '缺少原件的资料：${report.missingFiles.take(4).join('、')}'
              '${report.missingFiles.length > 4 ? '…' : ''}',
              style: const TextStyle(fontSize: 11, color: AppColors.danger),
            ),
          ],
          if (report.issues.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final issue in report.issues)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  '· $issue',
                  style: const TextStyle(
                    fontSize: 11,
                    height: 1.45,
                    color: AppColors.danger,
                  ),
                ),
              ),
          ],
          if (report.backupPath != null) ...[
            const SizedBox(height: 10),
            Text(
              '导入前备份：${report.backupPath}',
              style: const TextStyle(fontSize: 10, color: AppColors.muted),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              if (report.failed > 0 || !report.verified) ...[
                Expanded(
                  child: OutlinedButton(
                    onPressed: busy ? null : onRetry,
                    child: Text(busy ? '正在重试…' : '重试导入'),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: FilledButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: const Text('完成'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CountRow extends StatelessWidget {
  const _CountRow({required this.label, required this.value});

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
