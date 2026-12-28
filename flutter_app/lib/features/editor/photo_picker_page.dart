import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../core/theme/app_theme.dart';

/// 自建相册选图页。
///
/// 系统 Photo Picker 的「影集」只列它预置的几类相册（收藏 / 相机 / 屏幕截图 / 下载），
/// 第三方目录（share、哔哩哔哩、数字电路等）不会出现，所以这里直接读 MediaStore
/// 把全部相册列出来：顶部可切相册，网格多选，右下角标序号。
class PhotoPickerPage extends StatefulWidget {
  const PhotoPickerPage({super.key, this.limit = 0});

  /// 最多可选张数，0 表示不限。
  final int limit;

  @override
  State<PhotoPickerPage> createState() => _PhotoPickerPageState();
}

class _PhotoPickerPageState extends State<PhotoPickerPage> {
  final ScrollController _scroll = ScrollController();
  final List<AssetEntity> _assets = <AssetEntity>[];
  final List<AssetEntity> _selected = <AssetEntity>[];

  List<AssetPathEntity> _albums = const <AssetPathEntity>[];
  final Map<String, int> _counts = <String, int>{};
  AssetPathEntity? _album;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  int _page = 0;
  String? _error;
  bool _submitting = false;

  static const int _pageSize = 60;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _boot();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 400) {
      _loadMore();
    }
  }

  Future<void> _boot() async {
    try {
      final permission = await PhotoManager.requestPermissionExtend();
      if (!permission.isAuth && !permission.hasAccess) {
        if (mounted) {
          setState(() {
            _loading = false;
            _error = '没有相册访问权限';
          });
        }
        return;
      }
      final albums = await PhotoManager.getAssetPathList(
        type: RequestType.image,
        onlyAll: false,
        // 必须带上排序：不传 filterOption 时底层不会生成 ORDER BY，
        // MediaStore 按主键升序返回，就成了「最旧的排最前」，新图要一直往下翻。
        filterOption: FilterOptionGroup(
          orders: const [
            OrderOption(type: OrderOptionType.createDate, asc: false),
          ],
        ),
      );
      final nonEmpty = <AssetPathEntity>[];
      final counts = <String, int>{};
      for (final album in albums) {
        final count = await album.assetCountAsync;
        counts[album.id] = count;
        if (count > 0) nonEmpty.add(album);
      }
      if (!mounted) return;
      setState(() {
        _albums = nonEmpty;
        _counts
          ..clear()
          ..addAll(counts);
        _album = nonEmpty.isEmpty ? null : nonEmpty.first;
        _loading = false;
      });
      await _loadMore();
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = '$error';
        });
      }
    }
  }

  Future<void> _switchAlbum(AssetPathEntity album) async {
    if (album == _album) return;
    setState(() {
      _album = album;
      _assets.clear();
      _page = 0;
      _hasMore = true;
      _loading = true;
    });
    await _loadMore();
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadMore() async {
    final album = _album;
    if (album == null || _loadingMore || !_hasMore) return;
    _loadingMore = true;
    try {
      final list = await album.getAssetListPaged(page: _page, size: _pageSize);
      if (!mounted) return;
      setState(() {
        if (list.isEmpty) {
          _hasMore = false;
        } else {
          _assets.addAll(list);
          _page += 1;
        }
      });
    } catch (_) {
      if (mounted) setState(() => _hasMore = false);
    } finally {
      _loadingMore = false;
    }
  }

  /// 相册展示名：photo_manager 给「全部」相册的默认名是英文 Recent，改成中文；
/// 没有目录名的 bucket（MediaStore 里 bucket_display_name 为空的）显示为「其他」。
  String _nameOf(AssetPathEntity album) {
    if (album.isAll) return '全部照片';
    final name = album.name.trim();
    return name.isEmpty ? '其他' : name;
  }

  int _indexOf(AssetEntity asset) =>
      _selected.indexWhere((item) => item.id == asset.id);

  void _toggle(AssetEntity asset) {
    final index = _indexOf(asset);
    setState(() {
      if (index >= 0) {
        _selected.removeAt(index);
      } else if (widget.limit == 0 || _selected.length < widget.limit) {
        _selected.add(asset);
      }
    });
  }

  Future<void> _submit() async {
    if (_selected.isEmpty || _submitting) return;
    setState(() => _submitting = true);
    final paths = <String>[];
    for (final asset in _selected) {
      final file = await asset.file;
      if (file != null) paths.add(file.path);
    }
    if (!mounted) return;
    Navigator.of(context).pop(paths);
  }

  Future<void> _showAlbums() async {
    if (_albums.isEmpty) return;
    final picked = await showModalBottomSheet<AssetPathEntity>(
      context: context,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Row(
                  children: [
                    Text(
                      '选择相册',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '共 ${_albums.length} 个',
                      style: TextStyle(fontSize: 12, color: AppColors.muted),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: _albums.length,
                  itemBuilder: (context, index) {
                    final album = _albums[index];
                    final current = album.id == _album?.id;
                    final count = _counts[album.id] ?? 0;
                    return ListTile(
                      dense: true,
                      title: Text(
                        _nameOf(album),
                        style: TextStyle(
                          fontSize: 14,
                          color: AppColors.ink,
                          fontWeight:
                              current ? FontWeight.w700 : FontWeight.w400,
                        ),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '$count',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.muted,
                            ),
                          ),
                          if (current) ...[
                            const SizedBox(width: 6),
                            Icon(
                              Icons.check,
                              size: 18,
                              color: AppColors.accent,
                            ),
                          ],
                        ],
                      ),
                      onTap: () => Navigator.of(sheetContext).pop(album),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
    if (picked != null) await _switchAlbum(picked);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.paper,
      appBar: AppBar(
        backgroundColor: AppColors.paper,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        titleSpacing: 0,
        title: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: _showAlbums,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    _album == null ? '相册' : _nameOf(_album!),
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                ),
                const SizedBox(width: 2),
                Icon(Icons.expand_more, size: 18, color: AppColors.muted),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _selected.isEmpty || _submitting ? null : _submit,
            child: Text(
              _selected.isEmpty ? '添加' : '添加（${_selected.length}）',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: _selected.isEmpty ? AppColors.muted : AppColors.accentDeep,
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            '打不开相册：$_error',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: AppColors.muted),
          ),
        ),
      );
    }
    if (_loading) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    if (_assets.isEmpty) {
      return Center(
        child: Text(
          '这个相册里没有图片',
          style: TextStyle(fontSize: 14, color: AppColors.muted),
        ),
      );
    }
    return GridView.builder(
      controller: _scroll,
      padding: const EdgeInsets.all(8),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 132,
        mainAxisSpacing: 6,
        crossAxisSpacing: 6,
      ),
      itemCount: _assets.length + 1,
      itemBuilder: (context, index) {
        if (index >= _assets.length) {
          return Center(
            child: _hasMore
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(
                    '共 ${_assets.length} 张',
                    style: TextStyle(fontSize: 11, color: AppColors.muted),
                  ),
          );
        }
        final asset = _assets[index];
        final order = _indexOf(asset);
        return _ThumbTile(
          asset: asset,
          order: order >= 0 ? order + 1 : 0,
          onTap: () => _toggle(asset),
        );
      },
    );
  }
}

class _ThumbTile extends StatelessWidget {
  const _ThumbTile({
    required this.asset,
    required this.order,
    required this.onTap,
  });

  final AssetEntity asset;
  final int order;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final selected = order > 0;
    return GestureDetector(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Stack(
          fit: StackFit.expand,
          children: [
            _ThumbImage(asset: asset),
            if (selected)
              Container(
                decoration: BoxDecoration(
                  border: Border.all(color: AppColors.accent, width: 3),
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            Positioned(
              right: 6,
              top: 6,
              child: Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? AppColors.accent : Colors.black26,
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
                child: Text(
                  selected ? '$order' : '',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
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

class _ThumbImage extends StatelessWidget {
  const _ThumbImage({required this.asset});

  final AssetEntity asset;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: asset.thumbnailDataWithSize(const ThumbnailSize.square(300)),
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null) {
          return Container(color: AppColors.accentSoft);
        }
        return Image.memory(
          bytes,
          fit: BoxFit.cover,
          gaplessPlayback: true,
        );
      },
    );
  }
}