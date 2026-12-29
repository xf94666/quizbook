/// 选中的一张待导入图片：逐张决定压缩还是保留原图（B7）。
///
/// 未勾选「原图」时按压缩导入；勾选后保留原始画质与体积。
/// 默认值来自「我的 → 图片导入」的全局设置，但每张可以单独覆盖。
class PickedImage {
  const PickedImage({required this.path, this.original = false});

  final String path;
  final bool original;

  PickedImage copyWith({String? path, bool? original}) => PickedImage(
    path: path ?? this.path,
    original: original ?? this.original,
  );
}