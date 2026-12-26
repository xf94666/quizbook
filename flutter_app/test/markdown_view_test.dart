import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shijian/widgets/markdown_view.dart';

void main() {
  testWidgets('Markdown 渲染保留单个换行', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: MarkdownView(data: '第一行\n第二行', selectable: false)),
      ),
    );
    await tester.pump();
    final text = tester.widget<Text>(
      find
          .descendant(
            of: find.byType(MarkdownView),
            matching: find.byType(Text),
          )
          .first,
    );
    final value = text.textSpan?.toPlainText() ?? text.data ?? '';
    expect(value, contains('\n'));
  });
}
