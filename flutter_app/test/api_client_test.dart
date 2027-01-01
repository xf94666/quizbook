import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:slipbook/data/api/api_client.dart';

void main() {
  test('服务器地址补协议、去掉末尾斜杠和 /api/v1', () {
    expect(
      ApiClient.normalizeServer('127.0.0.1:8730/'),
      'http://127.0.0.1:8730',
    );
    expect(
      ApiClient.normalizeServer('https://example.com/slipbook/api/v1'),
      'https://example.com/slipbook',
    );
  });

  test('登录沿用原有 /api/v1/auth/login 接口', () async {
    late http.Request captured;
    final client = MockClient((request) async {
      captured = request;
      return http.Response(
        jsonEncode({
          'ok': true,
          'token': 't1',
          'user': {'id': 'u1', 'name': 'alice'},
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient('http://127.0.0.1:8730', client: client);

    final result = await api.login('alice', 'pass1234');

    expect(captured.url.path, '/api/v1/auth/login');
    expect(captured.method, 'POST');
    expect(jsonDecode(captured.body)['name'], 'alice');
    expect(result.token, 't1');
    expect(result.user['id'], 'u1');
  });

  test('登录失败会抛出服务器错误文字', () async {
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({'ok': false, 'error': '账号或密码不对'}),
        401,
        headers: {'content-type': 'application/json; charset=utf-8'},
      ),
    );
    final api = ApiClient('http://127.0.0.1:8730', client: client);

    await expectLater(
      api.login('alice', 'bad'),
      throwsA(
        isA<ApiException>().having(
          (error) => error.message,
          'message',
          '账号或密码不对',
        ),
      ),
    );
  });

  test('同步检查沿用 /api/v1/sync/check 并带设备与哈希', () async {
    late http.Request captured;
    final client = MockClient((request) async {
      captured = request;
      return http.Response(
        jsonEncode({
          'ok': true,
          'status': 'synced',
          'seq': 3,
          'latest': {
            'deviceName': 'Windows 电脑',
            'at': '2026-12-25T10:00:00.000Z',
          },
          'devices': [],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient('http://127.0.0.1:8730', client: client);

    final result = await api.syncCheck(
      't1',
      deviceId: 'dev_1',
      deviceName: 'Windows 电脑',
      hash: 'abc',
      summary: {'records': 2, 'files': 1, 'categories': 3},
    );

    expect(captured.url.path, '/api/v1/sync/check');
    final body = jsonDecode(captured.body);
    expect(body['deviceId'], 'dev_1');
    expect(body['hash'], 'abc');
    expect(body['summary']['records'], 2);
    expect(result.status, 'synced');
    expect(result.seq, 3);
  });
}
