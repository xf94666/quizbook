import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../app_scope.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/entry.dart';
import '../../data/share/entry_share.dart';
import 'lan_controller.dart';

class NearbyPage extends StatefulWidget {
  const NearbyPage({super.key, this.shareEntry, this.shareEntries});

  final Entry? shareEntry;

  /// 多选分享时传这一组；与 [shareEntry] 二选一，都不传就是纯「附近设备」页。
  final List<Entry>? shareEntries;

  @override
  State<NearbyPage> createState() => _NearbyPageState();
}

class _NearbyPageState extends State<NearbyPage> {
  LanController? _lan;
  bool _started = false;
  bool _sendingEntry = false;

  /// 需要发送的条目（0/1/N 条统一走这里）。
  List<Entry> get _entries {
    final list = widget.shareEntries;
    if (list != null) return list;
    final single = widget.shareEntry;
    return single == null ? const <Entry>[] : <Entry>[single];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final session = AppScope.of(context).session;
    final lan = LanController(
      deviceId: session.deviceId,
      deviceName: session.deviceName,
      inbox: session.inbox,
    );
    lan.confirmConnect = _confirmConnect;
    lan.confirmOffer = _confirmOffer;
    _lan = lan;
    lan.start();
  }

  @override
  void dispose() {
    _lan?.stop();
    _lan?.dispose();
    super.dispose();
  }

  Future<bool> _confirmConnect(LanConnectRequest request) async {
    if (!mounted) return false;
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('允许连接？'),
        content: Text(
          '「${request.name}」请求连接这台设备。\n\n'
          '只有同一 Wi-Fi 下、你认识的设备才接受。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('拒绝'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('允许'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  Future<bool> _confirmOffer(LanOffer offer) async {
    if (!mounted) return false;
    final names = offer.files.take(8).map((file) => file.name).join('\n');
    final more = offer.files.length > 8 ? '\n…等 ${offer.files.length} 个文件' : '';
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('接收这些文件？'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '来自「${offer.peerName}」',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '$names$more',
                style: TextStyle(
                  fontSize: 12,
                  height: 1.5,
                  color: AppColors.muted,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '共 ${_sizeLabel(offer.totalBytes)}，接收后先放进「待导入」。',
                style: TextStyle(fontSize: 11, color: AppColors.muted),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('拒绝'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('接收'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  Future<void> _connect(LanPeer peer) async {
    if (_lan == null) return;
    // 配对过的设备直接连，不再让输配对码、也不再让对方点确认。
    if (_lan!.isPaired(peer.id)) {
      final trusted = await _lan!.connect(peer, '');
      if (!mounted) return;
      if (trusted == null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('已连接「${peer.name}」')));
        return;
      }
    }
    final controller = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('连接「${peer.name}」'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          maxLength: 6,
          decoration: const InputDecoration(
            labelText: '对方屏幕上的配对码',
            counterText: '',
          ),
          onSubmitted: (value) => Navigator.of(context).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('连接'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (code == null || !mounted || _lan == null) return;
    final error = await _lan!.connect(peer, code);
    if (!mounted) return;
    if (error != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
    } else {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('已连接「${peer.name}」')));
    }
  }

  Future<void> _manualAddress() async {
    final controller = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('手动连接'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            labelText: '对方 IP:端口',
            hintText: '192.168.1.8:45874',
            helperText: '对方「附近设备」页上的本机地址',
          ),
          onSubmitted: (text) => Navigator.of(context).pop(text),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('查找'),
          ),
        ],
      ),
    );
    controller.dispose();
    final lan = _lan;
    if (value == null || !mounted || lan == null) return;
    final parts = value.trim().split(':');
    final host = parts.first.trim();
    final port = parts.length > 1
        ? int.tryParse(parts[1].trim()) ?? 0
        : LanController.discoveryPort;
    final error = await lan.connectByAddress(host, port);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(error ?? lan.status)),
    );
  }

  Future<void> _send() async {
    final lan = _lan;
    if (lan == null || lan.connectedPeer == null) return;
    final picked = await FilePicker.pickFiles();
    if (!mounted || picked.isEmpty) return;
    final files = <LanFileInfo>[];
    for (final item in picked) {
      final path = item.path;
      if (path == null) continue;
      files.add(
        LanFileInfo(
          path: path,
          name: item.name,
          size: await File(path).length(),
        ),
      );
    }
    if (files.isEmpty) return;
    final error = await lan.sendFiles(files);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(error ?? '已发送 ${files.length} 个文件')));
  }

  Future<void> _sendEntry() async {
    final lan = _lan;
    final entries = _entries;
    if (lan == null || entries.isEmpty || _sendingEntry) return;
    setState(() => _sendingEntry = true);
    final temporaries = <File>[];
    try {
      final files = <LanFileInfo>[];
      for (final entry in entries) {
        final temporary = await EntrySharePayload.writeTempFile(entry);
        temporaries.add(temporary);
        files.add(
          LanFileInfo(
            path: temporary.path,
            name: p.basename(temporary.path),
            size: await temporary.length(),
          ),
        );
      }
      final error = await lan.sendFiles(files);
      if (!mounted) return;
      final label = entries.length == 1
          ? '「${entries.first.displayTitle}」'
          : '${entries.length} 条条目';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error ?? '已发送$label')));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('分享失败：$error')));
      }
    } finally {
      for (final temporary in temporaries) {
        try {
          if (await temporary.exists()) await temporary.delete();
        } catch (_) {}
      }
      if (mounted) setState(() => _sendingEntry = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lan = _lan;
    return Scaffold(
      backgroundColor: AppColors.paper,
      appBar: AppBar(
        leading: IconButton(
          tooltip: '返回',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back),
        ),
        title: Text(_entries.isEmpty ? '附近设备' : '分享条目'),
        actions: [
          IconButton(
            tooltip: '重新发现',
            onPressed: lan?.rescan,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: lan == null
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: ListenableBuilder(
                  listenable: lan,
                  builder: (context, _) {
                    return ListView(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
                      children: [
                        if (_entries.length == 1) ...[
                          _ShareEntryCard(entry: _entries.first),
                          const SizedBox(height: 12),
                        ] else if (_entries.isNotEmpty) ...[
                          _Notice(
                            icon: Icons.layers_outlined,
                            color: AppColors.accent,
                            text: '本次一起发送 ${_entries.length} 条条目：'
                                '${_entries.take(3).map((e) => e.displayTitle).join('、')}'
                                '${_entries.length > 3 ? ' 等' : ''}',
                          ),
                          const SizedBox(height: 12),
                        ],
                        _LocalCard(
                          name: lan.deviceName,
                          code: lan.pairingCode,
                          endpoint: lan.localEndpoint,
                        ),
                        const SizedBox(height: 14),
                        if (lan.error != null)
                          _Notice(
                            icon: Icons.error_outline,
                            color: AppColors.danger,
                            text: lan.error!,
                          )
                        else
                          _Notice(
                            icon: Icons.wifi_tethering,
                            color: AppColors.accent,
                            text:
                                '两台设备连同一个 Wi-Fi，都打开这一页。'
                                '连接、接收文件都需要对方确认；保持此页打开才能接收。',
                          ),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            Text(
                              '发现到的设备',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: AppColors.ink,
                              ),
                            ),
                            const SizedBox(width: 7),
                            Text(
                              '${lan.peers.length}',
                              style: TextStyle(
                                fontSize: 11,
                                color: AppColors.muted,
                              ),
                            ),
                            const Spacer(),
                            if (lan.starting)
                              const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 1.5,
                                ),
                              ),
                            TextButton.icon(
                              onPressed: _manualAddress,
                              icon: const Icon(Icons.link, size: 15),
                              label: const Text(
                                '手动 IP',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 9),
                        if (lan.peers.isEmpty)
                          const _EmptyPeers()
                        else
                          for (final peer in lan.peers)
                            _PeerTile(
                              peer: peer,
                              paired: lan.isPaired(peer.id),
                              connected:
                                  lan.connectedPeer?.id == peer.id &&
                                  lan.connectedPeer != null,
                              busy: lan.connecting,
                              onConnect: () => _connect(peer),
                              onForget: lan.isPaired(peer.id)
                                  ? () => _lan?.forget(peer.id)
                                  : null,
                            ),
                        if (lan.connectedPeer != null) ...[
                          const SizedBox(height: 20),
                          _ConnectedCard(
                            peer: lan.connectedPeer!,
                            sending: lan.sending,
                            progress: lan.progress,
                            status: lan.status,
                            onSend: _send,
                            entryTitle: _entries.isEmpty
                                ? null
                                : (_entries.length == 1
                                      ? _entries.first.displayTitle
                                      : '${_entries.length} 条条目'),
                            onSendEntry: _sendEntry,
                            sendingEntry: _sendingEntry,
                            onDisconnect: lan.disconnect,
                          ),
                        ],
                        if (lan.connectedPeer == null &&
                            lan.status.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          Text(
                            lan.status,
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.muted,
                            ),
                          ),
                        ],
                        if (lan.receivedCount > 0) ...[
                          const SizedBox(height: 14),
                          Text(
                            '已接收 ${lan.receivedCount} 个文件，'
                            '可在「我的 → 待导入」处理。',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.accentDeep,
                            ),
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ),
            ),
    );
  }

  String _sizeLabel(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }
}

class _LocalCard extends StatelessWidget {
  const _LocalCard({
    required this.name,
    required this.code,
    this.endpoint,
  });

  final String name;
  final String code;
  final String? endpoint;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.blueBorder),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: AppColors.accentSoft,
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.devices_other, color: AppColors.accentDeep),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  endpoint == null
                      ? '这台设备可以被附近设备发现'
                      : '本机地址 $endpoint',
                  style: TextStyle(fontSize: 11, color: AppColors.muted),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '配对码',
                style: TextStyle(fontSize: 10, color: AppColors.muted),
              ),
              const SizedBox(height: 2),
              Text(
                code,
                style: TextStyle(
                  fontSize: 20,
                  letterSpacing: 2,
                  fontWeight: FontWeight.w700,
                  color: AppColors.accentDeep,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PeerTile extends StatelessWidget {
  const _PeerTile({
    required this.peer,
    required this.connected,
    required this.busy,
    required this.onConnect,
    this.paired = false,
    this.onForget,
  });

  final LanPeer peer;
  final bool connected;
  final bool busy;
  final bool paired;
  final VoidCallback? onForget;
  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: connected ? AppColors.blueBorder : AppColors.line,
        ),
      ),
      child: Row(
        children: [
          Icon(
            connected ? Icons.link : Icons.computer,
            size: 20,
            color: connected ? AppColors.accentDeep : AppColors.accent,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        peer.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                    if (paired) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.accentSoft,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          '已配对',
                          style: TextStyle(
                            fontSize: 9,
                            color: AppColors.accentDeep,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                Text(
                  peer.host,
                  style: TextStyle(fontSize: 10, color: AppColors.muted),
                ),
              ],
            ),
          ),
          if (onForget != null)
            IconButton(
              tooltip: '解除配对',
              visualDensity: VisualDensity.compact,
              onPressed: onForget,
              icon: Icon(
                Icons.link_off,
                size: 16,
                color: AppColors.muted,
              ),
            ),
          if (connected)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                '已连接',
                style: TextStyle(fontSize: 11, color: AppColors.accentDeep),
              ),
            )
          else
            TextButton(
              onPressed: busy ? null : onConnect,
              child: Text(paired ? '直接连接' : '连接'),
            ),
        ],
      ),
    );
  }
}

class _ConnectedCard extends StatelessWidget {
  const _ConnectedCard({
    required this.peer,
    required this.sending,
    required this.progress,
    required this.status,
    required this.onSend,
    this.entryTitle,
    this.onSendEntry,
    this.sendingEntry = false,
    required this.onDisconnect,
  });

  final LanPeer peer;
  final bool sending;
  final double progress;
  final String status;
  final VoidCallback onSend;
  final String? entryTitle;
  final VoidCallback? onSendEntry;
  final bool sendingEntry;
  final VoidCallback onDisconnect;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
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
              Icon(Icons.link, size: 18, color: AppColors.accentDeep),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  '已连接 ${peer.name}',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
              ),
              TextButton(onPressed: onDisconnect, child: const Text('断开')),
            ],
          ),
          if (sending) ...[
            const SizedBox(height: 10),
            LinearProgressIndicator(
              value: progress > 0 ? progress : null,
              minHeight: 6,
              borderRadius: BorderRadius.circular(999),
              backgroundColor: AppColors.accentSoft,
            ),
            const SizedBox(height: 6),
            Text(
              status,
              style: TextStyle(fontSize: 11, color: AppColors.muted),
            ),
          ] else ...[
            const SizedBox(height: 8),
            if (entryTitle != null) ...[
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.blueFill,
                    foregroundColor: AppColors.accentDeep,
                    elevation: 0,
                    minimumSize: const Size.fromHeight(44),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(color: AppColors.blueBorder),
                    ),
                  ),
                  onPressed: sendingEntry ? null : onSendEntry,
                  icon: const Icon(Icons.ios_share_outlined, size: 18),
                  label: Text(sendingEntry ? '正在发送条目…' : '发送「$entryTitle」'),
                ),
              ),
              const SizedBox(height: 8),
            ],
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: sendingEntry ? null : onSend,
                icon: const Icon(Icons.attach_file, size: 18),
                label: const Text('选择文件发送'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _EmptyPeers extends StatelessWidget {
  const _EmptyPeers();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 28),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        children: [
          Icon(Icons.wifi_find, size: 30, color: AppColors.muted),
          SizedBox(height: 8),
          Text(
            '还没有发现设备',
            style: TextStyle(fontSize: 13, color: AppColors.ink2),
          ),
          SizedBox(height: 4),
          Text(
            '确认两台设备在同一 Wi-Fi，并都停在这一页。',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: AppColors.muted),
          ),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.color, required this.text});

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 11, height: 1.55, color: color),
            ),
          ),
        ],
      ),
    );
  }
}

class _ShareEntryCard extends StatelessWidget {
  const _ShareEntryCard({required this.entry});

  final Entry entry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.accentSoft,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.blueBorder),
      ),
      child: Row(
        children: [
          Icon(Icons.ios_share_outlined, color: AppColors.accentDeep),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '准备分享条目',
                  style: TextStyle(fontSize: 11, color: AppColors.accentDeep),
                ),
                const SizedBox(height: 2),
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
                const SizedBox(height: 3),
                Text(
                  '连接对方后，点下方“发送条目”；接收方在「待导入」里导入。',
                  style: TextStyle(fontSize: 11, color: AppColors.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
