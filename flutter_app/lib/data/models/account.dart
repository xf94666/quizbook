import '../api/api_client.dart';

class Account {
  const Account({
    required this.id,
    required this.name,
    required this.server,
    required this.token,
    required this.user,
  });

  final String id;
  final String name;
  final String server;
  final String token;
  final Map<String, dynamic> user;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'server': server,
    'token': token,
    'user': user,
  };

  factory Account.fromJson(Map<String, dynamic> json) => Account(
    id: '${json['id'] ?? ''}',
    name: '${json['name'] ?? ''}',
    server: '${json['server'] ?? ''}',
    token: '${json['token'] ?? ''}',
    user: json['user'] is Map
        ? Map<String, dynamic>.from(json['user'] as Map)
        : const {},
  );

  bool get isValid =>
      id.isNotEmpty && name.isNotEmpty && server.isNotEmpty && token.isNotEmpty;
}

class SyncState {
  const SyncState({
    this.status = 'idle',
    this.seq = 0,
    this.latest,
    this.devices = const [],
    this.error = '',
  });

  final String status;
  final int seq;
  final Map<String, dynamic>? latest;
  final List<Map<String, dynamic>> devices;
  final String error;

  SyncState copyWith({
    String? status,
    int? seq,
    Map<String, dynamic>? latest,
    List<Map<String, dynamic>>? devices,
    String? error,
  }) {
    return SyncState(
      status: status ?? this.status,
      seq: seq ?? this.seq,
      latest: latest ?? this.latest,
      devices: devices ?? this.devices,
      error: error ?? this.error,
    );
  }

  factory SyncState.fromSnapshot(SyncSnapshot snapshot) => SyncState(
    status: snapshot.status,
    seq: snapshot.seq,
    latest: snapshot.latest,
    devices: snapshot.devices,
    error: snapshot.error,
  );

  String get label => switch (status) {
    'synced' => '已同步',
    'ahead' => '本机较新',
    'behind' => '服务器较新',
    'diverged' => '两端不同',
    'empty' => '还没记录',
    'offline' => '连不上',
    'stale' => '指针已变',
    _ => '未检查',
  };
}
