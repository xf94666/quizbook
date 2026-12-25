import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import 'markdown_editing.dart';

class MarkdownToolbar extends StatelessWidget {
  const MarkdownToolbar({
    super.key,
    required this.controller,
    required this.expanded,
    required this.onToggleExpanded,
    this.focusNode,
  });

  final TextEditingController controller;
  final bool expanded;
  final VoidCallback onToggleExpanded;
  final FocusNode? focusNode;

  void _run(void Function(TextEditingController) action) {
    action(controller);
    focusNode?.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.card,
        border: Border(top: BorderSide(color: AppColors.line)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 46,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                children: [
                  _ToolButton(
                    icon: Icons.format_bold,
                    tooltip: '加粗',
                    onTap: () => _run(MarkdownEditing.bold),
                  ),
                  _ToolButton(
                    icon: Icons.format_italic,
                    tooltip: '斜体',
                    onTap: () => _run(MarkdownEditing.italic),
                  ),
                  _ToolButton(
                    icon: Icons.format_list_bulleted,
                    tooltip: '无序列表',
                    onTap: () => _run(MarkdownEditing.bulletList),
                  ),
                  _ToolButton(
                    icon: Icons.checklist,
                    tooltip: '任务列表',
                    onTap: () => _run(MarkdownEditing.taskList),
                  ),
                  _ToolButton(
                    icon: Icons.format_quote,
                    tooltip: '引用',
                    onTap: () => _run(MarkdownEditing.quote),
                  ),
                  _ToolButton(
                    icon: Icons.code,
                    tooltip: '行内代码',
                    onTap: () => _run(MarkdownEditing.inlineCode),
                  ),
                  _ToolButton(
                    icon: Icons.link,
                    tooltip: '链接',
                    onTap: () => _run(MarkdownEditing.link),
                  ),
                  _ToolButton(
                    icon: Icons.schedule,
                    tooltip: '插入时间',
                    onTap: () => _run(MarkdownEditing.time),
                  ),
                  _ToolButton(
                    icon: expanded ? Icons.expand_less : Icons.more_horiz,
                    tooltip: expanded ? '收起' : '更多',
                    onTap: onToggleExpanded,
                    highlighted: expanded,
                  ),
                ],
              ),
            ),
            if (expanded)
              Container(
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: AppColors.line)),
                ),
                child: SizedBox(
                  height: 46,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    children: [
                      _TextToolButton(
                        label: 'H1',
                        tooltip: '一级标题',
                        onTap: () => _run((c) => MarkdownEditing.heading(c, 1)),
                      ),
                      _TextToolButton(
                        label: 'H2',
                        tooltip: '二级标题',
                        onTap: () => _run((c) => MarkdownEditing.heading(c, 2)),
                      ),
                      _ToolButton(
                        icon: Icons.format_strikethrough,
                        tooltip: '删除线',
                        onTap: () => _run(MarkdownEditing.strikethrough),
                      ),
                      _ToolButton(
                        icon: Icons.format_list_numbered,
                        tooltip: '有序列表',
                        onTap: () => _run(MarkdownEditing.numberedList),
                      ),
                      _ToolButton(
                        icon: Icons.table_chart_outlined,
                        tooltip: '表格',
                        onTap: () => _run(MarkdownEditing.table),
                      ),
                      _ToolButton(
                        icon: Icons.image_outlined,
                        tooltip: '图片',
                        onTap: () => _run(MarkdownEditing.image),
                      ),
                      _ToolButton(
                        icon: Icons.horizontal_rule,
                        tooltip: '分割线',
                        onTap: () => _run(MarkdownEditing.divider),
                      ),
                      _ToolButton(
                        icon: Icons.data_object,
                        tooltip: '代码块',
                        onTap: () => _run(MarkdownEditing.codeBlock),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.highlighted = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Container(
            width: 38,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: highlighted ? AppColors.accentSoft : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              icon,
              size: 20,
              color: highlighted ? AppColors.accentDeep : AppColors.ink2,
            ),
          ),
        ),
      ),
    );
  }
}

class _TextToolButton extends StatelessWidget {
  const _TextToolButton({
    required this.label,
    required this.tooltip,
    required this.onTap,
  });

  final String label;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Container(
            width: 38,
            height: 36,
            alignment: Alignment.center,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.ink2,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
