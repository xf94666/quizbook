import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shijian/features/nearby/lan_controller.dart';
import 'package:shijian/state/inbox_controller.dart';

Future<Map<String, dynamic>> postJson(
  Uri uri,
  Map<String, Object?> body,
) async {
  final client = HttpClient();
  try {
    final request = await client.postUrl(uri);
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(body));
    final response = await request.close();
    final text = await utf8.decoder.bind(response).join();
    return jsonDecode(text) as Map<String, dynamic>;
  } finally {
    client.close(force: true);
  }
}

void main() {
  test('局域网接收连接、报价校验和文件落盘', () async {
    final temp = await Directory.systemTemp.createTemp('shijian-lan-');
    final inbox = InboxController(root: temp);
    final lan = LanController(
      deviceId: 'device-b',
      deviceName: '测试设备',
      inbox: inbox,
    );
    lan.confirmConnect = (_) async => true;
    lan.confirmOffer = (_) async => true;
    await lan.start();
    expect(lan.port, isNotNull);

    final base = Uri.parse('http://127.0.0.1:${lan.port}');
    final info = await postJson(base.resolve('/connect'), {
      'fromId': 'device-a',
      'fromName': '发送端',
      'fromPort': 1,
      'code': lan.pairingCode,
    });
    final token = info['token'] as String;
    expect(token, isNotEmpty);

    final offer = await postJson(base.resolve('/offer'), {
      'token': token,
      'files': [
        {'name': '测试.txt', 'size': 3},
      ],
      'total': 3,
    });
    expect(offer['accept'], isTrue);
    final transferId = offer['transferId'] as String;

    final upload = await HttpClient().postUrl(
      base.resolve('/upload?token=$token&transferId=$transferId&name=test.txt'),
    );
    upload.add([1, 2, 3]);
    final uploadResponse = await upload.close();
    expect(uploadResponse.statusCode, 200);
    await uploadResponse.drain<void>();

    await inbox.load();
    expect(inbox.count, 1);
    expect(await File(inbox.items.single.path).readAsBytes(), [1, 2, 3]);

    await lan.stop();
    lan.dispose();
    await temp.delete(recursive: true);
  });
}
