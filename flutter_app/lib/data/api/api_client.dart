import 'dart:convert';

import 'package:http/http.dart' as http;

class ApiException implements Exception {
  ApiException(this.message, {this.status = 0});

  final String message;
  final int status;

  @override
  String toString() => message;
}

class AuthResult {
  const AuthResult({required this.token, required this.user});

  final String token;
  final Map<String, dynamic> user;
}

class SyncSnapshot {
  const SyncSnapshot({
    required this.status,
    required this.seq,
    this.latest,
    this.devices = const [],
    this.error = '',
  });

  final String status;
  final int seq;
  final Map<String, dynamic>? latest;
  final List<Map<String, dynamic>> devices;
  final String error;

  factory SyncSnapshot.fromJson(Map<String, dynamic> json) {
    final latest = json['latest'];
    final devices = json['devices'];
    return SyncSnapshot(
      status: '${json['status'] ?? 'idle'}',
      seq: (json['seq'] as num?)?.toInt() ?? 0,
      latest: latest is Map ? Map<String, dynamic>.from(latest) : null,
      devices: devices is List
          ? devices
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
          : const [],
      error: '${json['error'] ?? ''}',
    );
  }
}

class ApiClient {
  ApiClient(String server, {http.Client? client})
    : baseUrl = normalizeServer(server),
      _client = client ?? http.Client();

  final String baseUrl;
  final http.Client _client;

  static String normalizeServer(String input) {
    var value = input.trim();
    if (value.isEmpty) {
      throw ApiException('先填服务器地址');
    }
    if (!value.startsWith('http://') && !value.startsWith('https://')) {
      value = 'http://$value';
    }
    value = value.replaceAll(RegExp(r'/+$'), '');
    if (value.endsWith('/api/v1')) {
      value = value.substring(0, value.length - '/api/v1'.length);
    }
    return value;
  }

  Uri _uri(String path, [Map<String, String>? query]) {
    final uri = Uri.parse('$baseUrl/api/v1$path');
    return query == null ? uri : uri.replace(queryParameters: query);
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    String? token,
    Map<String, String>? query,
  }) async {
    final headers = <String, String>{'Accept': 'application/json'};
    if (body != null) headers['Content-Type'] = 'application/json';
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    late http.Response response;
    try {
      final uri = _uri(path, query);
      response = switch (method) {
        'GET' =>
          await _client
              .get(uri, headers: headers)
              .timeout(const Duration(seconds: 15)),
        'POST' =>
          await _client
              .post(uri, headers: headers, body: jsonEncode(body ?? {}))
              .timeout(const Duration(seconds: 15)),
        _ => throw ApiException('不支持的请求方法 $method'),
      };
    } catch (error) {
      if (error is ApiException) rethrow;
      throw ApiException('连不上服务器：$error');
    }

    Map<String, dynamic> data = const {};
    final text = response.body;
    if (text.isNotEmpty) {
      try {
        final decoded = jsonDecode(text);
        if (decoded is Map) data = Map<String, dynamic>.from(decoded);
      } catch (_) {
        throw ApiException('服务器返回格式不对', status: response.statusCode);
      }
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(
        '${data['error'] ?? 'HTTP ${response.statusCode}'}',
        status: response.statusCode,
      );
    }
    if (data['ok'] == false) {
      throw ApiException(
        '${data['error'] ?? '操作失败'}',
        status: response.statusCode,
      );
    }
    return data;
  }

  Future<AuthResult> login(String name, String password) async {
    final data = await _request(
      'POST',
      '/auth/login',
      body: {'name': name, 'password': password},
    );
    return _authFrom(data);
  }

  Future<AuthResult> register(
    String name,
    String password, {
    String invite = '',
  }) async {
    final data = await _request(
      'POST',
      '/auth/register',
      body: {
        'name': name,
        'password': password,
        if (invite.trim().isNotEmpty) 'invite': invite.trim(),
      },
    );
    return _authFrom(data);
  }

  AuthResult _authFrom(Map<String, dynamic> data) {
    final token = '${data['token'] ?? ''}';
    final user = data['user'];
    if (token.isEmpty || user is! Map) {
      throw ApiException('登录返回缺少 token 或用户信息');
    }
    return AuthResult(token: token, user: Map<String, dynamic>.from(user));
  }

  Future<Map<String, dynamic>> me(String token) =>
      _request('GET', '/auth/me', token: token);

  Future<void> logout(String token) async {
    try {
      await _request('POST', '/auth/logout', token: token, body: const {});
    } catch (_) {
      // 本地退出不能被远端失败卡住。
    }
  }

  Future<SyncSnapshot> syncState(String token) async {
    final data = await _request('GET', '/sync/state', token: token);
    return SyncSnapshot.fromJson(data);
  }

  Future<SyncSnapshot> syncCheck(
    String token, {
    required String deviceId,
    required String deviceName,
    required String hash,
    required Map<String, int> summary,
  }) async {
    final data = await _request(
      'POST',
      '/sync/check',
      token: token,
      body: {
        'deviceId': deviceId,
        'deviceName': deviceName,
        'hash': hash,
        'summary': summary,
      },
    );
    return SyncSnapshot.fromJson(data);
  }

  Future<SyncSnapshot> syncCommit(
    String token, {
    required String deviceId,
    required String deviceName,
    required String hash,
    required int baseSeq,
    required Map<String, int> summary,
    bool force = false,
  }) async {
    final data = await _request(
      'POST',
      '/sync/commit',
      token: token,
      body: {
        'deviceId': deviceId,
        'deviceName': deviceName,
        'hash': hash,
        'baseSeq': baseSeq,
        'summary': summary,
        'force': force,
      },
    );
    return SyncSnapshot.fromJson(data);
  }

  void close() => _client.close();
}
