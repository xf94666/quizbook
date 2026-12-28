import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/theme/app_theme.dart';

typedef LocalImageResolver = Future<File?> Function(String fileId);

class MarkdownView extends StatelessWidget {
  const MarkdownView({
    super.key,
    required this.data,
    this.padding = EdgeInsets.zero,
    this.selectable = true,
    this.compact = false,
    this.resolveLocalImage,
    this.onToggleTask,
  });

  final String data;
  final EdgeInsets padding;
  final bool selectable;
  final bool compact;
  final LocalImageResolver? resolveLocalImage;
  /// 任务列表勾选框被点时回调（下标按任务项在正文中出现的顺序，从 0 开始）；
  /// 为空时保持只读的静态图标。
  final void Function(int index, bool checked)? onToggleTask;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final body = theme.textTheme.bodyLarge ?? const TextStyle(fontSize: 16);
    final codeBackground = AppColors.accentSoft;
    final onToggleTask = this.onToggleTask;
    var taskIndex = 0;

    return Padding(
      padding: padding,
      child: MarkdownBody(
        data: data,
        selectable: selectable,
        softLineBreak: true,
        checkboxBuilder: onToggleTask == null
            ? null
            : (checked) {
                final index = taskIndex++;
                return _TaskCheckbox(
                  checked: checked,
                  onChanged: (value) => onToggleTask(index, value),
                );
              },
        imageBuilder: (uri, title, alt) {
          if (uri.scheme == 'shijian-file') {
            final id = uri.host.isNotEmpty
                ? uri.host
                : uri.path.replaceFirst(RegExp(r'^/+'), '');
            final resolver = resolveLocalImage;
            if (id.isEmpty || resolver == null) {
              return _imagePlaceholder(alt, uri);
            }
            return _LocalFileImage(
              fileId: id,
              alt: alt,
              uri: uri,
              resolver: resolver,
              placeholder: _imagePlaceholder(alt, uri),
            );
          }
          if (!uri.hasScheme || uri.host.isEmpty) {
            return _imagePlaceholder(alt, uri);
          }
          return Image.network(
            uri.toString(),
            errorBuilder: (_, _, _) => _imagePlaceholder(alt, uri),
          );
        },
        styleSheet: MarkdownStyleSheet(
          p: body.copyWith(height: 1.75, color: AppColors.ink),
          a: TextStyle(
            color: AppColors.accentDeep,
            decoration: TextDecoration.underline,
            decorationColor: AppColors.blueBorder,
          ),
          em: const TextStyle(fontStyle: FontStyle.italic),
          strong: const TextStyle(fontWeight: FontWeight.w700),
          del: const TextStyle(decoration: TextDecoration.lineThrough),
          h1: TextStyle(
            fontSize: 25,
            height: 1.35,
            fontWeight: FontWeight.w700,
            color: AppColors.ink,
          ),
          h2: TextStyle(
            fontSize: 21,
            height: 1.4,
            fontWeight: FontWeight.w700,
            color: AppColors.ink,
          ),
          h3: TextStyle(
            fontSize: 18,
            height: 1.45,
            fontWeight: FontWeight.w600,
            color: AppColors.ink,
          ),
          h4: TextStyle(
            fontSize: 16,
            height: 1.5,
            fontWeight: FontWeight.w600,
            color: AppColors.ink,
          ),
          h5: TextStyle(
            fontSize: 15,
            height: 1.5,
            fontWeight: FontWeight.w600,
            color: AppColors.ink,
          ),
          h6: TextStyle(
            fontSize: 14,
            height: 1.5,
            fontWeight: FontWeight.w600,
            color: AppColors.muted,
          ),
          blockSpacing: compact ? 0 : 12,
          listIndent: 22,
          listBullet: body.copyWith(color: AppColors.accent),
          code: TextStyle(
            fontFamily: 'monospace',
            fontSize: 13,
            height: 1.55,
            color: AppColors.accentDeep,
            backgroundColor: AppColors.accentSoft,
          ),
          codeblockPadding: const EdgeInsets.all(12),
          codeblockDecoration: BoxDecoration(
            color: codeBackground,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.blueBorder),
          ),
          blockquote: body.copyWith(color: AppColors.muted, height: 1.65),
          blockquotePadding: const EdgeInsets.fromLTRB(14, 8, 12, 8),
          blockquoteDecoration: BoxDecoration(
            color: AppColors.accentSoft,
            border: Border(
              left: BorderSide(color: AppColors.blueBorder, width: 3),
            ),
          ),
          horizontalRuleDecoration: BoxDecoration(
            border: Border(top: BorderSide(color: AppColors.line)),
          ),
          tableHead: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: AppColors.ink,
          ),
          tableBody: TextStyle(fontSize: 13, color: AppColors.ink),
          tableBorder: TableBorder.all(color: AppColors.line, width: 1),
          tableCellsPadding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 7,
          ),
          tableHeadCellsDecoration: BoxDecoration(
            color: AppColors.accentSoft,
          ),
          tableColumnWidth: const IntrinsicColumnWidth(),
          tableScrollbarThumbVisibility: true,
          checkbox: TextStyle(color: AppColors.accent),
          img: body,
        ),
        onTapLink: (text, href, title) async {
          final uri = href == null ? null : Uri.tryParse(href);
          if (uri == null) return;
          final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
          if (!ok && context.mounted) {
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text('打不开链接：$href')));
          }
        },
      ),
    );
  }

  Widget _imagePlaceholder(String? alt, Uri uri) {
    final label = (alt ?? '').trim();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.accentSoft,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.blueBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.image_outlined, size: 18, color: AppColors.accent),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label.isEmpty ? uri.toString() : '图片：$label',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.accentDeep,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TaskCheckbox extends StatelessWidget {
  const _TaskCheckbox({required this.checked, required this.onChanged});

  final bool checked;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Transform.scale(
      scale: 0.86,
      child: Checkbox(
        value: checked,
        onChanged: (value) => onChanged(value ?? false),
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: const VisualDensity(horizontal: -4, vertical: -4),
      ),
    );
  }
}

class _LocalFileImage extends StatefulWidget {
  const _LocalFileImage({
    required this.fileId,
    required this.alt,
    required this.uri,
    required this.resolver,
    required this.placeholder,
  });

  final String fileId;
  final String? alt;
  final Uri uri;
  final LocalImageResolver resolver;
  final Widget placeholder;

  @override
  State<_LocalFileImage> createState() => _LocalFileImageState();
}

class _LocalFileImageState extends State<_LocalFileImage> {
  late Future<File?> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.resolver(widget.fileId);
  }

  @override
  void didUpdateWidget(covariant _LocalFileImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fileId != widget.fileId ||
        oldWidget.resolver != widget.resolver) {
      _future = widget.resolver(widget.fileId);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<File?>(
      future: _future,
      builder: (context, snapshot) {
        final file = snapshot.data;
        if (snapshot.connectionState == ConnectionState.done && file != null) {
          return Image.file(
            file,
            errorBuilder: (_, _, _) => widget.placeholder,
          );
        }
        if (snapshot.connectionState == ConnectionState.done) {
          return widget.placeholder;
        }
        return widget.placeholder;
      },
    );
  }
}
