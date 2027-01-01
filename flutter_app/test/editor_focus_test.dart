import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:slipbook/features/editor/live_markdown_editor.dart';
import 'package:slipbook/widgets/markdown_view.dart';

List<EditableText> _focusedEditables(WidgetTester tester) {
  return find
      .byType(EditableText)
      .evaluate()
      .map((element) => element.widget as EditableText)
      .where((editable) => editable.focusNode.hasFocus)
      .toList();
}

void _expectSingleFocusWithKeyboard(
  WidgetTester tester, {
  bool keyboard = true,
  String? reason,
}) {
  expect(
    _focusedEditables(tester).length,
    1,
    reason: reason ?? '应恰好有一个输入框保持焦点',
  );
  expect(
    tester.testTextInput.isVisible,
    keyboard,
    reason: reason ?? '输入连接不应被断开',
  );
}

void _expectInputConnectionNotClosed(WidgetTester tester, int logStart) {
  final methods = tester.testTextInput.log
      .skip(logStart)
      .map((call) => call.method)
      .toList();
  expect(methods, isNot(contains('TextInput.clearClient')));
  expect(methods, isNot(contains('TextInput.hide')));
}

Future<void> _pumpEditor(
  WidgetTester tester,
  TextEditingController controller,
) async {
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: LiveMarkdownEditor(controller: controller)),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _activateFirstBlock(WidgetTester tester) async {
  await tester.tap(find.byType(MarkdownView).first, warnIfMissed: false);
  await tester.pump();
}

void main() {
  testWidgets('即时编辑器回车换行后保持焦点和键盘输入连接', (tester) async {
    final controller = TextEditingController(text: '第一行');
    await _pumpEditor(tester, controller);
    await _activateFirstBlock(tester);

    final field = find.byType(TextField);
    await tester.showKeyboard(field);
    await tester.pump();
    _expectSingleFocusWithKeyboard(tester);

    final logStart = tester.testTextInput.log.length;
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '第一行\n',
        selection: TextSelection.collapsed(offset: 4),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    expect(controller.text, contains('第一行'));
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    _expectSingleFocusWithKeyboard(tester, reason: '换行后应继续停留在新段落的输入框');
    _expectInputConnectionNotClosed(tester, logStart);

    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '第二行',
        selection: TextSelection.collapsed(offset: 3),
      ),
    );
    await tester.pump();
    expect(controller.text, contains('第二行'));
    _expectSingleFocusWithKeyboard(tester);

    final secondLogStart = tester.testTextInput.log.length;
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '第二行\n',
        selection: TextSelection.collapsed(offset: 4),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(controller.text, contains('第二行'));
    _expectSingleFocusWithKeyboard(tester, reason: '连续换行后仍应保持焦点和键盘');
    _expectInputConnectionNotClosed(tester, secondLogStart);
  });

  testWidgets('即时编辑器切换编辑块时输入连接保持不断开', (tester) async {
    final controller = TextEditingController(text: '# 标题\n\n正文');
    await _pumpEditor(tester, controller);
    await _activateFirstBlock(tester);

    final field = find.byType(TextField);
    await tester.showKeyboard(field);
    await tester.pump();
    _expectSingleFocusWithKeyboard(tester);

    final logStart = tester.testTextInput.log.length;
    await tester.tap(find.byType(MarkdownView).last, warnIfMissed: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '正文',
    );
    _expectSingleFocusWithKeyboard(tester, reason: '切换到另一块编辑时不应丢焦点');
    _expectInputConnectionNotClosed(tester, logStart);
  });

  testWidgets('表格块激活后显示源码编辑提示，编辑全文会写回控制器并保持焦点', (tester) async {
    final controller = TextEditingController(
      text: '| A | B |\n| --- | --- |\n| 1 | 2 |',
    );
    await _pumpEditor(tester, controller);
    await _activateFirstBlock(tester);

    expect(find.textContaining('表格：直接编辑 Markdown 源码'), findsOneWidget);
    final field = find.byType(TextField);
    expect(tester.widget<TextField>(field).controller!.text, controller.text);
    await tester.showKeyboard(field);
    await tester.pump();
    _expectSingleFocusWithKeyboard(tester);

    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '| A | B |\n| --- | --- |\n| 1 | 2 |\n| 3 | 4 |',
        selection: TextSelection.collapsed(offset: 43),
      ),
    );
    await tester.pump();
    expect(controller.text, contains('| 3 | 4 |'));
    _expectSingleFocusWithKeyboard(tester);
  });

  testWidgets('即时编辑器多行块内删除字符时保持焦点、光标和输入连接', (tester) async {
    final controller = TextEditingController(text: '第一行\n第二行\n第三行');
    await _pumpEditor(tester, controller);
    await _activateFirstBlock(tester);

    final field = find.byType(TextField);
    await tester.showKeyboard(field);
    await tester.pump();
    final active = tester.widget<TextField>(field).controller!;
    active.selection = const TextSelection.collapsed(offset: 3);
    await tester.pump();

    final logStart = tester.testTextInput.log.length;
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '第一\n第二行\n第三行',
        selection: TextSelection.collapsed(offset: 2),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    expect(controller.text, '第一\n第二行\n第三行');
    expect(active.text, '第一\n第二行\n第三行');
    expect(active.selection.baseOffset, 2);
    _expectSingleFocusWithKeyboard(tester, reason: '多行块内删除后应保持当前输入框焦点');
    _expectInputConnectionNotClosed(tester, logStart);
  });

  testWidgets('连续回车会保留多个换行', (tester) async {
    final controller = TextEditingController(text: '第一行');
    await _pumpEditor(tester, controller);
    await _activateFirstBlock(tester);
    await tester.showKeyboard(find.byType(TextField));
    await tester.pump();

    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '第一行\n',
        selection: TextSelection.collapsed(offset: 4),
      ),
    );
    await tester.pump();
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '\n',
        selection: TextSelection.collapsed(offset: 1),
      ),
    );
    await tester.pump();
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '\n',
        selection: TextSelection.collapsed(offset: 1),
      ),
    );
    await tester.pump();

    expect(controller.text, '第一行\n\n\n');
    _expectSingleFocusWithKeyboard(tester, reason: '连续换行后仍应保持焦点');
  });

  testWidgets('在第二行块首退格会并回第一行', (tester) async {
    final controller = TextEditingController(text: '第一行');
    await _pumpEditor(tester, controller);
    await _activateFirstBlock(tester);
    await tester.showKeyboard(find.byType(TextField));
    await tester.pump();

    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '第一行\n',
        selection: TextSelection.collapsed(offset: 4),
      ),
    );
    await tester.pump();
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '第二行',
        selection: TextSelection.collapsed(offset: 3),
      ),
    );
    await tester.pump();
    final active = tester.widget<TextField>(find.byType(TextField)).controller!;
    active.selection = const TextSelection.collapsed(offset: 0);
    await tester.pump();

    final logStart = tester.testTextInput.log.length;
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    expect(controller.text, '第一行第二行');
    _expectSingleFocusWithKeyboard(tester, reason: '块首退格合并后应保持焦点');
    _expectInputConnectionNotClosed(tester, logStart);
  });

  testWidgets('删空第二行后会自动回到第一行末', (tester) async {
    final controller = TextEditingController(text: '第一行');
    await _pumpEditor(tester, controller);
    await _activateFirstBlock(tester);
    await tester.showKeyboard(find.byType(TextField));
    await tester.pump();

    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '第一行\n',
        selection: TextSelection.collapsed(offset: 4),
      ),
    );
    await tester.pump();
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '第二行',
        selection: TextSelection.collapsed(offset: 3),
      ),
    );
    await tester.pump();
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '',
        selection: TextSelection.collapsed(offset: 0),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    expect(controller.text, '第一行');
    _expectSingleFocusWithKeyboard(tester, reason: '删空第二行后应回到第一行');
  });

  testWidgets('即时渲染里 Ctrl+A 交给宿主做整篇全选', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final controller = TextEditingController(text: '第一行\n\n第二行');
    addTearDown(controller.dispose);
    var selectAll = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LiveMarkdownEditor(
            controller: controller,
            onSelectAll: () => selectAll++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _activateFirstBlock(tester);
    await tester.showKeyboard(find.byType(TextField));
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    expect(selectAll, 1);
  });
}
