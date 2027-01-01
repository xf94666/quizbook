import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:slipbook/main.dart' as app;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Windows 桌面版能启动并显示条目页', (tester) async {
    await app.main();
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));

    expect(find.text('条目'), findsWidgets);
    expect(find.text('日历'), findsWidgets);
    expect(find.text('我的'), findsWidgets);
  });
}
