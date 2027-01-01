import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:slipbook/features/editor/markdown_blocks.dart';
import 'package:slipbook/widgets/markdown_view.dart';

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
      temp = await Directory.systemTemp.createTemp('slipbook-image-');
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
              data: '![示例](slipbook-file://file-1)',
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
            data: '![示例](slipbook-file://file-1)',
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

  testWidgets('相邻两行图片各自成块，不会互相挤掉', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MarkdownView(
            data: '![图片 1](slipbook-file://file-1)\n'
                '![图片 2](slipbook-file://file-2)',
            selectable: false,
            resolveLocalImage: (_) async => null,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    // 两张图都进入渲染（这里文件缺失，两张都回退成占位），而不是只有第一张。
    expect(find.textContaining('图片：图片 1'), findsOneWidget);
    expect(find.textContaining('图片：图片 2'), findsOneWidget);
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

  testWidgets('渲染样式里的块间距等于对外暴露的 blockSpacing（详情页与编辑页共用）', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MarkdownView(data: '第一段\n\n第二段', selectable: false),
        ),
      ),
    );
    await tester.pump();
    final bodies = tester.widgetList<MarkdownBody>(find.byType(MarkdownBody));
    expect(bodies, isNotEmpty);
    expect(MarkdownView.blockSpacing, 12);
    for (final body in bodies) {
      expect(body.styleSheet?.blockSpacing, MarkdownView.blockSpacing);
    }
  });

  testWidgets('连续空行与空格行在详情渲染中逐个保留一行高度，不折叠（B11）', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MarkdownView(data: '第一段\n\n\n   \n第二段', selectable: false),
        ),
      ),
    );
    await tester.pump();
    for (final index in [1, 2, 3]) {
      final blank = find.byKey(ValueKey('markdown-blank:$index'));
      expect(blank, findsOneWidget);
      expect(tester.getSize(blank).height, markdownBlankLineHeight);
    }
  });

  testWidgets('只有标记没有正文的块不显示残留字符，按样式留出高度（B11）', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MarkdownView(data: '# \n\n> \n\n- ', selectable: false),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('#'), findsNothing);
    expect(find.text('>'), findsNothing);
    expect(find.text('-'), findsNothing);
    expect(find.byKey(const ValueKey('markdown-marker:0')), findsOneWidget);
    expect(find.byKey(const ValueKey('markdown-marker:2')), findsOneWidget);
    expect(find.byKey(const ValueKey('markdown-marker:4')), findsOneWidget);
  });

  group('separateImageLines 让相邻图片各自成段', () {
    test('两张相邻图片之间补空行', () {
      const source = '开头\n![图片 1](slipbook-file://a.png)\n'
          '![图片 2](slipbook-file://b.png)\n结尾';
      expect(
        separateImageLines(source),
        '开头\n![图片 1](slipbook-file://a.png)\n\n'
        '![图片 2](slipbook-file://b.png)\n结尾',
      );
    });

    test('已有空行的图片不再重复插入', () {
      const source = '![图片](a.png)\n\n![图片](b.png)';
      expect(separateImageLines(source), source);
    });

    test('围栏代码块里的图片语法保持原样', () {
      const source = '```\n![图片 1](a.png)\n![图片 2](b.png)\n```';
      expect(separateImageLines(source), source);
    });

    test('没有图片时原样返回', () {
      expect(separateImageLines('纯文本\n第二行'), '纯文本\n第二行');
    });
  });
}
