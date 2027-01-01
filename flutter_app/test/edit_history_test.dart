import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:slipbook/features/editor/edit_history.dart';

TextEditingValue value(String text) =>
    TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));

void main() {
  test('连续输入合并为一步，撤销重做可回到对应文本', () {
    final history = EditHistory();
    history.reset(value(''));
    history.record(value('a'));
    history.record(value('ab'));
    expect(history.canUndo, isTrue);
    expect(history.canRedo, isFalse);
    expect(history.undo()?.text, '');
    expect(history.canRedo, isTrue);
    expect(history.redo()?.text, 'ab');
    expect(history.redo(), isNull);
  });

  test('结构操作打断合并，形成独立的撤销步骤', () {
    final history = EditHistory(coalesceWindow: const Duration(minutes: 1));
    history.reset(value('表'));
    history.record(value('表格'));
    history.breakCoalescing();
    history.record(value('表格\n| A |'));
    expect(history.undo()?.text, '表格');
    expect(history.undo()?.text, '表');
    expect(history.redo()?.text, '表格');
  });

  test('新编辑会丢弃重做分支，超过上限裁剪旧记录', () {
    final history = EditHistory(maxEntries: 3, coalesceWindow: Duration.zero);
    history.reset(value('0'));
    history.record(value('1'));
    history.record(value('2'));
    history.undo();
    history.record(value('x'));
    expect(history.canRedo, isFalse);
    expect(history.undo()?.text, '1');
    expect(history.redo()?.text, 'x');
    history.breakCoalescing();
    history.record(value('y'));
    history.breakCoalescing();
    history.record(value('z'));
    expect(history.undo()?.text, 'y');
    expect(history.undo()?.text, 'x');
    expect(history.undo(), isNull);
  });
}
