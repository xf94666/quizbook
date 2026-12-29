import 'package:material_ui/material_ui.dart';

import '../../app_scope.dart';
import '../../core/theme/app_theme.dart';
import '../../state/settings_controller.dart';
import 'markdown_editing.dart';

void _noopTool(TextEditingController controller) {}

class MarkdownToolbar extends StatelessWidget {
  const MarkdownToolbar({
    super.key,
    required this.controller,
    this.focusNode,
    this.onPickImage,
    this.onPickDocument,
    this.leading,
  });

  /// 手机端把撤销/重做放进工具栏左端，避免键盘上方再多占一行统计栏（B14）。
  final Widget? leading;

  static const List<String> defaultOrder = [
    'bold',
    'italic',
    'bullet',
    'task',
    'quote',
    'heading',
    'inlineCode',
    'link',
    'docLink',
    'time',
    'strike',
    'numbered',
    'table',
    'image',
    'divider',
    'codeBlock',
  ];

  final TextEditingController controller;
  final FocusNode? focusNode;
  final VoidCallback? onPickImage;
  final VoidCallback? onPickDocument;

  static final List<_ToolDef> _allTools = [
    _ToolDef(
      id: 'bold',
      label: '加粗',
      icon: Icons.format_bold,
      apply: MarkdownEditing.bold,
    ),
    _ToolDef(
      id: 'italic',
      label: '斜体',
      icon: Icons.format_italic,
      apply: MarkdownEditing.italic,
    ),
    _ToolDef(
      id: 'bullet',
      label: '无序列表',
      icon: Icons.format_list_bulleted,
      apply: MarkdownEditing.bulletList,
    ),
    _ToolDef(
      id: 'task',
      label: '任务列表',
      icon: Icons.checklist,
      apply: MarkdownEditing.taskList,
    ),
    _ToolDef(
      id: 'quote',
      label: '引用',
      icon: Icons.format_quote,
      apply: MarkdownEditing.quote,
    ),
    _ToolDef(
      id: 'inlineCode',
      label: '行内代码',
      icon: Icons.code,
      apply: MarkdownEditing.inlineCode,
    ),
    _ToolDef(
      id: 'link',
      label: '链接',
      icon: Icons.link,
      apply: MarkdownEditing.link,
    ),
    _ToolDef(
      id: 'docLink',
      label: '插入文档',
      icon: Icons.article_outlined,
      apply: _noopTool,
    ),
    _ToolDef(
      id: 'time',
      label: '插入时间',
      icon: Icons.schedule,
      apply: MarkdownEditing.time,
    ),
    _ToolDef(
      id: 'heading',
      label: '标题（正文 → H1–H6）',
      icon: Icons.title,
      apply: MarkdownEditing.cycleHeading,
    ),
    _ToolDef(
      id: 'strike',
      label: '删除线',
      icon: Icons.format_strikethrough,
      apply: MarkdownEditing.strikethrough,
    ),
    _ToolDef(
      id: 'numbered',
      label: '有序列表',
      icon: Icons.format_list_numbered,
      apply: MarkdownEditing.numberedList,
    ),
    _ToolDef(
      id: 'table',
      label: '表格',
      icon: Icons.table_chart_outlined,
      apply: MarkdownEditing.table,
    ),
    _ToolDef(
      id: 'image',
      label: '图片',
      icon: Icons.image_outlined,
      apply: MarkdownEditing.image,
    ),
    _ToolDef(
      id: 'divider',
      label: '分割线',
      icon: Icons.horizontal_rule,
      apply: MarkdownEditing.divider,
    ),
    _ToolDef(
      id: 'codeBlock',
      label: '代码块',
      icon: Icons.data_object,
      apply: MarkdownEditing.codeBlock,
    ),
  ];

  List<_ToolDef> _orderedTools(SettingsController settings) {
    final byId = {for (final tool in _allTools) tool.id: tool};
    final result = <_ToolDef>[];
    final seen = <String>{};
    for (final rawId in [...settings.toolbarOrder, ...defaultOrder]) {
      final id = rawId == 'h1' || rawId == 'h2' ? 'heading' : rawId;
      final tool = byId[id];
      if (tool == null || !seen.add(id)) continue;
      if (id == 'docLink' && onPickDocument == null) continue;
      result.add(tool);
    }
    return result;
  }

  void _run(_ToolDef tool) {
    if (tool.id == 'image' && onPickImage != null) {
      onPickImage!();
      return;
    }
    if (tool.id == 'docLink') {
      onPickDocument?.call();
      return;
    }
    tool.apply(controller);
    focusNode?.requestFocus();
  }

  Future<void> _openMore(
    BuildContext context,
    List<_ToolDef> tools,
    SettingsController settings,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        final maxHeight = MediaQuery.sizeOf(sheetContext).height * 0.66;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '工具',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          Navigator.of(sheetContext).pop();
                          _openOrderEditor(context, tools, settings);
                        },
                        child: const Text('调整顺序'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Flexible(
                    child: SingleChildScrollView(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final width = (constraints.maxWidth - 16) / 3;
                          return Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: tools
                                .map(
                                  (tool) => SizedBox(
                                    width: width,
                                    child: _MoreToolButton(
                                      tool: tool,
                                      onTap: () {
                                        Navigator.of(sheetContext).pop();
                                        _run(tool);
                                      },
                                    ),
                                  ),
                                )
                                .toList(),
                          );
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '工具栏可左右滑动查看全部工具，点这里也能调整顺序。',
                    style: TextStyle(fontSize: 11, color: AppColors.muted),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _openOrderEditor(
    BuildContext context,
    List<_ToolDef> tools,
    SettingsController settings,
  ) async {
    final order = tools.map((tool) => tool.id).toList();
    final byId = {for (final tool in tools) tool.id: tool};
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final height = MediaQuery.sizeOf(sheetContext).height * 0.66;
            return SafeArea(
              child: SizedBox(
                height: height,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 8, 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '调整顺序',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: AppColors.ink,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () async {
                              final reset = [
                                ...MarkdownToolbar.defaultOrder.where(
                                  byId.containsKey,
                                ),
                              ];
                              await settings.setToolbarOrder(reset);
                              if (!sheetContext.mounted) return;
                              setSheetState(() {
                                order
                                  ..clear()
                                  ..addAll(reset);
                              });
                            },
                            child: const Text('恢复默认'),
                          ),
                          IconButton(
                            tooltip: '完成',
                            onPressed: () => Navigator.of(sheetContext).pop(),
                            icon: const Icon(Icons.check),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ReorderableListView.builder(
                        padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
                        itemCount: order.length,
                        onReorderItem: (oldIndex, newIndex) {
                          setSheetState(() {
                            final id = order.removeAt(oldIndex);
                            order.insert(newIndex, id);
                          });
                          settings.setToolbarOrder(order);
                        },
                        itemBuilder: (context, index) {
                          final tool = byId[order[index]]!;
                          return ListTile(
                            key: ValueKey(tool.id),
                            dense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 4,
                            ),
                            leading: Icon(
                              tool.icon ?? Icons.text_fields,
                              size: 20,
                              color: AppColors.ink2,
                            ),
                            title: Text(
                              tool.label,
                              style: const TextStyle(fontSize: 14),
                            ),
                            trailing: ReorderableDragStartListener(
                              index: index,
                              child: Icon(
                                Icons.drag_handle,
                                color: AppColors.muted,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(20, 4, 20, 10),
                      child: Text(
                        '工具栏可左右滑动查看全部工具。',
                        style: TextStyle(fontSize: 11, color: AppColors.muted),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppScope.of(context).settings;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final tools = _orderedTools(settings);
        return Container(
          decoration: BoxDecoration(
            color: AppColors.card,
            border: Border(top: BorderSide(color: AppColors.line)),
          ),
          child: SafeArea(
            top: false,
            child: SizedBox(
              height: 46,
              child: Row(
                children: [
                  ?leading,
                  Expanded(
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      children: [
                        for (final tool in tools)
                          if (tool.id == 'heading')
                            _HeadingToolButton(
                              controller: controller,
                              onTap: () => _run(tool),
                            )
                          else
                            _ToolButton(
                              icon: tool.icon!,
                              tooltip: tool.label,
                              onTap: () => _run(tool),
                            ),
                      ],
                    ),
                  ),
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      border: Border(left: BorderSide(color: AppColors.line)),
                    ),
                    child: _ToolButton(
                      icon: Icons.more_horiz,
                      tooltip: '更多',
                      onTap: () => _openMore(context, tools, settings),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ToolDef {
  const _ToolDef({
    required this.id,
    required this.label,
    this.icon,
    required this.apply,
  });

  final String id;
  final String label;
  final IconData? icon;
  final void Function(TextEditingController) apply;
}

class _MoreToolButton extends StatelessWidget {
  const _MoreToolButton({required this.tool, required this.onTap});

  final _ToolDef tool;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.paper,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: AppColors.line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 10),
          child: Row(
            children: [
              Icon(tool.icon, size: 17, color: AppColors.ink2),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  tool.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: AppColors.ink2),
                ),
              ),
            ],
          ),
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
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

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
            child: Icon(
              icon,
              size: 20,
              color: onTap == null
                  ? AppColors.muted.withValues(alpha: 0.35)
                  : AppColors.ink2,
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
              style: TextStyle(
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

class _HeadingToolButton extends StatelessWidget {
  const _HeadingToolButton({required this.controller, required this.onTap});

  final TextEditingController controller;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final level = MarkdownEditing.headingLevelAt(controller);
        return _TextToolButton(
          label: level == 0 ? 'H' : 'H$level',
          tooltip: level == 0 ? '正文，点按变 H1' : '当前 H$level，点按升级',
          onTap: onTap,
        );
      },
    );
  }
}
