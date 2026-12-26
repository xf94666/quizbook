import 'package:flutter/widgets.dart';

/// 记录正文编辑历史，供工具栏和表格操作共用的撤销/重做使用。
/// 连续输入会合并成一步；表格结构操作通过 [breakCoalescing] 单独成步。
class EditHistory {
  EditHistory({
    this.maxEntries = 80,
    this.coalesceWindow = const Duration(milliseconds: 900),
  });

  final int maxEntries;
  final Duration coalesceWindow;

  final List<TextEditingValue> _states = [];
  int _index = -1;
  DateTime? _lastRecordAt;
  bool _forceNewEntry = false;

  void reset(TextEditingValue value) {
    _states
      ..clear()
      ..add(value);
    _index = 0;
    _lastRecordAt = null;
    _forceNewEntry = false;
  }

  void record(TextEditingValue value) {
    if (_states.isEmpty) {
      reset(value);
      return;
    }
    final current = _states[_index];
    if (current.text == value.text) return;
    if (_index < _states.length - 1) {
      _states.removeRange(_index + 1, _states.length);
    }
    final now = DateTime.now();
    final coalesce =
        !_forceNewEntry &&
        _lastRecordAt != null &&
        now.difference(_lastRecordAt!) < coalesceWindow &&
        _index == _states.length - 1;
    if (coalesce) {
      _states[_index] = value;
    } else {
      _states.add(value);
      while (_states.length > maxEntries) {
        _states.removeAt(0);
      }
      _index = _states.length - 1;
    }
    _lastRecordAt = now;
    _forceNewEntry = false;
  }

  void breakCoalescing() {
    _forceNewEntry = true;
    _lastRecordAt = null;
  }

  bool get canUndo => _index > 0;

  bool get canRedo => _index >= 0 && _index < _states.length - 1;

  TextEditingValue? undo() {
    if (!canUndo) return null;
    _index--;
    _lastRecordAt = null;
    _forceNewEntry = false;
    return _states[_index];
  }

  TextEditingValue? redo() {
    if (!canRedo) return null;
    _index++;
    _lastRecordAt = null;
    _forceNewEntry = false;
    return _states[_index];
  }
}
