import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/theme/app_theme.dart';
import '../features/editor/markdown_blocks.dart';

typedef LocalImageResolver = Future<File?> Function(String fileId);

/// 图片在 Markdown 里是行内元素：连续两行 `![](...)` 会被解析成**同一个段落**，
/// 两个图片挤在一行里，第二张往往超出可视宽度而看不见。
/// 渲染前把「相邻的独立图片行」之间补一个空行，让每张图各自成为一个段落。
/// 只处理围栏代码块之外的内容，不改动用户正文。
String separateImageLines(String data) {
  if (!data.contains('![')) return data;
  final imageLine = RegExp(r'^\s*!\[[^\]]*\]\([^)\s]+\)\s*$');
  final fence = RegExp(r'^\s{0,3}(```+|~~~+)');
  final lines = data.split('\n');
  final out = <String>[];
  var inFence = false;
  String? fenceMarker;
  for (final line in lines) {
    final match = fence.firstMatch(line);
    if (match != null) {
      final marker = match.group(1)!;
      if (!inFence) {
        inFence = true;
        fenceMarker = marker[0];
      } else if (line.trim().startsWith(fenceMarker!)) {
        inFence = false;
        fenceMarker = null;
      }
      out.add(line);
      continue;
    }
    final previous = out.isEmpty ? null : out.last;
    if (!inFence &&
        previous != null &&
        previous.trim().isNotEmpty &&
        imageLine.hasMatch(previous) &&
        imageLine.hasMatch(line)) {
      out.add('');
    }
    out.add(line);
  }
  return out.join('\n');
}

class MarkdownView extends StatelessWidget {
  const MarkdownView({
    super.key,
    required this.data,
    this.padding = EdgeInsets.zero,
    this.selectable = true,
    this.resolveLocalImage,
    this.onToggleTask,
    this.onOpenEntry,
    this.blockKeys,
  });

  /// 块与块之间的间距。详情页整篇渲染与编辑页逐块渲染共用这一个值（B3）。
  static const double blockSpacing = 12;

  final String data;
  final EdgeInsets padding;
  final bool selectable;
  final LocalImageResolver? resolveLocalImage;

  /// 任务列表勾选框被点时回调（下标按任务项在正文中出现的顺序，从 0 开始）；
  /// 为空时保持只读的静态图标。
  final void Function(int index, bool checked)? onToggleTask;

  /// 点击 `slipbook-entry://` 内部文档链接时回调目标条目 id（#25）。
  final void Function(String entryId)? onOpenEntry;

  /// 按块下标绑定的 GlobalKey：供详情页拿到每个块的 RenderBox 做锚点定位
  /// 与目录跳转（B13/B17）。只外包一层 KeyedSubtree，不影响内部 key。
  final Map<int, GlobalKey>? blockKeys;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final body = theme.textTheme.bodyLarge ?? const TextStyle(fontSize: 16);
    final codeBackground = AppColors.accentSoft;
    final onToggleTask = this.onToggleTask;
    int taskItemsIn(String raw) =>
        raw.split('\n').where((line) => listLineType(line) == 'task').length;

    // B13/B17/B18/B19 的详情页按块分别重建 MarkdownBody；
    // 每个块用固定的全文起始序号 + 块内序号，避免重建时计数器归零把点击落到别的任务项。
    Widget bodyFor(String text, int taskBase) {
      final taskStates = <bool>[
        for (final line in text.split('\n'))
          if (listLineType(line) == 'task') taskChecked(line),
      ];
      var localTaskIndex = 0;
      return MarkdownBody(
        data: text,
        selectable: false,
        softLineBreak: true,
        checkboxBuilder: onToggleTask == null
            ? null
            : (checked) {
                // MarkdownBody 在 MediaQuery 等依赖变化时会重新解析同一份
                // builder；每次解析都会从头调用全部任务项，索引耗尽后回到 0，
                // 避免同一任务在第二次解析时被算成下一个任务。
                if (localTaskIndex >= taskStates.length) localTaskIndex = 0;
                final index = taskBase + localTaskIndex++;
                return _TaskCheckbox(
                  checked: checked,
                  onChanged: (value) => onToggleTask(index, value),
                );
              },
        imageBuilder: (uri, title, alt) {
          if (uri.scheme == 'slipbook-file') {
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
          p: body.copyWith(
            height: markdownBodyLineHeight,
            color: AppColors.ink,
          ),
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
          blockSpacing: blockSpacing,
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
          tableHeadCellsDecoration: BoxDecoration(color: AppColors.accentSoft),
          tableColumnWidth: const IntrinsicColumnWidth(),
          tableScrollbarThumbVisibility: true,
          checkbox: TextStyle(color: AppColors.accent),
          img: body,
        ),
        onTapLink: (text, href, title) async {
          final uri = href == null ? null : Uri.tryParse(href);
          if (uri == null) return;
          if (uri.scheme == 'slipbook-entry') {
            final id = uri.host.isNotEmpty
                ? uri.host
                : uri.path.replaceFirst(RegExp(r'^/+'), '');
            final handler = onOpenEntry;
            if (id.isNotEmpty && handler != null) {
              handler(id);
              return;
            }
            if (context.mounted) {
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(const SnackBar(content: Text('链接指向的文档不在本机或已删除')));
            }
            return;
          }
          final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
          if (!ok && context.mounted) {
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text('打不开链接：$href')));
          }
        },
      );
    }

    final blocks = splitMarkdownBlocks(data);
    final textScaler = MediaQuery.textScalerOf(context);
    final children = <Widget>[];
    var previousBlank = false;
    var taskBase = 0;
    for (var i = 0; i < blocks.length; i++) {
      final block = blocks[i];
      final isBlank = block.raw.trim().isEmpty;
      final blockTaskBase = taskBase;
      if (block.type == 'task') {
        taskBase += taskItemsIn(block.raw);
      }
      final Widget child;
      if (isBlank) {
        // 每个空行/空格行单独保留一行高度，连续空行不再折叠（B11）。
        child = SizedBox(
          key: ValueKey('markdown-blank:$i'),
          height: textScaler.scale(markdownBlankLineHeight),
          width: double.infinity,
        );
      } else if (block.type == 'image') {
        child = _blockImage(block.raw) ?? bodyFor(block.raw, blockTaskBase);
      } else if (isMarkerOnlyBlock(block)) {
        // 只有标记没有正文：按对应样式留出空行高度，不显示残留标记字符。
        child = SizedBox(
          key: ValueKey('markdown-marker:$i'),
          height: textScaler.scale(markerOnlyBlockHeight(block)),
          width: double.infinity,
        );
      } else {
        child = bodyFor(block.raw, blockTaskBase);
      }
      if (children.isNotEmpty && !isBlank && !previousBlank) {
        children.add(const SizedBox(height: blockSpacing));
      }
      final blockKey = blockKeys?[i];
      children.add(
        blockKey != null ? KeyedSubtree(key: blockKey, child: child) : child,
      );
      previousBlank = isBlank;
    }
    Widget content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
    if (selectable) {
      content = SelectionArea(child: content);
    }
    return Padding(padding: padding, child: content);
  }

  /// 把单独的图片行渲染成块级图片：宽度撑满、按比例自适应高度。
  ///
  /// Markdown 里的图片是行内元素，两行相邻的图片会被解析进同一个段落，
  /// 挤在同一行里导致后一张看不见；按块渲染可以避免这个问题。
  Widget? _blockImage(String raw) {
    final match = RegExp(r'^!\[([^\]]*)\]\(([^)\s]+)\)\s*$')
        .firstMatch(raw.trim());
    if (match == null) return null;
    final alt = match.group(1);
    final uri = Uri.tryParse(match.group(2)!);
    if (uri == null) return null;
    Widget child;
    if (uri.scheme == 'slipbook-file') {
      final id = uri.host.isNotEmpty
          ? uri.host
          : uri.path.replaceFirst(RegExp(r'^/+'), '');
      final resolver = resolveLocalImage;
      if (id.isEmpty || resolver == null) {
        child = _imagePlaceholder(alt, uri);
      } else {
        child = _LocalFileImage(
          fileId: id,
          alt: alt,
          uri: uri,
          resolver: resolver,
          placeholder: _imagePlaceholder(alt, uri),
          expandWidth: true,
        );
      }
    } else if (uri.hasScheme && uri.host.isNotEmpty) {
      child = Image.network(
        uri.toString(),
        width: double.infinity,
        fit: BoxFit.fitWidth,
        errorBuilder: (_, _, _) => _imagePlaceholder(alt, uri),
      );
    } else {
      child = _imagePlaceholder(alt, uri);
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: ClipRRect(borderRadius: BorderRadius.circular(10), child: child),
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
              style: TextStyle(fontSize: 12, color: AppColors.accentDeep),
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
    this.expandWidth = false,
  });

  final String fileId;
  final String? alt;
  final Uri uri;
  final LocalImageResolver resolver;
  final Widget placeholder;

  /// 作为块级图片时撑满可用宽度并保持比例。
  final bool expandWidth;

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
            width: widget.expandWidth ? double.infinity : null,
            fit: widget.expandWidth ? BoxFit.fitWidth : null,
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
