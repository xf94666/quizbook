import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../core/theme/app_theme.dart';
import '../../data/models/picked_image.dart';
import 'photo_preview_page.dart';

/// 相册访问级别（与 photo_manager 的 PermissionState 解耦，方便测试）。
enum PhotoAccess {
  /// 可读取全部照片。
  full,

  /// 仅可读取部分照片（例如 Android 14 / iOS 的「仅选择照片」）。
  limited,

  /// 未授权。
  denied,
}

/// 选图页的数据来源。真机走 [PhotoManagerLibrary]，测试注入假实现。
abstract class PhotoLibrary {
  /// 请求（或读取当前）相册权限。
  Future<PhotoAccess> requestAccess();

  /// 读取当前系统媒体库里的全部图片相册（已按创建时间倒序）。
  Future<List<PickerAlbum>> loadAlbums();

  /// 打开系统应用设置页，让用户补授权限。
  Future<void> openSettings();

  /// 系统文件选择器兜底：直接从任意目录选图，不依赖相册索引。
  Future<List<String>> pickWithSystemFilePicker();
}

/// 一个图片相册；[loadPage] 按页返回图片，避免一次读入几百张。
class PickerAlbum {
  PickerAlbum({
    required this.id,
    required this.name,
    required this.count,
    required this.isAll,
    required this.loadPage,
  });

  final String id;
  final String name;
  final int count;
  final bool isAll;
  final Future<List<PickerAsset>> Function(int page, int size) loadPage;
}

/// 真机实现：读取 Android MediaStore / iOS 相册。
class PhotoManagerLibrary implements PhotoLibrary {
  const PhotoManagerLibrary();

  @override
  Future<PhotoAccess> requestAccess() async {
    final permission = await PhotoManager.requestPermissionExtend();
    if (permission.isAuth) return PhotoAccess.full;
    if (permission.isLimited) return PhotoAccess.limited;
    return PhotoAccess.denied;
  }

  @override
  Future<List<PickerAlbum>> loadAlbums() async {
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
    final result = <PickerAlbum>[];
    for (final album in albums) {
      final count = await album.assetCountAsync;
      if (count <= 0) continue;
      result.add(
        PickerAlbum(
          id: album.id,
          name: album.name,
          count: count,
          isAll: album.isAll,
          loadPage: (page, size) async {
            final list = await album.getAssetListPaged(page: page, size: size);
            return list.map(_toPickerAsset).toList();
          },
        ),
      );
    }
    return result;
  }

  PickerAsset _toPickerAsset(AssetEntity entity) {
    return PickerAsset(
      id: entity.id,
      title: entity.title,
      width: entity.width,
      height: entity.height,
      loadThumbnail: (size) =>
          entity.thumbnailDataWithSize(ThumbnailSize.square(size)),
      loadPreview: (maxSide) =>
          entity.thumbnailDataWithSize(ThumbnailSize(maxSide, maxSide)),
      resolvePath: () async {
        try {
          final file = await entity.file;
          if (file == null || file.path.isEmpty) return null;
          if (!await file.exists()) return null;
          return file.path;
        } catch (_) {
          return null;
        }
      },
    );
  }

  @override
  Future<void> openSettings() => PhotoManager.openSetting();

  @override
  Future<List<String>> pickWithSystemFilePicker() async {
    final picked = await FilePicker.pickFiles(type: FileType.image);
    return picked.map((file) => file.path).whereType<String>().toList();
  }
}

/// 自建相册选图页。
///
/// 系统 Photo Picker 的「影集」只列它预置的几类相册（收藏 / 相机 / 屏幕截图 / 下载），
/// 第三方目录（share、哔哩哔哩、数字电路等）不会出现，所以这里直接读 MediaStore
/// 把全部相册列出来：顶部可切相册，网格多选，右下角标序号。
///
/// 交互对齐微信：
/// - 点缩略图进全屏大图预览（左右滑、缩放，预览里可同步选择/取消）；
/// - 点缩略图右上角的选择圈选中/取消。
///
/// B18：打开/回到前台自动刷新，顶部可手动刷新；相册为空、权限不足或图片取不到
/// 文件时给出明确提示，并始终保留「用系统文件选择器选图」兜底入口。
class PhotoPickerPage extends StatefulWidget {
  const PhotoPickerPage({
    super.key,
    this.limit = 0,
    this.library,
    this.initialOriginal = false,
  });

  /// 最多可选张数，0 表示不限。
  final int limit;

  /// 数据来源；为空时使用真机 [PhotoManagerLibrary]。测试可注入假实现。
  final PhotoLibrary? library;

  /// 每张图默认是否按原图导入（来自全局图片导入设置）；可在单张上覆盖。
  final bool initialOriginal;

  @override
  State<PhotoPickerPage> createState() => _PhotoPickerPageState();
}

class _PhotoPickerPageState extends State<PhotoPickerPage>
    with WidgetsBindingObserver {
  final ScrollController _scroll = ScrollController();
  final List<PickerAsset> _assets = <PickerAsset>[];

  late final PhotoLibrary _library;
  late final PhotoSelection _selection;

  List<PickerAlbum> _albums = const <PickerAlbum>[];
  PickerAlbum? _album;
  PhotoAccess _access = PhotoAccess.full;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  int _page = 0;
  int _generation = 0;
  String? _error;
  bool _submitting = false;
  bool _refreshing = false;
  bool _pickingSystem = false;

  static const int _pageSize = 60;

  @override
  void initState() {
    super.initState();
    _library = widget.library ?? const PhotoManagerLibrary();
    _selection = PhotoSelection(
        limit: widget.limit,
        defaultOriginal: widget.initialOriginal,
      )..addListener(_onSelectionChanged);
    _scroll.addListener(_onScroll);
    WidgetsBinding.instance.addObserver(this);
    _boot();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _selection.removeListener(_onSelectionChanged);
    _selection.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (_submitting || _pickingSystem || _loading || _refreshing) return;
    // 从系统设置 / 文件管理器 / 系统文件选择器回来时刷新一遍：其他应用刚保存到
    // 独立目录（如 Screenshot_70）的截图，往往要等媒体库重新检索后才会出现。
    _refresh();
  }

  void _onSelectionChanged() {
    if (mounted) setState(() {});
  }

  void _onScroll() {
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 400) {
      _loadMore();
    }
  }

  Future<void> _boot() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final access = await _library.requestAccess();
      if (!mounted) return;
      _access = access;
      if (access == PhotoAccess.denied) {
        setState(() {
          _loading = false;
          _error = null;
          _albums = const <PickerAlbum>[];
          _album = null;
          _assets.clear();
        });
        return;
      }
      await _reloadAlbums();
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = '$error';
        });
      }
    }
  }

  /// 重新读取相册列表并加载当前相册第一页；保留原来选中的相册（如果还在）。
  Future<void> _reloadAlbums() async {
    final keepId = _album?.id;
    final loaded = await _library.loadAlbums();
    if (!mounted) return;
    final albums = loaded.where((album) => album.count > 0).toList();
    PickerAlbum? next;
    if (keepId != null) {
      for (final album in albums) {
        if (album.id == keepId) {
          next = album;
          break;
        }
      }
    }
    next ??= albums.isEmpty ? null : albums.first;

    _generation += 1;
    _loadingMore = false;
    setState(() {
      _albums = albums;
      _album = next;
      _assets.clear();
      _page = 0;
      _hasMore = true;
      _loading = false;
      _error = null;
    });
    await _loadMore();
  }

  Future<void> _switchAlbum(PickerAlbum album) async {
    if (album.id == _album?.id) return;
    final generation = ++_generation;
    _loadingMore = false;
    setState(() {
      _album = album;
      _assets.clear();
      _page = 0;
      _hasMore = true;
      _loading = true;
      _error = null;
    });
    await _loadMore();
    if (mounted && generation == _generation) {
      setState(() => _loading = false);
    }
  }

  Future<void> _loadMore() async {
    final album = _album;
    if (album == null || _loadingMore || !_hasMore) return;
    final generation = _generation;
    _loadingMore = true;
    try {
      final list = await album.loadPage(_page, _pageSize);
      if (!mounted || generation != _generation) return;
      setState(() {
        if (list.isEmpty) {
          _hasMore = false;
        } else {
          _assets.addAll(list);
          _page += 1;
          if (list.length < _pageSize) _hasMore = false;
        }
      });
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() => _hasMore = false);
      }
    } finally {
      if (generation == _generation) _loadingMore = false;
    }
  }

  /// 重新扫描当前相册。权限被拒时会重新请求一次（从系统设置回来后生效）。
  Future<void> _refresh({bool fromUser = false}) async {
    if (_refreshing) return;
    if (mounted) setState(() => _refreshing = true);
    try {
      if (_access == PhotoAccess.denied) {
        await _boot();
      } else {
        await _reloadAlbums();
        if (fromUser && mounted) {
          final count = _assets.length;
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text('已刷新相册（当前 $count 张）'),
                action: SnackBarAction(
                  label: '系统选图',
                  onPressed: _pickFromSystemFiles,
                ),
              ),
            );
        }
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = '$error';
        });
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  /// 相册展示名：photo_manager 给「全部」相册的默认名是英文 Recent，改成中文；
  /// 没有目录名的 bucket（MediaStore 里 bucket_display_name 为空的）显示为「其他」。
  String _nameOf(PickerAlbum album) {
    if (album.isAll) return '全部照片';
    final name = album.name.trim();
    return name.isEmpty ? '其他' : name;
  }

  void _toggleSelection(PickerAsset asset) {
    final changed = _selection.toggle(asset);
    if (!changed && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('最多只能选 ${widget.limit} 张')),
        );
    }
  }

  Future<void> _openPreview(int index) async {
    if (_assets.isEmpty) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => PhotoPreviewPage(
          assets: List<PickerAsset>.of(_assets),
          initialIndex: index,
          selection: _selection,
        ),
      ),
    );
  }

  Future<void> _submit() async {
    final selected = _selection.items;
    if (selected.isEmpty || _submitting) return;
    setState(() => _submitting = true);

    final paths = <PickedImage>[];
    var failed = 0;
    for (final asset in selected) {
      String? path;
      try {
        path = await asset.resolvePath();
      } catch (_) {
        path = null;
      }
      if (path != null && path.isNotEmpty) {
        paths.add(
          PickedImage(path: path, original: _selection.isOriginal(asset.id)),
        );
      } else {
        failed += 1;
      }
    }
    if (!mounted) return;

    if (paths.isEmpty) {
      setState(() => _submitting = false);
      final message = failed == 1
          ? '这张图片无法读取（可能尚未被系统索引），请刷新相册或改用系统文件选择器'
          : '所选的 $failed 张图片都无法读取（可能尚未被系统索引），请刷新相册或改用系统文件选择器';
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
      return;
    }

    if (failed > 0) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('有 $failed 张图片无法读取（可能尚未被系统索引），已跳过，仅添加其余 ${paths.length} 张'),
          ),
        );
    }
    Navigator.of(context).pop(paths);
  }

  Future<void> _pickFromSystemFiles() async {
    if (_pickingSystem) return;
    _pickingSystem = true;
    try {
      final paths = await _library.pickWithSystemFilePicker();
      if (!mounted || paths.isEmpty) return;
      var result = paths;
      if (widget.limit > 0 && result.length > widget.limit) {
        result = result.take(widget.limit).toList();
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text('最多只能选 ${widget.limit} 张，已保留前 ${widget.limit} 张')),
          );
      }
      final picked = [
        for (final path in result)
          PickedImage(path: path, original: widget.initialOriginal),
      ];
      Navigator.of(context).pop(picked);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text('系统文件选择器打不开：$error')));
      }
    } finally {
      _pickingSystem = false;
    }
  }

  Future<void> _openSettings() async {
    try {
      await _library.openSettings();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text('打不开系统设置：$error')));
      }
    }
  }

  Future<void> _showAlbums() async {
    if (_albums.isEmpty) return;
    final picked = await showModalBottomSheet<PickerAlbum>(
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
                    return ListTile(
                      key: ValueKey<String>('photo-album-${album.id}'),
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
                            '${album.count}',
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
              Divider(height: 1, color: AppColors.line),
              ListTile(
                key: const Key('photo-albums-system-picker'),
                dense: true,
                leading: Icon(
                  Icons.folder_open_outlined,
                  size: 20,
                  color: AppColors.muted,
                ),
                title: Text(
                  '用系统文件选择器选图',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
                subtitle: Text(
                  '按目录直接找图；刚截的图还没被相册索引（如 Screenshot_70）时可用',
                  style: TextStyle(fontSize: 11, color: AppColors.muted),
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  Future<void>.microtask(_pickFromSystemFiles);
                },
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
        title: Tooltip(
          message: '切换相册',
          child: InkWell(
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
        ),
        actions: [
          IconButton(
            key: const Key('photo-refresh'),
            tooltip: '刷新相册',
            onPressed: _refreshing || _submitting
                ? null
                : () => _refresh(fromUser: true),
            icon: _refreshing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(Icons.refresh, size: 20, color: AppColors.muted),
          ),
          PopupMenuButton<String>(
            key: const Key('photo-more'),
            tooltip: '更多',
            padding: EdgeInsets.zero,
            icon: Icon(Icons.more_vert, size: 20, color: AppColors.muted),
            onSelected: (value) {
              if (value == 'file') {
                _pickFromSystemFiles();
              } else if (value == 'settings') {
                _openSettings();
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem<String>(
                value: 'file',
                child: Row(
                  children: [
                    Icon(Icons.folder_open_outlined, size: 18),
                    SizedBox(width: 8),
                    Text('用系统文件选择器选图'),
                  ],
                ),
              ),
              PopupMenuItem<String>(
                value: 'settings',
                child: Row(
                  children: [
                    Icon(Icons.settings_outlined, size: 18),
                    SizedBox(width: 8),
                    Text('系统设置'),
                  ],
                ),
              ),
            ],
          ),
          TextButton(
            onPressed: _selection.isEmpty || _submitting ? null : _submit,
            child: Text(
              _selection.isEmpty ? '添加' : '添加（${_selection.length}）',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: _selection.isEmpty
                    ? AppColors.muted
                    : AppColors.accentDeep,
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
    if (_access == PhotoAccess.denied) {
      return _NoticeView(
        icon: Icons.no_photography_outlined,
        title: '没有相册访问权限',
        message: '无法读取系统相册里的图片。\n可以到系统设置允许访问照片，或直接用系统文件选择器选图。',
        actions: [
          OutlinedButton.icon(
            key: const Key('photo-open-settings'),
            onPressed: _openSettings,
            icon: const Icon(Icons.settings_outlined, size: 18),
            label: const Text('去设置'),
          ),
          FilledButton.icon(
            key: const Key('photo-empty-file-picker'),
            onPressed: _pickFromSystemFiles,
            icon: const Icon(Icons.folder_open_outlined, size: 18),
            label: const Text('用系统文件选择器选图'),
          ),
        ],
      );
    }
    if (_error != null) {
      return _NoticeView(
        icon: Icons.error_outline,
        title: '打不开相册',
        message: _error!,
        actions: [
          OutlinedButton.icon(
            key: const Key('photo-retry'),
            onPressed: _refreshing ? null : () => _refresh(),
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('重试'),
          ),
          FilledButton.icon(
            key: const Key('photo-empty-file-picker'),
            onPressed: _pickFromSystemFiles,
            icon: const Icon(Icons.folder_open_outlined, size: 18),
            label: const Text('用系统文件选择器选图'),
          ),
        ],
      );
    }
    if (_loading) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    if (_assets.isEmpty) {
      final notice = _NoticeView(
        icon: Icons.photo_library_outlined,
        title: '这个相册里没有图片',
        message: '如果刚在别的应用截了图（例如保存在 Screenshot_70 目录），系统可能还没有收录它。\n'
            '可以重新扫描相册，或直接用系统文件选择器找这个目录。',
        actions: [
          OutlinedButton.icon(
            key: const Key('photo-empty-refresh'),
            onPressed: _refreshing ? null : () => _refresh(fromUser: true),
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('重新扫描'),
          ),
          FilledButton.icon(
            key: const Key('photo-empty-file-picker'),
            onPressed: _pickFromSystemFiles,
            icon: const Icon(Icons.folder_open_outlined, size: 18),
            label: const Text('用系统文件选择器选图'),
          ),
        ],
      );
      if (_access == PhotoAccess.limited) {
        return Column(
          children: [
            _LimitedBanner(onManage: _openSettings),
            Expanded(child: notice),
          ],
        );
      }
      return notice;
    }

    final grid = RefreshIndicator(
      color: AppColors.accent,
      onRefresh: () => _refresh(),
      child: GridView.builder(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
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
          final order = _selection.orderOf(asset.id);
          return _ThumbTile(
            key: ValueKey<String>('photo-tile-${asset.id}'),
            asset: asset,
            order: order,
            original: _selection.isOriginal(asset.id),
            onTap: () => _openPreview(index),
            onToggle: () => _toggleSelection(asset),
            onToggleOriginal: () => _selection.toggleOriginal(asset.id),
          );
        },
      ),
    );

    if (_access == PhotoAccess.limited) {
      return Column(
        children: [
          _LimitedBanner(onManage: _openSettings),
          Expanded(child: grid),
        ],
      );
    }
    return grid;
  }
}

class _LimitedBanner extends StatelessWidget {
  const _LimitedBanner({required this.onManage});

  final VoidCallback onManage;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: AppColors.accentSoft,
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      child: Row(
        children: [
          Icon(Icons.info_outline, size: 16, color: AppColors.accentDeep),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '仅可访问部分照片；看不到的图可去系统设置允许全部照片，或用系统文件选择器选图',
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                color: AppColors.ink2,
              ),
            ),
          ),
          TextButton(
            key: const Key('photo-limited-settings'),
            onPressed: onManage,
            child: Text(
              '去设置',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.accentDeep,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NoticeView extends StatelessWidget {
  const _NoticeView({
    required this.icon,
    required this.title,
    required this.message,
    required this.actions,
  });

  final IconData icon;
  final String title;
  final String message;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 44, color: AppColors.muted),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                height: 1.55,
                color: AppColors.muted,
              ),
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: actions,
            ),
          ],
        ),
      ),
    );
  }
}

class _ThumbTile extends StatelessWidget {
  const _ThumbTile({
    super.key,
    required this.asset,
    required this.order,
    required this.original,
    required this.onTap,
    required this.onToggle,
    required this.onToggleOriginal,
  });

  final PickerAsset asset;
  final int order;
  final bool original;
  final VoidCallback onTap;
  final VoidCallback onToggle;
  final VoidCallback onToggleOriginal;

  @override
  Widget build(BuildContext context) {
    final selected = order > 0;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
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
              left: 0,
              bottom: 0,
              child: Semantics(
                button: true,
                selected: original,
                label: original ? '原图，点按改为压缩' : '压缩，点按改为原图',
                child: GestureDetector(
                  key: ValueKey<String>('photo-original-${asset.id}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: onToggleOriginal,
                  child: Container(
                    margin: const EdgeInsets.only(left: 5, bottom: 5),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: original ? AppColors.accent : Colors.black54,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: original ? Colors.white : Colors.white54,
                        width: 1,
                      ),
                    ),
                    child: Text(
                      original ? '原图' : '压缩',
                      style: const TextStyle(
                        fontSize: 10,
                        height: 1.3,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              right: 0,
              top: 0,
              child: Semantics(
                button: true,
                selected: selected,
                label: selected ? '取消选择第 $order 张' : '选择这张图片',
                child: GestureDetector(
                  key: ValueKey<String>('photo-select-${asset.id}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: onToggle,
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: Align(
                      alignment: Alignment.topRight,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 6, top: 6),
                        child: Container(
                          width: 24,
                          height: 24,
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

class _ThumbImage extends StatefulWidget {
  const _ThumbImage({required this.asset});

  final PickerAsset asset;

  @override
  State<_ThumbImage> createState() => _ThumbImageState();
}

class _ThumbImageState extends State<_ThumbImage> {
  late Future<Uint8List?> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void didUpdateWidget(covariant _ThumbImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 选中的 state 变化会重建整个网格；图片 id 没变就复用原来的 Future，
    // 避免每次点选择圈都重新取一遍缩略图、出现占位闪烁。
    if (oldWidget.asset.id != widget.asset.id) {
      _future = _load();
    }
  }

  Future<Uint8List?> _load() async {
    try {
      return await widget.asset.loadThumbnail(300);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: _future,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null || bytes.isEmpty) {
          return Container(
            color: AppColors.accentSoft,
            alignment: Alignment.center,
            child: Icon(
              Icons.image_outlined,
              size: 22,
              color: AppColors.muted,
            ),
          );
        }
        return Image.memory(
          bytes,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => Container(color: AppColors.accentSoft),
        );
      },
    );
  }
}