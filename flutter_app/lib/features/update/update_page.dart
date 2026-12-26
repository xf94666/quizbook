import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app_scope.dart';
import '../../core/theme/app_theme.dart';
import '../../state/update_controller.dart';

class UpdatePage extends StatefulWidget {
  const UpdatePage({super.key});

  @override
  State<UpdatePage> createState() => _UpdatePageState();
}

class _UpdatePageState extends State<UpdatePage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final update = AppScope.of(context).updates;
      if (update.allowNetwork && update.latest == null) {
        update.check();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final update = AppScope.of(context).updates;
    return Scaffold(
      backgroundColor: AppColors.paper,
      appBar: AppBar(
        leading: IconButton(
          tooltip: '返回',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back),
        ),
        title: const Text('检查更新'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListenableBuilder(
            listenable: update,
            builder: (context, _) {
              return ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
                children: [
                  _VersionCard(update: update),
                  const SizedBox(height: 16),
                  if (update.checking)
                    const _StatusCard(
                      icon: Icons.sync,
                      title: '正在检查…',
                      text: '从 GitHub Release 读取最新版本。',
                    )
                  else if (update.error != null)
                    _StatusCard(
                      icon: Icons.cloud_off_outlined,
                      title: '暂时没能检查',
                      text: update.error!,
                      tone: AppColors.danger,
                    )
                  else if (update.hasUpdate)
                    _UpdateCard(update: update)
                  else if (update.latest != null)
                    _StatusCard(
                      icon: Icons.check_circle_outline,
                      title: '已是最新版本',
                      text:
                          '当前 ${update.currentVersion}，远端 ${update.latest!.version}。',
                    )
                  else
                    const _StatusCard(
                      icon: Icons.system_update_alt,
                      title: '检查新版本',
                      text: '会读取 GitHub 上最新正式版本，并显示更新说明。',
                    ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: update.checking
                            ? null
                            : () => update.check(),
                        icon: const Icon(Icons.refresh, size: 18),
                        label: const Text('重新检查'),
                      ),
                      const SizedBox(width: 10),
                      if (update.latest?.pageUrl.isNotEmpty == true)
                        TextButton(
                          onPressed: () => launchUrl(
                            Uri.parse(update.latest!.pageUrl),
                            mode: LaunchMode.externalApplication,
                          ),
                          child: const Text('在浏览器查看'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  _Note(
                    icon: Platform.isAndroid
                        ? Icons.android
                        : Icons.desktop_windows_outlined,
                    text: Platform.isAndroid
                        ? 'Android 会下载 APK，并交给系统安装器。首次安装需要在系统设置里允许“安装未知应用”。'
                        : 'Windows 会下载 x64 压缩包并打开所在文件夹；退出拾笺后解压覆盖原目录即可。',
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _VersionCard extends StatelessWidget {
  const _VersionCard({required this.update});

  final UpdateController update;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.line),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: const BoxDecoration(
              color: AppColors.accentSoft,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.auto_stories_outlined,
              color: AppColors.accentDeep,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '拾笺',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '当前 ${update.currentVersion}'
                  '${update.currentBuild.isEmpty ? '' : ' · ${update.currentBuild}'}',
                  style: const TextStyle(fontSize: 12, color: AppColors.muted),
                ),
              ],
            ),
          ),
          if (update.hasUpdate)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.amberSoft,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '有新版本',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppColors.amber,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _UpdateCard extends StatelessWidget {
  const _UpdateCard({required this.update});

  final UpdateController update;

  @override
  Widget build(BuildContext context) {
    final release = update.latest!;
    final asset = update.pendingAsset;
    final downloaded = update.downloadedPath != null;
    final downloadedInstaller =
        Platform.isWindows &&
        (update.downloadedPath?.toLowerCase().endsWith('.exe') ?? false);
    final installerAsset =
        Platform.isWindows &&
        (asset?.name.toLowerCase().endsWith('.exe') ?? false);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.blueBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.system_update_alt,
                size: 19,
                color: AppColors.accentDeep,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  '发现 ${release.version}',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
              ),
              Text(
                release.tag,
                style: const TextStyle(fontSize: 11, color: AppColors.muted),
              ),
            ],
          ),
          if (release.notes.isNotEmpty) ...[
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 210),
              child: SingleChildScrollView(
                child: Text(
                  release.notes,
                  style: const TextStyle(
                    fontSize: 12,
                    height: 1.6,
                    color: AppColors.ink2,
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          if (update.downloading) ...[
            LinearProgressIndicator(
              value: update.progress > 0 ? update.progress : null,
              minHeight: 6,
              borderRadius: BorderRadius.circular(999),
              backgroundColor: AppColors.accentSoft,
            ),
            const SizedBox(height: 7),
            Text(
              update.progress > 0
                  ? '正在下载 ${(update.progress * 100).toStringAsFixed(0)}%'
                  : '正在连接…',
              style: const TextStyle(fontSize: 11, color: AppColors.muted),
            ),
          ] else if (downloaded)
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.blueFill,
                  foregroundColor: AppColors.accentDeep,
                  elevation: 0,
                  minimumSize: const Size.fromHeight(46),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: const BorderSide(color: AppColors.blueBorder),
                  ),
                ),
                onPressed: update.openDownloaded,
                icon: Icon(
                  downloadedInstaller
                      ? Icons.system_update_alt
                      : Icons.install_mobile,
                  size: 19,
                ),
                label: Text(
                  Platform.isAndroid
                      ? '打开安装包'
                      : downloadedInstaller
                      ? '安装更新'
                      : '打开所在文件夹',
                ),
              ),
            )
          else
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.blueFill,
                  foregroundColor: AppColors.accentDeep,
                  elevation: 0,
                  minimumSize: const Size.fromHeight(46),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: const BorderSide(color: AppColors.blueBorder),
                  ),
                ),
                onPressed: asset == null ? null : update.download,
                icon: Icon(
                  Platform.isAndroid
                      ? Icons.download
                      : installerAsset
                      ? Icons.system_update_alt
                      : Icons.folder_zip_outlined,
                  size: 19,
                ),
                label: Text(
                  asset == null
                      ? '这个版本没有可用安装包'
                      : Platform.isAndroid
                      ? '下载并安装'
                      : installerAsset
                      ? '下载并安装更新'
                      : '下载更新包',
                ),
              ),
            ),
          if (update.error != null) ...[
            const SizedBox(height: 9),
            Text(
              update.error!,
              style: const TextStyle(fontSize: 11, color: AppColors.danger),
            ),
          ],
        ],
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.icon,
    required this.title,
    required this.text,
    this.tone,
  });

  final IconData icon;
  final String title;
  final String text;
  final Color? tone;

  @override
  Widget build(BuildContext context) {
    final color = tone ?? AppColors.accentDeep;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.line),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  text,
                  style: const TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: AppColors.muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: AppColors.accentSoft,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: AppColors.accent),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 11,
                height: 1.55,
                color: AppColors.accentDeep,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
