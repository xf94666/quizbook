import 'dart:convert';
import 'dart:io';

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

  testWidgets('本地图片引用按 id 解析渲染，缺失时回退占位', (tester) async {
    late Directory temp;
    late File file;
    await tester.runAsync(() async {
      temp = await Directory.systemTemp.createTemp('shijian-image-');
      file = File('${temp.path}/a.png');
      await file.writeAsBytes(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
        ),
      );
    });
    addTearDown(() async {
      await tester.runAsync(() async {
        try {
          await temp.delete(recursive: true);
        } on FileSystemException {
          // Windows 上图片解码可能仍占用临时文件，测试结束后忽略清理失败。
        }
      });
    });
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MarkdownView(
              data: '![示例](shijian-file://file-1)',
              selectable: false,
              resolveLocalImage: (id) async => id == 'file-1' ? file : null,
            ),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 120));
      await tester.pump();
    });
    expect(find.byType(Image), findsOneWidget);
    expect(find.textContaining('图片：示例'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('本地图片缺失时回退占位', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MarkdownView(
            data: '![示例](shijian-file://file-1)',
            selectable: false,
            resolveLocalImage: (_) async => null,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('图片：示例'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('传入 onToggleTask 后任务勾选框可点并回调对应下标', (tester) async {
    final calls = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MarkdownView(
            data: '- [ ] 一\n- [x] 二\n- [ ] 三',
            selectable: false,
            onToggleTask: (index, checked) => calls.add('$index:$checked'),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(Checkbox), findsNWidgets(3));
    await tester.tap(find.byType(Checkbox).at(2));
    await tester.pump();
    expect(calls, ['2:true']);

    await tester.tap(find.byType(Checkbox).at(1));
    await tester.pump();
    expect(calls, ['2:true', '1:false']);
  });

  testWidgets('不传 onToggleTask 时保持只读静态图标', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MarkdownView(data: '- [ ] 待办', selectable: false),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(Checkbox), findsNothing);
    expect(find.byIcon(Icons.check_box_outline_blank), findsOneWidget);
  });
}
