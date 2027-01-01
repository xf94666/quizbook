import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:slipbook/features/nearby/lan_controller.dart';
import 'package:slipbook/features/nearby/paired_peer_store.dart';
import 'package:slipbook/state/inbox_controller.dart';

class _MemoryStorage implements PairingStorage {
  final Map<String, String> data = {};

  @override
  String? read(String key) => data[key];

  @override
  Future<void> write(String key, String value) async {
    data[key] = value;
  }
}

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
    final temp = await Directory.systemTemp.createTemp('slipbook-lan-');
    final inbox = InboxController(root: temp);
    final lan = LanController(
      deviceId: 'device-b',
      deviceName: '测试设备',
      inbox: inbox,
      store: PairedPeerStore(storage: _MemoryStorage()),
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

  test('配对过一次后重连不再弹确认框', () async {
    final tempA = await Directory.systemTemp.createTemp('slipbook-lan-a-');
    final tempB = await Directory.systemTemp.createTemp('slipbook-lan-b-');
    addTearDown(() => tempA.delete(recursive: true));
    addTearDown(() => tempB.delete(recursive: true));

    var confirmCount = 0;
    final storageB = _MemoryStorage();
    final b = LanController(
      deviceId: 'device-b',
      deviceName: '电脑',
      inbox: InboxController(root: tempB),
      store: PairedPeerStore(storage: storageB),
    );
    b.confirmConnect = (_) async {
      confirmCount += 1;
      return true;
    };
    await b.start();
    final portB = b.port!;
    addTearDown(() async {
      await b.stop();
      b.dispose();
    });

    LanPeer peerB() => LanPeer(
      id: 'device-b',
      name: '电脑',
      host: '127.0.0.1',
      port: portB,
      lastSeen: DateTime.now(),
    );

    // 第一次：配对码 + 对方确认
    final storageA = _MemoryStorage();
    final a1 = LanController(
      deviceId: 'device-a',
      deviceName: '平板',
      inbox: InboxController(root: tempA),
      store: PairedPeerStore(storage: storageA),
    );
    await a1.start();
    expect(await a1.connect(peerB(), b.pairingCode), isNull);
    expect(confirmCount, 1);
    expect(a1.isPaired('device-b'), isTrue);
    await a1.stop();
    a1.dispose();

    // 第二次：同一台设备重开页面，只凭存下来的密钥直连
    final a2 = LanController(
      deviceId: 'device-a',
      deviceName: '平板',
      inbox: InboxController(root: tempA),
      store: PairedPeerStore(storage: storageA),
    );
    await a2.start();
    expect(a2.isPaired('device-b'), isTrue);
    expect(await a2.connect(peerB(), ''), isNull);
    expect(confirmCount, 1, reason: '已配对设备不应该再弹「允许连接？」');
    await a2.stop();
    a2.dispose();
  });

  test('配对码是设备级持久，不随页面重建而变', () async {
    final temp = await Directory.systemTemp.createTemp('slipbook-lan-code-');
    addTearDown(() => temp.delete(recursive: true));

    final storage = _MemoryStorage();
    final first = LanController(
      deviceId: 'device-x',
      deviceName: '设备',
      inbox: InboxController(root: temp),
      store: PairedPeerStore(storage: storage),
    );
    await first.start();
    final code = first.pairingCode;
    await first.stop();
    first.dispose();

    final second = LanController(
      deviceId: 'device-x',
      deviceName: '设备',
      inbox: InboxController(root: temp),
      store: PairedPeerStore(storage: storage),
    );
    await second.start();
    expect(second.pairingCode, code);
    await second.stop();
    second.dispose();
  });
}
