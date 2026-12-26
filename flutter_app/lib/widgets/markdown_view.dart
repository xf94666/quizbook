import 'package:material_ui/material_ui.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/theme/app_theme.dart';

class MarkdownView extends StatelessWidget {
  const MarkdownView({
    super.key,
    required this.data,
    this.padding = EdgeInsets.zero,
    this.selectable = true,
  });

  final String data;
  final EdgeInsets padding;
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final body = theme.textTheme.bodyLarge ?? const TextStyle(fontSize: 16);
    final codeBackground = AppColors.accentSoft;

    return Padding(
      padding: padding,
      child: MarkdownBody(
        data: data,
        selectable: selectable,
        softLineBreak: true,
        styleSheet: MarkdownStyleSheet(
          p: body.copyWith(height: 1.75, color: AppColors.ink),
          a: const TextStyle(
            color: AppColors.accentDeep,
            decoration: TextDecoration.underline,
            decorationColor: AppColors.blueBorder,
          ),
          em: const TextStyle(fontStyle: FontStyle.italic),
          strong: const TextStyle(fontWeight: FontWeight.w700),
          del: const TextStyle(decoration: TextDecoration.lineThrough),
          h1: const TextStyle(
            fontSize: 25,
            height: 1.35,
            fontWeight: FontWeight.w700,
            color: AppColors.ink,
          ),
          h2: const TextStyle(
            fontSize: 21,
            height: 1.4,
            fontWeight: FontWeight.w700,
            color: AppColors.ink,
          ),
          h3: const TextStyle(
            fontSize: 18,
            height: 1.45,
            fontWeight: FontWeight.w600,
            color: AppColors.ink,
          ),
          h4: const TextStyle(
            fontSize: 16,
            height: 1.5,
            fontWeight: FontWeight.w600,
            color: AppColors.ink,
          ),
          h5: const TextStyle(
            fontSize: 15,
            height: 1.5,
            fontWeight: FontWeight.w600,
            color: AppColors.ink,
          ),
          h6: const TextStyle(
            fontSize: 14,
            height: 1.5,
            fontWeight: FontWeight.w600,
            color: AppColors.muted,
          ),
          blockSpacing: 12,
          listIndent: 22,
          listBullet: body.copyWith(color: AppColors.accent),
          code: const TextStyle(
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
          blockquoteDecoration: const BoxDecoration(
            color: AppColors.accentSoft,
            border: Border(
              left: BorderSide(color: AppColors.blueBorder, width: 3),
            ),
          ),
          horizontalRuleDecoration: const BoxDecoration(
            border: Border(top: BorderSide(color: AppColors.line)),
          ),
          tableHead: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: AppColors.ink,
          ),
          tableBody: const TextStyle(fontSize: 13, color: AppColors.ink),
          tableBorder: TableBorder.all(color: AppColors.line, width: 1),
          tableCellsPadding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 7,
          ),
          tableHeadCellsDecoration: const BoxDecoration(
            color: AppColors.accentSoft,
          ),
          tableColumnWidth: const IntrinsicColumnWidth(),
          checkbox: const TextStyle(color: AppColors.accent),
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
}
