import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// #13 外部选中文字导入的契约测试。
///
/// 这条链路横跨 AndroidManifest、MainActivity(Kotlin)、main.dart 三处，
/// 任何一处被改掉功能都会静默失效（单测跑不到原生代码），所以用源码契约兜住：
/// 只要入口、通道名、冷启动兜底还在，链路就成立。
void main() {
  test('AndroidManifest 声明了「选中文字后从其它应用送进来」的入口', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml');
    expect(manifest.existsSync(), isTrue, reason: '找不到 AndroidManifest.xml');

    final code = manifest.readAsStringSync();
    expect(
      code,
      contains('android.intent.action.PROCESS_TEXT'),
      reason: '没有 PROCESS_TEXT 入口，选中文字菜单里就不会出现SlipBook',
    );
    expect(
      code,
      contains('text/plain'),
      reason: '缺少 text/plain 的 mimeType，系统不会把纯文本送过来',
    );
  });

  test('MainActivity 把 PROCESS_TEXT 文本落盘并绑定 share 通道', () {
    final kt = File(
      'android/app/src/main/kotlin/com/slipbook/app/MainActivity.kt',
    );
    expect(kt.existsSync(), isTrue, reason: '找不到 MainActivity.kt');

    final code = kt.readAsStringSync();
    expect(code, contains('Intent.ACTION_PROCESS_TEXT'));
    expect(code, contains('Intent.EXTRA_PROCESS_TEXT'));
    expect(code, contains('slipbook/share'));
    expect(
      code,
      contains('consumePending'),
      reason: '冷启动时 Dart 还没接线，必须能主动取一次攒下的内容',
    );
  });

  test('Dart 侧注册了 share 通道并提示已存入待导入', () {
    final main = File('lib/main.dart');
    expect(main.existsSync(), isTrue);

    final code = main.readAsStringSync();
    expect(code, contains("'slipbook/share'"));
    expect(code, contains('consumePending'));
    expect(
      code,
      contains('已存入待导入'),
      reason: '收到内容后要给出可见反馈，否则用户不知道已经进来了',
    );
    expect(
      code,
      contains('rootScaffoldMessengerKey'),
      reason: '提示要在任意页面都能弹，必须挂在全局 key 上',
    );
  });
}