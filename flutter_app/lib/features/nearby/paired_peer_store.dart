import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

/// 一台已经配对过的设备。配对码只在第一次用，之后靠这把 secret 自动连。
class PairedPeer {
  const PairedPeer({
    required this.id,
    required this.name,
    required this.secret,
    required this.pairedAt,
  });

  final String id;
  final String name;
  final String secret;
  final DateTime pairedAt;

  PairedPeer copyWith({String? name}) => PairedPeer(
    id: id,
    name: name ?? this.name,
    secret: secret,
    pairedAt: pairedAt,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'secret': secret,
    'pairedAt': pairedAt.toIso8601String(),
  };

  static PairedPeer? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = '${raw['id'] ?? ''}';
    final secret = '${raw['secret'] ?? ''}';
    if (id.isEmpty || secret.isEmpty) return null;
    final name = '${raw['name'] ?? ''}';
    return PairedPeer(
      id: id,
      name: name.isEmpty ? '未命名设备' : name,
      secret: secret,
      pairedAt:
          DateTime.tryParse('${raw['pairedAt'] ?? ''}') ?? DateTime.now(),
    );
  }
}

/// 只用到 getString / setString 两件事，抽出来方便测试注入内存实现。
abstract class PairingStorage {
  String? read(String key);
  Future<void> write(String key, String value);
}

class _PrefsStorage implements PairingStorage {
  _PrefsStorage(this._prefs);

  final SharedPreferences _prefs;

  @override
  String? read(String key) => _prefs.getString(key);

  @override
  Future<void> write(String key, String value) =>
      _prefs.setString(key, value);
}

/// 已配对设备表 + 本机配对码。都落在 SharedPreferences，重开页面/重启应用不丢。
class PairedPeerStore {
  PairedPeerStore({PairingStorage? storage}) : _injected = storage;

  static const String peersKey = 'lan_paired_peers.v1';
  static const String codeKey = 'lan_pairing_code.v1';

  final PairingStorage? _injected;
  PairingStorage? _storage;
  final Map<String, PairedPeer> _peers = {};
  String _code = '';

  /// 配对码是设备级的：只在第一次生成，之后一直用同一个。
  String get pairingCode => _code;

  List<PairedPeer> get all {
    final list = _peers.values.toList()
      ..sort((a, b) => b.pairedAt.compareTo(a.pairedAt));
    return list;
  }

  PairedPeer? find(String id) => _peers[id];

  Future<void> ensureLoaded() async {
    if (_storage != null) return;
    final storage =
        _injected ?? _PrefsStorage(await SharedPreferences.getInstance());
    _storage = storage;
    _code = storage.read(codeKey) ?? '';
    if (_code.isEmpty) {
      _code = generateCode();
      await storage.write(codeKey, _code);
    }
    final raw = storage.read(peersKey);
    _peers.clear();
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            final peer = PairedPeer.fromJson(item);
            if (peer != null) _peers[peer.id] = peer;
          }
        }
      } catch (_) {}
    }
  }

  Future<void> save(PairedPeer peer) async {
    await ensureLoaded();
    _peers[peer.id] = peer;
    await _flush();
  }

  Future<void> remove(String id) async {
    await ensureLoaded();
    if (_peers.remove(id) == null) return;
    await _flush();
  }

  Future<void> _flush() async {
    final storage = _storage;
    if (storage == null) return;
    await storage.write(
      peersKey,
      jsonEncode(_peers.values.map((peer) => peer.toJson()).toList()),
    );
  }

  static String generateCode() =>
      (Random.secure().nextInt(900000) + 100000).toString();
}