import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../state/inbox_controller.dart';
import 'paired_peer_store.dart';

class LanPeer {
  const LanPeer({
    required this.id,
    required this.name,
    required this.host,
    required this.port,
    required this.lastSeen,
  });

  final String id;
  final String name;
  final String host;
  final int port;
  final DateTime lastSeen;

  LanPeer copyWith({String? host, int? port, DateTime? lastSeen}) => LanPeer(
    id: id,
    name: name,
    host: host ?? this.host,
    port: port ?? this.port,
    lastSeen: lastSeen ?? this.lastSeen,
  );
}

class LanFileInfo {
  const LanFileInfo({
    required this.path,
    required this.name,
    required this.size,
  });

  final String path;
  final String name;
  final int size;
}

class LanConnectRequest {
  const LanConnectRequest({required this.name, required this.host});
  final String name;
  final String host;
}

class LanOffer {
  const LanOffer({
    required this.peerName,
    required this.files,
    required this.totalBytes,
  });

  final String peerName;
  final List<LanFileInfo> files;
  final int totalBytes;
}

/// 局域网文件投送：UDP 广播发现 + 本机 HTTP 接收。
///
/// 它不是数据库同步：连接、接收批次和文件都只是临时传输，文件先进入待导入缓存。
class LanController extends ChangeNotifier {
  LanController({
    required this.deviceId,
    required this.deviceName,
    required this.inbox,
    PairedPeerStore? store,
  }) : _store = store ?? PairedPeerStore();

  static const int discoveryPort = 45873;
  static const String appTag = 'slipbook-lan-v1';
  static const int maxBytes = 2 * 1024 * 1024 * 1024;

  final String deviceId;
  final String deviceName;
  final InboxController inbox;
  final PairedPeerStore _store;

  final Map<String, LanPeer> _peers = {};
  final Map<String, String> _acceptedTransfers = {};

  RawDatagramSocket? _discovery;
  HttpServer? _server;
  Timer? _announceTimer;
  Timer? _cleanTimer;
  bool _running = false;
  bool _starting = false;
  String? _error;
  String _status = '';
  String? _sessionToken;
  LanPeer? _connectedPeer;
  bool _connecting = false;
  bool _sending = false;
  double _progress = 0;
  int _receivedCount = 0;
  String? _localHost;

  Future<bool> Function(LanConnectRequest request)? confirmConnect;
  Future<bool> Function(LanOffer offer)? confirmOffer;

  /// 本机配对码：设备级持久，第一次生成后不再变。
  String get pairingCode => _store.pairingCode;

  /// 已配对设备（关掉页面再进来仍然在）。
  List<PairedPeer> get pairedPeers => _store.all;

  bool isPaired(String peerId) => _store.find(peerId) != null;

  List<LanPeer> get peers {
    final list = _peers.values.toList()
      ..sort((a, b) => b.lastSeen.compareTo(a.lastSeen));
    return list;
  }

  /// 本机在局域网里的地址，用来让对方「手动 IP」直接填。
  String? get localEndpoint {
    final host = _localHost;
    final servicePort = _server?.port;
    if (host == null || servicePort == null) return null;
    return '$host:$servicePort';
  }

  Future<String?> _detectHost() async {
    try {
      for (final interface in await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      )) {
        for (final address in interface.addresses) {
          if (address.isLoopback) continue;
          if (address.address.startsWith('169.254.')) continue;
          return address.address;
        }
      }
    } catch (_) {}
    return null;
  }

  bool get running => _running;
  bool get starting => _starting;
  bool get connecting => _connecting;
  bool get sending => _sending;
  double get progress => _progress;
  int get receivedCount => _receivedCount;
  String? get error => _error;
  String get status => _status;
  LanPeer? get connectedPeer => _connectedPeer;
  int? get port => _server?.port;

  Future<void> start() async {
    if (_running || _starting) return;
    _starting = true;
    _error = null;
    notifyListeners();
    try {
      await _store.ensureLoaded();
      _localHost = await _detectHost();
      _server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
      _server!.listen(_handleRequest);
      _discovery = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        discoveryPort,
        reuseAddress: true,
      );
      _discovery!.broadcastEnabled = true;
      _discovery!.listen(_handleDatagram);
      _running = true;
      _announceTimer = Timer.periodic(
        const Duration(seconds: 3),
        (_) => _announce(),
      );
      _cleanTimer = Timer.periodic(const Duration(seconds: 4), (_) {
        _removeStalePeers();
      });
      _announce();
      // 主动问一轮：Windows 的广播常常出不了它自己的网卡，但收到 query 后单播回复是通的。
      _query();
      _status = '正在发现附近设备…';
    } catch (error) {
      _error = '局域网服务启动失败：$error';
    } finally {
      _starting = false;
      notifyListeners();
    }
  }

  Future<void> stop() async {
    _announceTimer?.cancel();
    _cleanTimer?.cancel();
    _announceTimer = null;
    _cleanTimer = null;
    try {
      _discovery?.close();
    } catch (_) {}
    _discovery = null;
    try {
      await _server?.close(force: true);
    } catch (_) {}
    _server = null;
    _running = false;
    _sessionToken = null;
    _connectedPeer = null;
    _peers.clear();
    notifyListeners();
  }

  Future<void> rescan() async {
    _peers.clear();
    notifyListeners();
    _announce();
    _query();
  }

  Future<String?> connect(LanPeer peer, String code) async {
    final trimmed = code.trim();
    // 配对过一次的设备：先用存下来的密钥试，成功就不弹对方的确认框。
    final paired = _store.find(peer.id);
    if (paired != null) {
      final trusted = await _connectTrusted(peer, paired);
      if (trusted == null) return null;
      _status = '「${peer.name}」没有认出这台设备，重新配对一次';
    }
    if (trimmed.isEmpty) return '先输入对方设备上显示的配对码';
    _connecting = true;
    _error = null;
    _status = '等待「${peer.name}」确认…';
    notifyListeners();
    try {
      final data = await _postJson(peer, '/connect', {
        'fromId': deviceId,
        'fromName': deviceName,
        'fromPort': _server?.port ?? 0,
        'code': trimmed,
      }, timeout: const Duration(seconds: 75));
      final token = '${data['token'] ?? ''}';
      if (token.isEmpty) return '对方没有返回连接令牌';
      await _remember(peer, '${data['secret'] ?? ''}');
      _sessionToken = token;
      _connectedPeer = peer;
      _status = '已连接「${peer.name}」';
      return null;
    } catch (error) {
      _error = '连接失败：$error';
      return _error;
    } finally {
      _connecting = false;
      notifyListeners();
    }
  }

  /// 配对码配对成功：把对方给的 secret 存下来，下次直接连。
  Future<void> _remember(LanPeer peer, String secret) async {
    if (secret.isEmpty) return;
    await _store.save(
      PairedPeer(
        id: peer.id,
        name: peer.name,
        secret: secret,
        pairedAt: DateTime.now(),
      ),
    );
    notifyListeners();
  }

  Future<String?> _connectTrusted(LanPeer peer, PairedPeer paired) async {
    final nonce = _randomToken();
    try {
      final data = await _postJson(peer, '/connect', {
        'fromId': deviceId,
        'fromName': deviceName,
        'fromPort': _server?.port ?? 0,
        'nonce': nonce,
        'signature': _sign(paired.secret, deviceId, nonce),
      }, timeout: const Duration(seconds: 10));
      final token = '${data['token'] ?? ''}';
      if (token.isEmpty) return '对方没有返回连接令牌';
      _sessionToken = token;
      _connectedPeer = peer;
      _status = '已连接「${peer.name}」';
      notifyListeners();
      return null;
    } catch (error) {
      return '$error';
    }
  }

  /// 手动输入 IP:端口 直接找设备，广播全挂时的兜底。
  Future<String?> connectByAddress(String host, int port) async {
    final address = host.trim();
    if (address.isEmpty || port <= 0) return '请填写 IP 和端口';
    _connecting = true;
    _error = null;
    notifyListeners();
    try {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 5);
      try {
        final request = await client.getUrl(
          Uri.parse('http://$address:$port/info'),
        );
        final response = await request.close();
        final text = await utf8.decoder.bind(response).join();
        final decoded = jsonDecode(text);
        if (decoded is! Map) throw const FormatException('对方不是SlipBook');
        final id = '${decoded['id'] ?? ''}';
        if (id.isEmpty) throw const FormatException('对方不是SlipBook');
        final peer = LanPeer(
          id: id,
          name: '${decoded['name'] ?? '未命名设备'}',
          host: address,
          port: port,
          lastSeen: DateTime.now(),
        );
        _peers[id] = peer;
        _status = '找到「${peer.name}」';
        return null;
      } finally {
        client.close(force: true);
      }
    } catch (error) {
      _error = '找不到这台设备：$error';
      return _error;
    } finally {
      _connecting = false;
      notifyListeners();
    }
  }

  Future<void> forget(String peerId) async {
    await _store.remove(peerId);
    notifyListeners();
  }

  Future<String?> sendFiles(List<LanFileInfo> files) async {
    final peer = _connectedPeer;
    final token = _sessionToken;
    if (peer == null || token == null) return '先连接一台设备';
    if (files.isEmpty) return '没有选择文件';
    var total = 0;
    for (final file in files) {
      total += file.size;
    }
    _sending = true;
    _progress = 0;
    _error = null;
    _status = '等待「${peer.name}」接收…';
    notifyListeners();
    try {
      final offer = await _postJson(peer, '/offer', {
        'token': token,
        'files': [
          for (final file in files) {'name': file.name, 'size': file.size},
        ],
        'total': total,
      }, timeout: const Duration(seconds: 120));
      if (offer['accept'] != true) {
        _status = '对方拒绝了这次发送';
        return _status;
      }
      final transferId = '${offer['transferId'] ?? ''}';
      if (transferId.isEmpty) return '对方没有返回接收编号';
      var done = 0;
      for (final file in files) {
        await _upload(peer, token, transferId, file, (sent) {
          _progress = total == 0 ? 0 : (done + sent) / total;
          notifyListeners();
        });
        done += file.size;
      }
      _progress = 1;
      _status = '已发送 ${files.length} 个文件';
      return null;
    } catch (error) {
      _error = '发送失败：$error';
      return _error;
    } finally {
      _sending = false;
      notifyListeners();
    }
  }

  void disconnect() {
    _sessionToken = null;
    _connectedPeer = null;
    _status = '已断开';
    notifyListeners();
  }

  void clearStatus() {
    _status = '';
    _error = null;
    notifyListeners();
  }

  void _handleDatagram(RawSocketEvent event) {
    final socket = _discovery;
    if (socket == null || event != RawSocketEvent.read) return;
    final datagram = socket.receive();
    if (datagram == null) return;
    try {
      final text = utf8.decode(datagram.data, allowMalformed: true);
      final decoded = jsonDecode(text);
      if (decoded is! Map) return;
      if ('${decoded['app'] ?? ''}' != appTag) return;
      final id = '${decoded['id'] ?? ''}';
      if (id.isEmpty || id == deviceId) return;
      // 别人在扫：立刻单播回一条自己的信息。电脑的广播常常出不去，
      // 但「收到 query 后回给来源地址」这条单播路径是通的。
      if ('${decoded['type'] ?? ''}' == 'query') {
        _sendInfo(datagram.address);
        return;
      }
      final name = '${decoded['name'] ?? ''}';
      final port = (decoded['port'] as num?)?.toInt() ?? 0;
      if (port <= 0) return;
      _peers[id] = LanPeer(
        id: id,
        name: name.isEmpty ? '未命名设备' : name,
        host: datagram.address.address,
        port: port,
        lastSeen: DateTime.now(),
      );
      notifyListeners();
    } catch (_) {}
  }

  Map<String, Object?> get _payload => {
    'app': appTag,
    'id': deviceId,
    'name': deviceName,
    'port': _server?.port ?? 0,
  };

  Future<Set<InternetAddress>> _broadcastTargets() async {
    final out = <InternetAddress>{
      InternetAddress('255.255.255.255'),
      ...await _subnetBroadcasts(),
    };
    return out;
  }

  /// 主动查询：让每台在线设备单播回我一条。
  Future<void> _query() async {
    final socket = _discovery;
    if (socket == null) return;
    final payload = utf8.encode(
      jsonEncode({..._payload, 'type': 'query'}),
    );
    for (final target in await _broadcastTargets()) {
      try {
        socket.send(payload, target, discoveryPort);
      } catch (_) {}
    }
  }

  void _sendInfo(InternetAddress target) {
    final socket = _discovery;
    if (socket == null) return;
    try {
      socket.send(
        utf8.encode(jsonEncode(_payload)),
        target,
        discoveryPort,
      );
    } catch (_) {}
  }

  Future<void> _announce() async {
    final socket = _discovery;
    final server = _server;
    if (socket == null || server == null) return;
    final payload = utf8.encode(jsonEncode(_payload));
    for (final target in await _broadcastTargets()) {
      try {
        socket.send(payload, target, discoveryPort);
      } catch (_) {}
    }
  }

  Future<Set<InternetAddress>> _subnetBroadcasts() async {
    final out = <InternetAddress>{};
    try {
      for (final interface in await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      )) {
        for (final address in interface.addresses) {
          if (address.isLoopback) continue;
          final parts = address.address.split('.');
          if (parts.length != 4) continue;
          // 拿不到掩码，/24 和 /16 两种猜测都发一遍，覆盖 /22、/23 这类网段。
          out.add(InternetAddress('${parts[0]}.${parts[1]}.${parts[2]}.255'));
          out.add(InternetAddress('${parts[0]}.${parts[1]}.255.255'));
        }
      }
    } catch (_) {}
    return out;
  }

  void _removeStalePeers() {
    final cutoff = DateTime.now().subtract(const Duration(seconds: 12));
    final removed = _peers.values
        .where((peer) => peer.lastSeen.isBefore(cutoff))
        .map((peer) => peer.id)
        .toList();
    if (removed.isEmpty) return;
    for (final id in removed) {
      _peers.remove(id);
    }
    notifyListeners();
  }

  Future<void> _handleRequest(HttpRequest request) async {
    try {
      final path = request.uri.path;
      if (path == '/info' && request.method == 'GET') {
        await _json(request, {
          'ok': true,
          'id': deviceId,
          'name': deviceName,
          'port': _server?.port ?? 0,
        });
        return;
      }
      if (path == '/connect' && request.method == 'POST') {
        final body = await _jsonBody(request);
        final fromId = '${body['fromId'] ?? ''}';
        final name = '${body['fromName'] ?? '附近设备'}';
        final host = request.connectionInfo?.remoteAddress.address ?? '';
        final fromPort = (body['fromPort'] as num?)?.toInt() ?? 0;

        // 1) 已配对设备：签名对得上就直接建会话，不再弹「允许连接？」。
        final nonce = '${body['nonce'] ?? ''}';
        final signature = '${body['signature'] ?? ''}';
        if (fromId.isNotEmpty && nonce.isNotEmpty && signature.isNotEmpty) {
          final paired = _store.find(fromId);
          if (paired != null &&
              _sign(paired.secret, fromId, nonce) == signature) {
            final token = _randomToken();
            _sessionToken = token;
            _connectedPeer = LanPeer(
              id: fromId,
              name: name,
              host: host,
              port: fromPort,
              lastSeen: DateTime.now(),
            );
            _status = '已连接「$name」';
            notifyListeners();
            await _json(request, {
              'ok': true,
              'token': token,
              'name': deviceName,
            });
            return;
          }
        }

        // 2) 第一次配对：配对码 + 用户确认，成功后下发一把 secret 给双方记住。
        final code = '${body['code'] ?? ''}';
        if (code != pairingCode) {
          await _json(request, {'ok': false, 'error': '配对码不对'}, status: 403);
          return;
        }
        final accepted =
            await confirmConnect?.call(
              LanConnectRequest(name: name, host: host),
            ) ??
            false;
        if (!accepted) {
          await _json(request, {'ok': false, 'error': '对方拒绝连接'}, status: 403);
          return;
        }
        final secret = _randomToken();
        if (fromId.isNotEmpty) {
          await _store.save(
            PairedPeer(
              id: fromId,
              name: name,
              secret: secret,
              pairedAt: DateTime.now(),
            ),
          );
        }
        final token = _randomToken();
        _sessionToken = token;
        _connectedPeer = LanPeer(
          id: fromId,
          name: name,
          host: host,
          port: fromPort,
          lastSeen: DateTime.now(),
        );
        _status = '已连接「$name」';
        notifyListeners();
        await _json(request, {
          'ok': true,
          'token': token,
          'name': deviceName,
          'secret': secret,
        });
        return;
      }
      if (path == '/offer' && request.method == 'POST') {
        final body = await _jsonBody(request);
        if ('${body['token'] ?? ''}' != _sessionToken ||
            _sessionToken == null) {
          await _json(request, {'ok': false, 'error': '连接已失效'}, status: 403);
          return;
        }
        final rawFiles = body['files'];
        final files = <LanFileInfo>[];
        if (rawFiles is List) {
          for (final raw in rawFiles) {
            if (raw is! Map) continue;
            files.add(
              LanFileInfo(
                path: '',
                name: '${raw['name'] ?? 'file'}',
                size: (raw['size'] as num?)?.toInt() ?? 0,
              ),
            );
          }
        }
        if (files.isEmpty) {
          await _json(request, {'ok': false, 'error': '没有文件'}, status: 400);
          return;
        }
        final accepted =
            await confirmOffer?.call(
              LanOffer(
                peerName: _connectedPeer?.name ?? '附近设备',
                files: files,
                totalBytes: (body['total'] as num?)?.toInt() ?? 0,
              ),
            ) ??
            false;
        if (!accepted) {
          await _json(request, {'ok': true, 'accept': false});
          return;
        }
        final transferId = _randomToken();
        _acceptedTransfers[transferId] = _sessionToken!;
        _status = '正在接收 ${files.length} 个文件…';
        notifyListeners();
        await _json(request, {
          'ok': true,
          'accept': true,
          'transferId': transferId,
        });
        return;
      }
      if (path == '/upload' && request.method == 'POST') {
        final token = request.uri.queryParameters['token'] ?? '';
        final transferId = request.uri.queryParameters['transferId'] ?? '';
        final name = request.uri.queryParameters['name'] ?? 'file';
        if (token != _sessionToken ||
            _sessionToken == null ||
            _acceptedTransfers[transferId] != _sessionToken) {
          await _json(request, {'ok': false, 'error': '传输已失效'}, status: 403);
          return;
        }
        final dir = await inbox.directory();
        final safe = name.replaceAll(RegExp(r'[\\/:*?"<>|\r\n]'), '_');
        final target = File(
          p.join(dir.path, '${DateTime.now().millisecondsSinceEpoch}_$safe'),
        );
        IOSink? sink;
        try {
          sink = target.openWrite();
          var received = 0;
          await for (final chunk in request) {
            received += chunk.length;
            if (received > maxBytes) {
              throw StateError('文件太大');
            }
            sink.add(chunk);
          }
          await sink.close();
          sink = null;
          _receivedCount++;
          await inbox.load();
          _status = '已接收 $_receivedCount 个文件';
          notifyListeners();
          await _json(request, {'ok': true});
        } catch (error) {
          try {
            await sink?.close();
          } catch (_) {}
          try {
            if (await target.exists()) await target.delete();
          } catch (_) {}
          await _json(request, {'ok': false, 'error': '$error'}, status: 500);
        }
        return;
      }
      await _json(request, {'ok': false, 'error': 'not found'}, status: 404);
    } catch (error) {
      try {
        await _json(request, {'ok': false, 'error': '$error'}, status: 500);
      } catch (_) {}
    }
  }

  Future<Map<String, dynamic>> _jsonBody(HttpRequest request) async {
    final bytes = <int>[];
    await for (final chunk in request) {
      bytes.addAll(chunk);
      if (bytes.length > 64 * 1024) throw const FormatException('请求太大');
    }
    if (bytes.isEmpty) return const {};
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is! Map) throw const FormatException('请求格式不对');
    return Map<String, dynamic>.from(decoded);
  }

  Future<void> _json(
    HttpRequest request,
    Map<String, Object?> body, {
    int status = 200,
  }) async {
    final response = request.response;
    response.statusCode = status;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    await response.close();
  }

  Future<Map<String, dynamic>> _postJson(
    LanPeer peer,
    String path,
    Map<String, Object?> body, {
    required Duration timeout,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client
          .postUrl(Uri.parse('http://${peer.host}:${peer.port}$path'))
          .timeout(timeout);
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(body));
      final response = await request.close().timeout(timeout);
      final text = await utf8.decoder.bind(response).join();
      Map<String, dynamic> data = const {};
      if (text.isNotEmpty) {
        final decoded = jsonDecode(text);
        if (decoded is Map) data = Map<String, dynamic>.from(decoded);
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw StateError('${data['error'] ?? 'HTTP ${response.statusCode}'}');
      }
      return data;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _upload(
    LanPeer peer,
    String token,
    String transferId,
    LanFileInfo file,
    void Function(int sent) onProgress,
  ) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final uri = Uri(
        scheme: 'http',
        host: peer.host,
        port: peer.port,
        path: '/upload',
        queryParameters: {
          'token': token,
          'transferId': transferId,
          'name': file.name,
        },
      );
      final request = await client.postUrl(uri);
      final source = File(file.path);
      final length = await source.length();
      request.contentLength = length;
      var sent = 0;
      await for (final chunk in source.openRead()) {
        request.add(chunk);
        sent += chunk.length;
        onProgress(sent);
      }
      final response = await request.close();
      final text = await utf8.decoder.bind(response).join();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw StateError('HTTP ${response.statusCode} $text');
      }
    } finally {
      client.close(force: true);
    }
  }

  static String _randomToken() {
    final random = Random.secure();
    final bytes = List<int>.generate(24, (_) => random.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  /// HMAC-SHA256(secret, "$fromId:$nonce")，配对后的重连靠它证明身份。
  static String _sign(String secret, String fromId, String nonce) {
    final hmac = Hmac(sha256, utf8.encode(secret));
    return hmac.convert(utf8.encode('$fromId:$nonce')).toString();
  }
}
