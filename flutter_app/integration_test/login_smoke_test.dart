import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:slipbook/main.dart' as app;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const testUser = String.fromEnvironment('QB_TEST_USER');
  const testPass = String.fromEnvironment('QB_TEST_PASS');
  const testServer = String.fromEnvironment(
    'QB_TEST_SERVER',
    defaultValue: 'http://127.0.0.1:8740',
  );

  testWidgets('登录本机服务器并显示账号', (tester) async {
    if (testUser.isEmpty || testPass.isEmpty) {
      fail('缺少 QB_TEST_USER / QB_TEST_PASS，无法执行登录联调');
    }
    SharedPreferences.setMockInitialValues({});
    await app.main();
    await tester.pumpAndSettle();

    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('登录账号'));
    await tester.pumpAndSettle();

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), testServer);
    await tester.enterText(fields.at(1), testUser);
    await tester.enterText(fields.at(2), testPass);
    await tester.tap(find.text('登录'));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 4));

    expect(find.text(testUser), findsWidgets);
    expect(find.textContaining('同步'), findsWidgets);
  });
}
