import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../core/theme/app_theme.dart';

/// 批量导入图片前的确认页：显示序号、可拖动改顺序、可单张删除。
/// 返回确认后的路径列表（按用户排定的顺序）；取消返回 null。
class ImageImportPage extends StatefulWidget {
  const ImageImportPage({super.key, required this.paths});

  final List<String> paths;

  @override
  State<ImageImportPage> createState() => _ImageImportPageState();
}

class _PickedImage {
  _PickedImage({required this.path, required this.bytes});

  final String path;
  final int bytes;

  String get name => p.basename(path);

  String get sizeLabel {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) return '${(bytes / 1024).round()} KB';
    return '$bytes B';
  }
}

class _ImageImportPageState extends State<ImageImportPage> {
  List<_PickedImage> _items = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = <_PickedImage>[];
    for (final path in widget.paths) {
      var bytes = 0;
      try {
        bytes = await File(path).length();
      } catch (_) {}
      items.add(_PickedImage(path: path, bytes: bytes));
    }
    if (!mounted) return;
    setState(() {
      _items = items;
      _loading = false;
    });
  }

  void _remove(int index) {
    final next = [..._items]..removeAt(index);
    if (next.isEmpty) {
      Navigator.of(context).pop<List<String>>();
      return;
    }
    setState(() => _items = next);
  }

  void _confirm() {
    Navigator.of(context).pop(_items.map((item) => item.path).toList());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_loading ? '导入图片' : '导入图片 · 共 ${_items.length} 张'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
                  child: Row(
                    children: [
                      Icon(
                        Icons.drag_indicator,
                        size: 16,
                        color: AppColors.muted,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '长按拖动可调整顺序，插入正文时按这里的序号来',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ReorderableListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                    buildDefaultDragHandles: false,
                    itemCount: _items.length,
                    onReorderItem: (oldIndex, newIndex) {
                      setState(() {
                        final item = _items.removeAt(oldIndex);
                        _items.insert(newIndex, item);
                      });
                    },
                    itemBuilder: (context, index) {
                      final item = _items[index];
                      return Padding(
                        key: ValueKey('${item.path}#$index'),
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.surface,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: AppColors.muted.withValues(alpha: 0.18),
                            ),
                          ),
                          child: Row(
                            children: [
                              ReorderableDragStartListener(
                                index: index,
                                child: Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: Icon(
                                    Icons.drag_indicator,
                                    size: 18,
                                    color: AppColors.muted,
                                  ),
                                ),
                              ),
                              _IndexBadge(index: index + 1),
                              const SizedBox(width: 10),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Image.file(
                                  File(item.path),
                                  width: 52,
                                  height: 52,
                                  cacheWidth: 160,
                                  fit: BoxFit.cover,
                                  errorBuilder: (context, error, stack) =>
                                      Container(
                                        width: 52,
                                        height: 52,
                                        color: AppColors.muted.withValues(
                                          alpha: 0.12,
                                        ),
                                        child: Icon(
                                          Icons.broken_image_outlined,
                                          size: 18,
                                          color: AppColors.muted,
                                        ),
                                      ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: AppColors.ink,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      item.sizeLabel,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: AppColors.muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: '移除这一张',
                                onPressed: () => _remove(index),
                                icon: Icon(
                                  Icons.close,
                                  size: 18,
                                  color: AppColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _items.isEmpty ? null : _confirm,
                        child: Text('按此顺序插入 ${_items.length} 张'),
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class _IndexBadge extends StatelessWidget {
  const _IndexBadge({required this.index});

  final int index;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.accentDeep,
        shape: BoxShape.circle,
      ),
      child: Text(
        '$index',
        style: const TextStyle(
          fontSize: 11,
          height: 1,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
      ),
    );
  }
}