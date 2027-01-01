import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:slipbook/state/inbox_controller.dart';

void main() {
  test('分享缓存可以加入待导入并删除', () async {
    final temp = await Directory.systemTemp.createTemp('slipbook-inbox-');
    final inbox = InboxController(root: temp);

    final item = await inbox.addBytes('测试资料.txt', [1, 2, 3]);
    expect(item, isNotNull);
    await inbox.load();
    expect(inbox.count, 1);
    expect(inbox.items.single.name, '测试资料.txt');
    expect(await File(inbox.items.single.path).readAsBytes(), [1, 2, 3]);

    await inbox.remove(inbox.items.single);
    expect(inbox.count, 0);
    inbox.dispose();
    await temp.delete(recursive: true);
  });
}
