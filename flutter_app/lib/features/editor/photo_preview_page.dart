import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';

/// 选图页网格与全屏预览共用的一张图片。
///
/// 这里不直接暴露 `photo_manager` 的 `AssetEntity`，而是把取缩略图、取预览图、
/// 取真实文件路径包成三个回调：页面因此可以在 Widget 测试里用假数据完整跑通，
/// 也不会把平台对象泄漏到 UI 层。
class PickerAsset {
  PickerAsset({
    required this.id,
    this.title,
    required this.width,
    required this.height,
    required this.loadThumbnail,
    required this.loadPreview,
    required this.resolvePath,
  });

  final String id;
  final String? title;
  final int width;
  final int height;

  /// 网格缩略图：返回边长不超过 [size] 的方形图字节。
  final Future<Uint8List?> Function(int size) loadThumbnail;

  /// 全屏预览图：返回长边不超过 [maxSide] 的图片字节（保持原始宽高比）。
  final Future<Uint8List?> Function(int maxSide) loadPreview;

  /// 提交时取可直接读取的文件路径；返回 null 表示尚未被系统索引、无权限或文件已丢失。
  final Future<String?> Function() resolvePath;

  String get sizeLabel => width > 0 && height > 0 ? '$width × $height' : '';
}

/// 已选图片（有序，列表下标 + 1 就是网格角标序号）。
///
/// 选图网格与全屏预览共用同一个实例：在任一处选择/取消，另一处立即同步，
/// 不需要等预览页退出后再回传结果。
class PhotoSelection extends ChangeNotifier {
  PhotoSelection({this.limit = 0, this.defaultOriginal = false});

  /// 最多可选张数，0 表示不限。
  final int limit;

  /// 每张图默认是否勾选「原图」（来自全局图片导入设置）。
  final bool defaultOriginal;
  final List<PickerAsset> _items = <PickerAsset>[];
  final Map<String, bool> _originalChoice = <String, bool>{};

  List<PickerAsset> get items => List<PickerAsset>.unmodifiable(_items);
  int get length => _items.length;
  bool get isEmpty => _items.isEmpty;

  bool contains(String id) => _items.any((item) => item.id == id);

  /// 某张图当前是否为原图；默认继承 [defaultOriginal]，点过「原图」后按单张覆盖。
  bool isOriginal(String id) => _originalChoice[id] ?? defaultOriginal;

  void setOriginal(String id, bool original) {
    if (isOriginal(id) == original && _originalChoice.containsKey(id)) return;
    if (isOriginal(id) == original) return;
    _originalChoice[id] = original;
    notifyListeners();
  }

  void toggleOriginal(String id) => setOriginal(id, !isOriginal(id));

  /// 返回 1 起的选中序号；未选中返回 0。
  int orderOf(String id) {
    final index = _items.indexWhere((item) => item.id == id);
    return index < 0 ? 0 : index + 1;
  }

  /// 切换选中状态；返回 false 表示已达 [limit] 上限、状态没有变化。
  bool toggle(PickerAsset asset) {
    final index = _items.indexWhere((item) => item.id == asset.id);
    if (index >= 0) {
      _items.removeAt(index);
      notifyListeners();
      return true;
    }
    if (limit > 0 && _items.length >= limit) return false;
    _items.add(asset);
    notifyListeners();
    return true;
  }
}

/// 微信式全屏大图预览：左右滑动翻页、双指缩放、底部选择/取消选择。
///
/// 选择状态通过共享的 [selection] 与选图网格实时同步。
class PhotoPreviewPage extends StatefulWidget {
  const PhotoPreviewPage({
    super.key,
    required this.assets,
    required this.initialIndex,
    required this.selection,
  });

  final List<PickerAsset> assets;
  final int initialIndex;
  final PhotoSelection selection;

  @override
  State<PhotoPreviewPage> createState() => _PhotoPreviewPageState();
}

class _PhotoPreviewPageState extends State<PhotoPreviewPage> {
  late final PageController _pageController;
  late int _index;
  bool _zoomed = false;

  @override
  void initState() {
    super.initState();
    final maxIndex = widget.assets.isEmpty ? 0 : widget.assets.length - 1;
    _index = widget.initialIndex.clamp(0, maxIndex);
    _pageController = PageController(initialPage: _index);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _toggleCurrent() {
    if (widget.assets.isEmpty) return;
    final changed = widget.selection.toggle(widget.assets[_index]);
    if (!changed && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('最多只能选 ${widget.selection.limit} 张')),
        );
    }
  }

  void _handleZoomChanged(int pageIndex, bool zoomed) {
    if (pageIndex != _index || zoomed == _zoomed) return;
    setState(() => _zoomed = zoomed);
  }

  @override
  Widget build(BuildContext context) {
    final assets = widget.assets;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: assets.isEmpty
            ? const SafeArea(
                child: Center(
                  child: Text('没有可预览的图片', style: TextStyle(color: Colors.white70)),
                ),
              )
            : Stack(
                fit: StackFit.expand,
                children: [
                  PageView.builder(
                    key: const Key('photo-preview-pager'),
                    controller: _pageController,
                    // 放大图片后锁住翻页，让横向拖动用于平移查看细节；
                    // 缩回 1 倍后恢复左右滑翻页。
                    physics: _zoomed
                        ? const NeverScrollableScrollPhysics()
                        : const PageScrollPhysics(),
                    itemCount: assets.length,
                    onPageChanged: (index) {
                      setState(() {
                        _index = index;
                        _zoomed = false;
                      });
                    },
                    itemBuilder: (context, index) {
                      final asset = assets[index];
                      return _ZoomablePreview(
                        key: ValueKey<String>('preview-${asset.id}'),
                        asset: asset,
                        onZoomChanged: (zoomed) =>
                            _handleZoomChanged(index, zoomed),
                      );
                    },
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    child: DecoratedBox(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.black54, Colors.transparent],
                        ),
                      ),
                      child: SafeArea(
                        bottom: false,
                        child: Row(
                          children: [
                            SizedBox(
                              width: 48,
                              child: IconButton(
                                key: const Key('photo-preview-back'),
                                tooltip: '返回',
                                onPressed: () => Navigator.of(context).pop(),
                                icon: const Icon(
                                  Icons.arrow_back,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Center(
                                child: Text(
                                  '${_index + 1}/${assets.length}',
                                  key: const Key('photo-preview-counter'),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 56,
                              child: Center(
                                child: ListenableBuilder(
                                  listenable: widget.selection,
                                  builder: (context, _) {
                                    final count = widget.selection.length;
                                    return Text(
                                      count == 0 ? '' : '已选 $count',
                                      key: const Key('photo-preview-count'),
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 12,
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: DecoratedBox(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [Colors.black87, Colors.transparent],
                        ),
                      ),
                      child: SafeArea(
                        top: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(32, 28, 32, 16),
                          child: ListenableBuilder(
                            listenable: widget.selection,
                            builder: (context, _) {
                              final current = assets[_index];
                              final selected =
                                  widget.selection.contains(current.id);
                              final original = widget.selection.isOriginal(
                                current.id,
                              );
                              return Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  OutlinedButton.icon(
                                    key: const Key('photo-preview-original'),
                                    onPressed: () => widget.selection
                                        .toggleOriginal(current.id),
                                    icon: Icon(
                                      original
                                          ? Icons.check_circle
                                          : Icons.circle_outlined,
                                      size: 17,
                                    ),
                                    label: Text(
                                      original ? '原图' : '压缩',
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: Colors.white,
                                      backgroundColor: original
                                          ? AppColors.accent.withValues(
                                              alpha: 0.85,
                                            )
                                          : Colors.white24,
                                      side: BorderSide(
                                        color: original
                                            ? AppColors.accent
                                            : Colors.white54,
                                      ),
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 6,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  SizedBox(
                                    height: 48,
                                    child: ElevatedButton.icon(
                                      key: const Key('photo-preview-toggle'),
                                      onPressed: _toggleCurrent,
                                      icon: Icon(
                                        selected
                                            ? Icons.check_circle
                                            : Icons.add_circle_outline,
                                        size: 20,
                                      ),
                                      label: Text(
                                        selected ? '取消选择' : '选择',
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: selected
                                            ? Colors.white24
                                            : AppColors.accent,
                                        foregroundColor: Colors.white,
                                        elevation: 0,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            24,
                                          ),
                                          side: BorderSide(
                                            color: selected
                                                ? Colors.white54
                                                : Colors.transparent,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _ZoomablePreview extends StatefulWidget {
  const _ZoomablePreview({
    super.key,
    required this.asset,
    required this.onZoomChanged,
  });

  final PickerAsset asset;
  final ValueChanged<bool> onZoomChanged;

  @override
  State<_ZoomablePreview> createState() => _ZoomablePreviewState();
}

class _ZoomablePreviewState extends State<_ZoomablePreview> {
  final TransformationController _transform = TransformationController();
  late final Future<Uint8List?> _future;
  bool _zoomed = false;

  @override
  void initState() {
    super.initState();
    _transform.addListener(_handleTransform);
    _future = _load();
  }

  Future<Uint8List?> _load() async {
    try {
      return await widget.asset.loadPreview(1600);
    } catch (_) {
      return null;
    }
  }

  void _handleTransform() {
    final zoomed = _transform.value.getMaxScaleOnAxis() > 1.01;
    if (zoomed == _zoomed) return;
    _zoomed = zoomed;
    widget.onZoomChanged(zoomed);
  }

  @override
  void dispose() {
    _transform.removeListener(_handleTransform);
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Colors.white70,
            ),
          );
        }
        final bytes = snapshot.data;
        if (bytes == null || bytes.isEmpty) {
          return const _UnreadablePreview();
        }
        return InteractiveViewer(
          key: ValueKey<String>('photo-preview-viewer-${widget.asset.id}'),
          transformationController: _transform,
          minScale: 1,
          maxScale: 5,
          child: Center(
            child: Image.memory(
              bytes,
              key: ValueKey<String>('photo-preview-image-${widget.asset.id}'),
              fit: BoxFit.contain,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => const _UnreadablePreview(),
            ),
          ),
        );
      },
    );
  }
}

class _UnreadablePreview extends StatelessWidget {
  const _UnreadablePreview();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: const [
            Icon(Icons.broken_image_outlined, color: Colors.white54, size: 48),
            SizedBox(height: 12),
            Text(
              '无法读取这张图片',
              style: TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            SizedBox(height: 6),
            Text(
              '可能还没有被系统相册索引，返回刷新相册或改用系统文件选择器',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white60, fontSize: 13, height: 1.5),
            ),
          ],
        ),
      ),
    );
  }
}