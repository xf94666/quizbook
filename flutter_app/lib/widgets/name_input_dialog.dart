import 'package:material_ui/material_ui.dart';

/// 分类、标签、设备名共用的名称输入弹窗。
Future<String?> showNameInputDialog(
  BuildContext context, {
  required String title,
  String? initialValue,
  String hint = '',
  String confirmLabel = '保存',
  int maxLength = 20,
}) async {
  final result = await showDialog<String>(
    context: context,
    builder: (_) => _NameInputDialog(
      title: title,
      initialValue: initialValue ?? '',
      hint: hint,
      confirmLabel: confirmLabel,
      maxLength: maxLength,
    ),
  );
  final value = result?.trim();
  if (value == null || value.isEmpty) return null;
  return value;
}

class _NameInputDialog extends StatefulWidget {
  const _NameInputDialog({
    required this.title,
    required this.initialValue,
    required this.hint,
    required this.confirmLabel,
    required this.maxLength,
  });

  final String title;
  final String initialValue;
  final String hint;
  final String confirmLabel;
  final int maxLength;

  @override
  State<_NameInputDialog> createState() => _NameInputDialogState();
}

class _NameInputDialogState extends State<_NameInputDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: widget.maxLength,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(hintText: widget.hint, counterText: ''),
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
