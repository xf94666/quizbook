# 拾笺反馈问题：需求分析与实施档案

> 本文件保存 B1–B24、#1–#18/§4 的需求分析、方案和历史实施记录，**不是状态源**；当前状态、优先级和落地分支只看 [docs/feedback-status.md](feedback-status.md)。
> 原始 #1–#18/§4 的逐条根因分析在 [docs/feedback-analysis-20261227.md](feedback-analysis-20261227.md)。以下章节写于当时，部分结论/待办已在后续版本完成或调整，以状态表为准。
## 二、B1 工具栏只显示前 8 个工具

**现象**：底部工具栏在实际屏幕很宽的情况下也只出现 8 个按钮（加粗、斜体、无序列表、任务列表、引用、H、行内代码、链接），其余（时间、删除线、有序列表、表格、**图片**、分割线、代码块）全部收在右侧「…」里。手机、平板都一样。

**根因**（不是宽度不够，是写死的）

- `flutter_app/lib/features/editor/markdown_toolbar.dart:352`：`final top = tools.take(8).toList();` —— 无论屏幕多宽，只取前 8 个进工具栏。
- 同文件 `:223`、`:331` 的提示文案「前 8 个显示在工具栏，其余收在这里」就是这个规则的说明。
- 按钮本身是 `ListView(scrollDirection: Axis.horizontal)`（`:365-381`），**横向滚动能力本来就有**，只是内容被 `take(8)` 截断了，滚动等于没用。
- 顺带影响：`defaultOrder` 里「图片」排第 13 位，所以用户根本看不到图片按钮，只能从「…」里点 —— 这也是"工具栏只有一部分"的直接体感来源。

**方案**

1. 去掉 `take(8)`，`top` 改为全部工具（按用户自定义顺序），全部进横向 `ListView`：
   - 宽屏（平板/桌面）一次全部显示，不出现滚动条；
   - 窄屏（手机竖屏 15 × 38dp ≈ 570dp > 411dp）横向滑动即可看到并点到最后一个。
2. 让"能滑"变得可发现：给 ListView 配 `ScrollController` + `Scrollbar(thumbVisibility: true, thickness: 2)`，或者在两端加渐隐遮罩；Windows 桌面横向滚动不友好，需要在 `ScrollConfiguration` 里把 `PointerDeviceKind.mouse` 加进 `dragDevices`，否则鼠标拖不动。
3. 「…」按钮保留（它同时是「全部工具面板」和「调整顺序」的入口），但文案从「前 8 个显示在工具栏」改成「工具栏可左右滑动，点这里调整顺序」，避免继续误导。
4. 测试：`markdown_toolbar` 加 widget 用例——宽屏（≥900）断言 15 个图标全部 laid out 且无滚动；窄屏（400）断言 `maxScrollExtent > 0` 且能滚到最后一个、点击生效。

**风险**：低。只改工具栏布局；`settings.toolbarOrder` 自定义顺序逻辑不变。

**实施记录（2026-12-28，8.4.1）**

- 改动：`markdown_toolbar.dart` 删除 `final top = tools.take(8).toList();`，`ListView` 直接遍历全部工具；两处提示文案改为「工具栏可左右滑动查看全部工具（点这里也能调整顺序）」。方案里的 Scrollbar 渐隐遮罩**没做**——15 个按钮在平板上一次就能显示完，加滚动条反而多余，手机上滑动本来可用。
- 验收（平板 Xiaomi Pad / Android 14 / 2880×1800 横屏）：激活正文块后底部工具栏一次出现 15 个按钮（B I 列表 任务 引用 H 代码 链接 时间 删除线 有序列表 表格 **图片** 分割线 代码块），全部可直接点击；点「图片」按钮能正常弹出选图器。证据截图：`fix1_toolbar.png`、`fix1_toolbar_active.png`。

## 三、B2 选图时只能看到部分相册

**现象**：手机系统相册里有 5 个相册，在拾笺里点「图片」选图时只看到 3 个（或只有「最近/图片/下载」几个入口），选不到其余相册；整个过程也没有弹任何权限请求。

**根因（两个事实叠在一起）**

1. **打开的不是系统相册，而是系统「文件」选择器。**
   `entry_editor_page.dart:561` 用的是 `FilePicker.pickFiles(type: FileType.image)`。`file_picker` 在 Android 上的实现是 `ACTION_GET_CONTENT` + MIME `image/*`，弹出的是 DocumentsUI（系统文件选择器）：它按"最近 / 图片 / 下载 / 内部存储"组织，本质是**目录/文件列表**，不是相册聚合视图。只有被 MediaStore 索引到、且在当前用户可见范围内的目录才会出现在"图片"里，所以 5 个相册里只冒出 3 个是典型表现（云端相册、某个 App 自己维护的相册、SD 卡里的目录经常不出现，要一层层点进目录才找得到）。
2. **不弹权限是设计行为，不是权限失效。**
   SAF（`ACTION_GET_CONTENT`）是"用户自己选 = 授权"，返回一个 `content://` URI 并带临时读权限，因此**不需要** `READ_MEDIA_IMAGES` / `READ_EXTERNAL_STORAGE`。项目 `AndroidManifest.xml` 里也确实只有 `INTERNET`、`REQUEST_INSTALL_PACKAGES`、`WRITE_EXTERNAL_STORAGE(maxSdkVersion=28)`、`ACCESS_NETWORK_STATE`、`CHANGE_WIFI_MULTICAST_STATE`，没有相册权限。所以"没向我要权限"和"相册显示不全"其实是同一件事的两面：我们用的是零权限的文件选择器，它天然不按相册聚合。

**方案（按推荐顺序）**

1. **换成系统 Photo Picker（推荐，零权限、能切相册）**
   Android 13+ 的原生照片选择器（`ActivityResultContracts.PickVisualMedia`）界面就是照片网格 + 顶部相册下拉，展示系统媒体库聚合的**全部相册**，同样不需要任何权限；Android 12 及以下自动回退到 `ACTION_GET_CONTENT`。
   Flutter 侧最省事的接法是官方 `image_picker`（`pickMultiImage()` 内部就走 PickVisualMedia），只替换 `_pickImage()` 里的取图调用，拿到 `XFile.path` 后仍然走现有 `files.importPaths()`，`shijian-file://` 引用与存储逻辑一行不用改。
2. **要做到和系统相册 100% 一致（含云端、第三方目录）**
   用 `photo_manager` 读取 `getAssetPathList()` 拿到全部相册，自绘相册选择页（列表 → 网格 → 多选）。这条需要运行时权限：Android 13+ `READ_MEDIA_IMAGES`，Android 12 及以下 `READ_EXTERNAL_STORAGE`，Android 14 还要处理"仅选择部分照片"（`READ_MEDIA_VISUAL_USER_SELECTED`）。这才会出现用户期待的那个"索要权限"的弹窗。
3. **折中**：默认走方案 1（零权限、够用），在选图面板上加一个「浏览全部相册」入口走方案 2，权限被拒时回退到方案 1。

**风险 / 注意**

- Photo Picker 单次多选有系统上限（Android 约 100 张），当前 `importPaths` 是循环批量导入，够用；但导入大量原图时要注意耗时提示。
- Android 11 及以下没有 Photo Picker，仍会回退成文件选择器，体验与现在相同。
- 方案 2 要处理"用户只授权了部分照片"的情况：`getAssetPathList` 只返回被授权部分，需在 UI 上说明，并提供"重新选择照片"。
- 无论哪个方案，导入后都是把原图拷进应用私有目录（`getApplicationSupportDirectory()/library`），后续读取不需要权限。

**实施记录（2026-12-28，8.4.1）**

- 改动：`entry_editor_page.dart` 的 `_pickImage()` 在 Android 上改走 `ImagePicker().pickMultiImage()`（Android 13+ 即系统 Photo Picker），其他平台保留 `FilePicker.pickFiles`；删除不再使用的 `_imageAlt()`；插入片段按序号生成 alt（`![图片 1]`、`![图片 2]`…，单张仍是 `![图片]`），顺带让导入顺序在正文里可见（B6 的一半）。新增依赖 `image_picker: ^1.2.4`。
- 验收（同一台平板）：点「图片」→ 打开的是系统 Photo Picker（`com.android.providers.media.photopicker.PhotoPickerGetContentActivity`，顶部有「照片 / 影集」两个 tab，提示「此应用只能访问您选择的照片」）→ 多选 2 张后按钮显示「添加（2 项）」→ 添加后正文得到 `![图片 1]`、`![图片 2]` 两段，详情页两张图都正常渲染。证据截图：`fix2_picker.png`、`fix2_selected.png`、`fix2_inserted.png`、`fix2_source.png`、`b4_detail_after2.png`、`b4_detail_scrolled.png`。
- 未取证：「影集」tab 用 adb 点击 3 次都没切过去（坐标换算问题），所以**没有截到相册聚合视图本身**；目前「能看到全部相册」的证据是 Photo Picker 自带的相册 tab 存在 + 多选导入成功。等用户手动点一下「影集」确认即可闭环。
- 已知回退场景：Android 12 及以下没有 Photo Picker，`image_picker` 会回退到 `ACTION_GET_CONTENT`，体验与改动前一致。

**第二次修正（2026-12-28，8.4.2）：Photo Picker 的「影集」并不等于系统相册**

8.4.1 装到平板后，用户打开小米相册「相册」页看到 5 个相册（`share` 10、`数字电路` 1、`下载` 2、`哔哩哔哩` 1、`其他相册`），而拾笺里 Photo Picker 的「影集」只有 `收藏 / 相机 / 屏幕截图 / 下载内容` 4 个，**两边名字几乎对不上**。

- **实测数据**：`adb shell content query --uri content://media/external/images/media --projection bucket_display_name` 共 515 张图、14 类 bucket：`MiShare` 38、`image` 33、`screenshot` 27、`Screenshots` 21、`share` 10、`Camera` 6、`Download` 2、`数字电路`/`bili`/`DeepSeek`/`obsidian`/`ShijianTest` 各 1，另有 371 张 `bucket_display_name` 为空。
- **根因**：Android 14 起 Photo Picker 的「影集」只列 MediaProvider 预置的几类系统相册（收藏 / 相机 / 屏幕截图 / 下载），**第三方目录一律不展示**，也不允许定制。所以「换 Photo Picker」只能解决"有相册视图"，解决不了"看到我的全部相册"——上一版验收判据错了：只验了"有影集 tab、能多选"，没拿系统相册逐个对数。
- **改法（与微信/QQ/小红书等国产 App 一致）**：新增 `photo_manager`，自建选图页 `flutter_app/lib/features/editor/photo_picker_page.dart`：
  - 读 MediaStore 拿全部相册（`getAssetPathList(onlyAll: false)`，过滤空相册），顶部标题点开可切换，列表显示相册名 + 张数；
  - 网格多选，选中右下角标 1/2/3 序号，右上角「添加（N）」；
  - 首次请求 `READ_MEDIA_IMAGES`（Android 13+）/ `READ_EXTERNAL_STORAGE`（≤12）/ `READ_MEDIA_VISUAL_USER_SELECTED`（14 部分授权）；**权限被拒回退系统 Photo Picker**，不影响插图；
  - 相册名为空（`bucket_display_name` 为空的那 371 张）显示「其他」，全部相册显示「全部照片」。
- **验收（平板，Release 包）**：点「图片」→ 弹「是否允许拾笺访问照片和视频」→ 允许访问全部 → 打开自建选图页；点标题 →「共 24 个」相册，含 `全部照片 515 / Screenshots 21 / MiShare 38 / ShijianTest 1 / 其他 371 / 数字电路 1 / image 4 / share / Camera / Download / bili / DeepSeek / obsidian`；多选 2 张序号显示 1、2，添加后正文插入、详情页两张图都渲染。证据截图：`perm_dialog2.png`、`albums_final_small.jpg`、`picker_all_small.jpg`、`multi_selected.png`、`detail_two_small.jpg`。
- **仍未做**：图片压缩/原图选择（B5）、导入前的排序确认面板（B6 的完整版，目前只有正文里的 `图片 N` 序号）。

## 四、B3 详情页和编辑页同一份内容看起来不一样

**现象**：同一条条目，进入编辑页（即时渲染态）看到的样子，和详情页（编辑前的预览页）不一样：列表缩进/间距、任务勾选框大小、段落换行位置、空行数量都有差别，感觉像两份不同的排版。

**是不是"应该一样"**：产品预期应该尽量一致，但当前架构下**不可能天然一致**——详情页是"整篇 Markdown 一次渲染"，编辑页是"把正文切成块、每块单独渲染"。两者的输入粒度不同，样式参数也不同。

**根因（逐条，带位置）**

1. **渲染粒度不同**：详情页 `entry_detail_page.dart:447-452` 用 `MarkdownView(data: entry.body)` 整篇渲染；编辑页 `live_markdown_editor.dart:547-591` 用 `splitMarkdownBlocks()` 逐块渲染 `MarkdownView(data: block.raw, compact: true)`。
2. **块切分把列表拆散**：`markdown_blocks.dart:130-144` 里**每一个** `- item` / `- [ ] item` / `1. item` 行都单独成一个块。整篇渲染时连续的 `- a / - b / - c` 是一个 `<ul>`，共享缩进与项目符号；逐块渲染时变成 3 个"只有一个元素的列表"，各自带 `listIndent: 22`，再加上编辑器自己的块间距，看起来就是"间距忽大忽小、缩进对不齐"。嵌套列表（`  - x`）单独成块后连父级上下文都没有，层级直接丢失。
3. **块间距规则不同**：`markdown_view.dart:125` `blockSpacing: compact ? 0 : 12`；编辑器又在 `live_markdown_editor.dart:594-599` 按块类型补 `10 / 4 / 0` 的 `Padding`。详情页是同一种间距，编辑页是两套间距叠加。
4. **任务勾选框尺寸不同**：编辑页是自绘 `Checkbox`（`SizedBox(24×24)` + `Transform.scale(0.86)` + 4dp 间距，`live_markdown_editor.dart:519-559`）；详情页走 `checkboxBuilder` 的 `Checkbox`（`markdown_view.dart:45-53` + `_TaskCheckbox`），两者宽高与基线不同，所以整行文字的起始位置不一样。
5. **编辑辅助块只在编辑页存在**：标记-only 的块在编辑页会直接显示 `#`、`-` 等标记（`live_markdown_editor.dart:560-574`），空块有 28 的最小高度占位（`:575-580`）；详情页没有任何这类块，空行就是空行。
6. **可用宽度不同**：编辑页有块内 padding 与列表缩进，详情页是整篇统一 padding，同一句话的换行位置自然不同。
7. **标题重复**：详情页页头用 `entry.title` 渲染大标题，正文里若还写了 `# xxx` 会再渲染一次 h1；编辑页标题是输入框，正文 h1 是 25px 渲染。同一份"标题 + 正文"在两边结构上就不对等。

**方案（分三档，建议先做 1）**

一档·低成本对齐（不改架构，改样式与切分规则）：

- `compact` 只保留"块间距/内边距"语义，字号、行高、列表缩进、项目符号、任务框尺寸全部与详情页共用同一套值；
- 列表切分改成"同类型连续行合成一块"（`- a\n- b\n- c` 一块；带缩进的子项跟着父项一块），任务列表同理，使逐块渲染的结构与整篇渲染一致；
- 编辑器去掉额外的 `10/4/0` padding，间距统一交给 `blockSpacing`；
- 任务勾选框抽成一个共享组件（`TaskCheckbox`），编辑页与详情页同尺寸同基线；
- 编辑辅助（标记显示、空块占位）保留，但只在"活动块附近"或"空文档"时出现，减少与详情页的观感差异。

二档·中间层收敛：

- 抽 `MarkdownTheme` 常量表（字号/行高/间距/缩进/符号/任务框），详情页与编辑器都读它；
- 加"同一份 Markdown 两处渲染对比"的测试：固定样例（标题 + 多行列表 + 嵌套列表 + 任务 + 引用 + 表格 + 图片 + 长段落），断言两处的行数/块高/关键 widget 尺寸一致（或用 golden）。

三档·彻底一致（改动大，需单独立项）：

- 让详情页复用编辑器的"渲染块"组件（只读模式），两边同一个渲染器 → 天然一致；代价是详情页失去整篇 Markdown 的跨块能力（如跨段落引用、整篇表格/列表合并解析）。
- 或者反过来，走 #6 的方案 C：整篇只有一个可编辑控件，用 `buildTextSpan` 做行内样式（Typora / Obsidian Live Preview 路线）。这条能同时解决 #6 光标、#7 跨块选择、B3 不一致，但回归风险最大。

**风险**：一档改动集中在样式常量与块切分，会影响所有已有条目的显示，需要真机逐屏回归（列表、嵌套列表、任务、引用、表格、图片）；块切分规则变更还会影响 `toggleTaskAtIndex`（按块序数定位任务项）与 `nextBlockPrefix`，必须同步补测试。

## 五、B4 图片之间多个换行被吞

**现象**：插入图片后，在两张图片之间打 2–3 个空行，保存后进详情页看，空行没了，两张图只隔一点点；编辑页里看到的间距和详情页也不一样。

**根因（三层）**

1. **Markdown 语义本身会折叠连续空行**。CommonMark 规定段落之间无论几个空行都只算一个分隔，`flutter_markdown_plus` 按此解析。所以正文里写 3 个空行，整篇渲染（详情页 `entry_detail_page.dart:447-452` 的 `MarkdownView(entry.body)`）只产生一次段落间距，多出来的空行被丢弃。
2. **两个页面对空行的处理方式不同**，所以观感更乱：
   - 编辑页把空行当成独立块保留下来（`markdown_blocks.dart:70-75`），渲染成固定 `28px` 高的占位（`live_markdown_editor.dart:575-580`，`_minBlockHeight = 28`）—— 3 个空行 ≈ 84px；
   - 详情页同样 3 个空行只给一次 `blockSpacing`（12px）；
   - 于是同一份内容，编辑页里"间隔很大"，详情页里"贴在一起"。
3. **图片块的间距没有单独规则**。单张独立成行的图片会识别成 `image` 块（`markdown_blocks.dart:56`），但它的上下间距仍走通用段落间距，没有"图片之间至少留多少"的兜底。

**方案**

- **短期（推荐，改动小）**：渲染前统一规范空行——正文里连续空行超过 1 个时折叠为 1 个；同时给"图片块与图片块之间"一个固定最小间距（如 16），两个页面用同一个值。这样至少不会出现"编辑页 84px、详情页 12px"的割裂，也不会出现两张图贴死。
- **中期（精确保留）**：如果确实需要"打几个空行就留几个空行"，只能在块渲染模型里做——空块高度 = 行高 × 空行数，详情页也必须用同一套块渲染（和 §B3 三档是同一件事），因为整篇 Markdown 渲染天生做不到。
- **不建议**：往正文里写 `<br>`、`&nbsp;` 去骗渲染器。会污染 Markdown 原文，导出/搜索/同步都会带脏字符。

**风险**：折叠空行属于"显示规范化"，不会改用户正文；但要和 §B3 的间距 token 一起改，否则又是一处不一致。

**实施记录（2026-12-28，8.4.1）**

实测时发现了比"空行被吞"更严重的一层：**相邻两行图片里，第二张根本不显示**。原因在渲染层——Markdown 的图片是行内元素，连续两行 `![](…)` 属于**同一个段落**，两张图被排到同一行，第二张直接排到可视宽度之外；实测一张图时尺寸也被行内布局压扁。8.4.1 做了两件事：

1. `markdown_view.dart` 新增 `separateImageLines()`：渲染前把相邻的独立图片行之间补一个空行（跳过围栏代码块，不改用户正文），保证每张图各自成为一个段落。同时新增 widget 用例覆盖「相邻两行图片各自成块」与三组 `separateImageLines` 边界用例。
2. `markdown_view.dart` 把独立成行的图片改成**块级渲染**（`_blockImage`）：宽度撑满可用宽度、按原图比例自适应高度、圆角裁剪；非图片内容仍走原来的整篇 `MarkdownBody`，所以段落/列表/表格的视觉没有变。`entry_editor_page.dart` 插入多图时也改成用空行（`\n\n`）分隔。

- 验收（平板）：一条含两张相邻图片的条目，详情页两张图都完整显示、宽度一致、比例正确，滚动可见第二张。证据截图：`b4_detail_after2.png`（第一张 + 第二张开头）、`b4_detail_scrolled.png`（第二张完整）。
- **仍未做**：空行「数量」的保真（打 3 个空行仍只按一次段落间距显示）。这条和 §B3 三档属于同一件事，需要详情页整体换成块渲染 + 统一间距 token，没在本轮动。

## 六、B5 图片压缩 / 原图，默认压缩

**现状**：`entry_editor_page.dart:558-589` 的 `_pickImage()` 选完图直接 `files.importPaths(paths)`，`files_controller.dart:45-76` 逐个 `FileStore.copyIn()`（`file_store.dart:35-47`）——**字节级原样复制**，没有任何压缩。手机相册一张 4000×3000 的照片往往 4–8 MB，直接进库，占空间也拖慢渲染。

**方案**

1. **处理层**：新增 `lib/data/storage/image_processor.dart`，在 `importPaths` 落盘前处理图片（扩展名 `.jpg/.jpeg/.png/.webp` 才处理，其余原样）：
   - 压缩档：长边限制 1600–2048 px，保持宽高比，重编码 JPEG 质量 80（带透明通道的转 WebP 或保留 PNG）；
   - 原图档：直接复制，不做任何解码。
   - Android 建议用 `flutter_image_compress`（原生 `BitmapFactory.inSampleSize` 降采样，内存稳）；Windows 用 `image` 包做缩放（桌面导入量小，性能可接受）。两端行为要一致（同一长边阈值、同一质量）。
2. **设置项**：`SettingsController` 增加 `imageImportQuality`（`compress` / `original`，默认 `compress`），入口放在「我的 → 通用（或存储）」；导入时按当前设置执行，**不每次弹窗**。
3. **可见性**：导入完成的提示里写清楚「已按压缩导入 5 张（长边 1600，约 320 KB/张）」，让用户知道刚才发生了什么；详情页/资料列表显示文件大小时自然就是压缩后的值。
4. **顺带**：压缩后的 `LibraryFile.size` 用实际落盘字节数；如果以后要"保留原图备份"，再加一个"原图另存"开关（默认关，省空间）。

**风险**：HEIC/HEIF 解码在部分平台缺支持（建议先在选图后判断扩展名，无法解码就退回原图并提示）；压缩会改变画质，用户如果要拍文档/看细节必须能切到"原图"，所以设置项要显眼、可随时切换；已有条目里的历史图片不回溯压缩（避免动用户数据），只对之后导入的生效。

## 七、B6 批量导入图片的顺序不可见

**现状**：`FilePicker.pickFiles` 返回的列表顺序由系统选择器决定（不同 ROM 可能是"点击顺序"或"文件名顺序"，用户无法预期）；`importPaths` 是 `for` 循环，**保序**；`_pickImage` 也是按返回顺序拼 `![](shijian-file://id)` 并一次性插入（`entry_editor_page.dart:578-582`）。也就是说顺序其实一直存在，问题是**界面上完全看不到**——用户选完 5 张，不知道哪张是第 1 张，插入后也只能靠图片内容自己认。

**方案**

1. **导入确认面板（推荐）**：选完图后先弹一个可排序的确认页——缩略图网格，每张左上角标序号 `1/2/3…`，支持拖动改顺序、单张删除，底部「按此顺序插入 N 张」。用户确认后再走 `importPaths` 并插入正文。这样"顺序"从系统的不确定行为变成用户自己排的确定顺序。
2. **轻量版（不做拖动）**：同一个面板只做"预览 + 序号 + 删除单张"，顺序即系统返回顺序，面板上明确写「按系统返回顺序插入，可拖动调整」。工作量减半，仍能看到顺序。
3. **编辑态序号（可选补充）**：图片块在编辑页渲染时右上角浮一个小序号徽标（纯 UI 装饰，不写进 Markdown），方便导入后核对顺序。详情页不显示。

**风险**：缩略图网格要读原图解码，5–20 张大图会卡；确认面板里的预览应读降采样后的缩略图（`Image.file(cacheWidth: 200)`），不要直接加载原图。与 §B5 的压缩管线共用同一套降采样工具即可。

## 八、待修项按 P0 / P1 / P2 分批

沿用之前 P0/P1/P2 的口径：**P0 = 影响每天用、改动小、当天能做完并验证**；**P1 = 明确要做、有方案但要一两天**；**P2 = 改动大或前提不具备，需要单独立项**。

### P0（建议下一批就做，合计约 1–1.5 天）

| 项 | 为什么算 P0 | 改动面 | 验收 |
| --- | --- | --- | --- |
| B1 工具栏只显示 8 个 | 每次写东西都看见，改一行 `take(8)` 就能好 | `markdown_toolbar.dart` 一处 + 文案 + 滚动配置 | 平板全显示；手机可滑到最后一个并点中 |
| B2 相册只出现一部分 | 选图是高频操作，"找不到相册"直接影响能不能插图 | `_pickImage()` 换成 Photo Picker（`image_picker`） | 真机上能看到全部相册并多选导入 |
| B4 图片间空行被吞 | 影响"插图排版"这件刚需，且和 B3 一起改最省事 | 空行折叠 + 图片块最小间距（两页共用） | 图与图之间不再贴死，两页间距一致 |

> **2026-12-28 进展**：B1 ✅、B2 ✅、B4 的「相邻图片互相挤掉」🚧→已修（空行数量保真仍未做），随 8.4.1 交付。剩余 P0 已清零。

### P1（做完 P0 接着做，合计约 3–4 天）

| 项 | 说明 | 依赖 |
| --- | --- | --- |
| B5 图片压缩 / 原图 | 新增处理管线 + 设置项，默认压缩 | 和 B6 共用缩略图/降采样工具 |
| B6 批量导入顺序 | 导入确认面板（序号 + 拖动排序） | 依赖 B5 的缩略图工具 |
| B3 详情页/编辑页渲染一致（一档） | 统一样式 token、列表合并成块、共享任务框 | B4 的空行规则一起定 |
| #7 跨块选择与「移动到…」 | 手机上把一段内容挪到别处，目前只能在同一块内 | 需要跨块选区模型，工作量大但价值高 |
| #13 `ACTION_PROCESS_TEXT` + 剪贴板导入 | 从飞书/公众号里"选中就存进来" | 系统分享已通，补 intent-filter 即可 |

### P2（需要单独立项，别混在小修里）

| 项 | 为什么放到 P2 |
| --- | --- |
| #18 局域网配对记忆 / 手动 IP / 发现改造 | 要改配对协议和安全模型，必须两台设备同时在场验证；单设备改完没法验收 |
| §4 正文内引用（替代关联资料） | 新语法 + 渲染 + 点击跳转 + 旧数据迁移，改动面比前面所有项加起来都大 |
| B3 三档（详情页复用块渲染 / 整篇可编辑） | 属于架构级重写，能同时解决 B4、#6 光标、#7 跨块，但回归风险最高 |
| #8 飞书 webhook / #15 学习工作分区 | 需求还不明确（#15 用户自己也说"分类够用"），等明确诉求再做 |
| #4 页面逻辑改进 | 缺具体现象，需要用户补充"哪个页面、什么操作、期望什么" |

### 一句话优先级

先 B1（几分钟）→ B2（半天）→ B4（半天，和 B3 一档一起改间距）→ B5/B6（压缩与顺序，一起做省一次重构）→ B3 剩余部分 → 最后才是 #18 与 §4。

## 九、剩余项可改性分析（2026-12-28 晚，8.4.2 之后）

8.4.2（B1 + B2）已发布并真机验收，P0 清零。下面是剩下所有项「现在能不能改」的结论，分三档：**A 现在就能改并验收**、**B 能改但建议单独一轮**、**C 现在不具备条件**。

### A 档：现在就能改，且能当天验收

| 项 | 为什么现在能改 | 改动面 | 怎么验收 |
| --- | --- | --- | --- |
| **B5** 图片压缩 / 原图，默认压缩 | 纯本地逻辑，不依赖任何外部条件；导入链路已确认（`_pickImage()` → `files.importPaths()` → `FileStore.copyIn()` 字节级原样复制） | 新增 `data/storage/image_processor.dart`；`FilesController.importPaths()` 落盘前处理并把 `size` 改成实际落盘字节；`SettingsController` 加 `imageImportQuality`；`me_page.dart`「数据」组加入口；导入完成提示带压缩信息 | 平板导入一张 4–8 MB 的原图 → 我的/资料列表看大小是否降到几百 KB；切「原图」再导一张 → 大小不变；详情页图片正常显示 |
| **B6** 批量导入顺序可见 / 可调 | 顺序本来就保序（`importPaths` 是 for 循环），缺的只是「让用户看见并确认」；B5 的缩略图工具可共用 | 新增导入确认页：缩略图 + 序号 + 拖动排序 + 单张删除，确认后再插入；`entry_editor_page._pickImage()` 在导入前插入这一步 | 平板一次选 5 张 → 面板序号 1–5 可见 → 拖第 5 张到第 1 位 → 插入后正文顺序与面板一致 |
| **#13** 外部选中文字导入 | 系统分享已通（PR #47），补 intent-filter + 一个落地页即可；不涉及协议变更 | `AndroidManifest.xml` 加 `ACTION_PROCESS_TEXT` / `ACTION_SEND(text/plain)`；原生侧取 `EXTRA_PROCESS_TEXT` → MethodChannel → 新建条目草稿；再加「从剪贴板新建」入口 | 平板在别的 App 选中一段文字 → 系统菜单出现「拾笺」→ 点开进入新建条目且正文已填充 |
| **#18** 局域网配对记忆 + 发现改造 | **本轮条件变了**：用户平板与电脑在同一局域网，电脑也装了 Windows 版拾笺，双设备同时在场，可以做真实验收 | ① 配对记忆：`paired_peers` 持久表（peerId/name/lastHost/port/sharedSecret），配对码改设备级持久，二次 `/connect` 带 HMAC 自动建会话不弹确认；② 发现改「扫描请求→单播应答」+ 多网卡广播 + 手动 IP 兜底；③ Android 加 `MulticastLock` | 平板与电脑同时开「附近设备」→ 首次配对 → 关页面重开 → 直接连上不弹确认；平板能否列出电脑（当前反过来只能电脑发现平板）；手动 IP 兜底可用 |

这四项互不冲突，但按主题拆成三个分支推进：**B5+B6 一起**（同属图片导入链路）、**#13 单独**、**#18 单独**。

### B 档：能改，但建议单独一轮，不要和小修混在一起

| 项 | 为什么放 B 档 | 大概量级 |
| --- | --- | --- |
| **B3 一档** 详情页/编辑页渲染一致 | 要动 `splitMarkdownBlocks()` 的切分规则（同类型连续列表行合并成块），会连带影响 `toggleTaskAtIndex` 的任务序号定位和 `nextBlockPrefix`，还要统一样式 token；改完所有已有条目的显示都会变，必须逐屏回归列表/嵌套列表/任务/引用/表格/图片 | 半天到一天，加一轮全量回归 |
| **#7** 跨块选择与「移动到…」 | 需要跨块选区模型（当前每块是独立可编辑控件），是本项目编辑器架构里最大的一块骨头 | 两天以上，且与 B3 三档方案耦合 |
| **B4 剩余**（空行数量保真） | 整篇 Markdown 渲染天生折叠连续空行，只能靠「详情页也换成块渲染」，也就是 B3 三档的前置工作 | 跟着 B3 走，不单独做 |

### C 档：现在不做

| 项 | 原因 |
| --- | --- |
| §4 正文内引用 | 新语法 + 渲染 + 跳转 + 旧数据迁移，改动面比 A+B 档加起来还大，必须单独立项 |
| B3 三档（详情页复用块渲染 / 整篇可编辑） | 架构级重写，回归风险最高 |
| #8 飞书 webhook、#15 学习/工作分区 | 需求本身还没定；#15 用户自己说「分类够用」 |
| #4 页面逻辑改进 | 缺具体现象，等补充「哪个页面、什么操作、期望什么」 |

### 落地顺序建议

A 档四项 →（B5+B6 一个分支 → #13 一个分支 → #18 一个分支）→ 合并成一个 8.5.0 发版；B 档的 B3 一档单独一轮；C 档等用户明确诉求。

## 十、8.5.0 实施记录（A 档四项）

分支 `feat/image-import-order`，从 `origin/main`（`5263225`）切出。版本号 8.5.0+80500。

### B5 图片压缩 / 原图

- 新增 `lib/data/storage/image_processor.dart`：
  - 只处理 `jpg/jpeg/png/webp/bmp`；
  - 原图 ≤ 200 KB 不动（再压没意义）；
  - 长边 > 1600 才等比缩放（`Interpolation.average`）；
  - 有 alpha 且 PNG 能压小 → 保留 PNG；PNG 压不动 → 铺白底转 JPEG 80，保证「默认压缩」真的压得下来；
  - 压完比原图大就放弃，保留原图；
  - 解码/缩放/编码跑在 `compute` 里，不卡 UI。
- `FilesController.importPaths()` 加 `imageQuality` 参数：压缩档先过 `ImageProcessor`，落盘后清理临时文件；`LibraryFile.size` 改成**实际落盘字节数**（原来是源文件大小）。
- `SettingsController.imageImportQuality`（`image_import_quality.v1`，默认 `compress`）；入口在 `我的 → 数据 → 图片导入`，弹窗里写明两档的具体参数。
- 导入完成 SnackBar 显示「已按压缩导入 N 张（长边 1600，X MB → Y KB，省了 Z）」。
- 历史图片不回溯压缩，只对之后导入的生效。
- 单测 `test/image_processor_test.dart`：扩展名判定、大图压缩后长边 ≤1600 且体积变小、小图不压、非图片不处理、透明大图也能压小（5 项）。

### B6 导入前顺序确认

- 新增 `lib/features/editor/image_import_page.dart`：
  - 列表每行＝序号徽标 + 缩略图（`cacheWidth: 160`）+ 文件名 + 大小 + 删除；
  - 长按拖动把手改顺序（`ReorderableListView` 的 `onReorderItem`）；
  - 底部「按此顺序插入 N 张」，取消返回 null、删空自动返回。
- `entry_editor_page._pickImage()`：选到 >1 张时先 push 这个页，确认后才 `importPaths`；单张不打断。
- 正文仍按顺序插入 `![图片 1]`、`![图片 2]`…（8.4.1 已有）。

### #13 外部选中文字导入

- `AndroidManifest.xml` 给 `MainActivity` 加 `ACTION_PROCESS_TEXT` + `text/plain` 的 intent-filter，别的应用选中文字后系统菜单里会出现「拾笺」。
- `MainActivity`：
  - 新增 `handleProcessText()`，把 `EXTRA_PROCESS_TEXT` 落成 `filesDir/shared/…_selected.txt`（与待导入目录是同一处）；
  - 新增 `deliverShared()` + `pendingSharedPaths` + `consumePending` 方法：冷启动时 Dart 还没接线，先把路径攒着等它来取，不再丢内容（`ACTION_SEND` 一并受益）。
- Dart 侧 `main.dart`：全局 `rootScaffoldMessengerKey` / `rootNavigatorKey`；收到 `incoming` 或启动时 `consumePending` 有内容 → 刷新待导入并弹「已存入待导入（共 N 项）· 去看看」。
- 待导入页加「从剪贴板导入」按钮（`Clipboard.kTextPlain` → `inbox.addBytes`）。

### #18 局域网配对记忆与发现

- 新增 `lib/features/nearby/paired_peer_store.dart`：`PairedPeer{id,name,secret,pairedAt}` + `PairedPeerStore`（`lan_paired_peers.v1`、`lan_pairing_code.v1`）；抽象出 `PairingStorage`，测试用内存实现。
- **配对码变成设备级持久**：第一次生成后一直用同一个，不再每次打开发布新码。
- `/connect` 协议扩展：
  - 带 `nonce + signature`（HMAC-SHA256(secret, `"$fromId:$nonce"`)）且本地存有该设备 secret 且校验通过 → **直接建会话，不再弹「允许连接？」**；
  - 否则仍走配对码 + 确认，成功后服务端下发 `secret`，双方各自存起来。
- 客户端 `connect()`：已配对设备先试签名直连，失败才回退配对码。
- 发现改造：
  - 新增 `type: 'query'` 扫描请求，收到 query 的设备**单播回复**自己的信息 —— 绕开「Windows 广播出不了自己的网卡」；
  - `start()` 和 `rescan()` 都会主动发一轮 query；
  - 广播地址按网卡同时发 `/24` 和 `/16` 两种猜测的广播地址。
- 新增「手动 IP」：输入 `IP:端口` → 请求对方 `/info` 确认是拾笺 → 直接进设备列表；本机卡片上加显「本机地址 IP:端口」方便对方手填。
- 已配对设备在列表里带「已配对」标签、按钮变「直接连接」、可「解除配对」。
- 单测 `lan_controller_test.dart`：原有接收/报价/落盘 1 项保留；新增「配对后重连不再弹确认框」（`confirmConnect` 计数保持 1）和「配对码设备级持久」2 项。

### 验证状态

- `flutter analyze lib`：0 issues。
- `flutter test`：**114 项全过**（原 107 + B5 新增 5 + #18 新增 2）。
- 真机：8.5.0 装机与平板逐项点击验收**待做**（平板当时处于锁屏，需要先解锁）。

## 十一、B7 / B8：选图交互补齐（微信式单张原图 + 大图预览）

2026-12-28 追加反馈，**只记录需求与方案，未改代码**。

### 需求原文

- 导入图片时应该像微信那样：**单张图自己选**——不选就是自动压缩，选了才是原图；
- 同时点图片能进**大图预览**，也像微信那样。

### 现状差距

- B5（8.5.0）做的是**全局开关**：「我的 → 数据 → 图片导入」切 压缩/原图，改一次全部生效。**选图页和导入确认页都没有逐张的「原图」入口**，用户看不到、也选不了。
- 选图页 `photo_picker_page.dart` 点缩略图只调用 `_toggle`（选中/取消），**没有大图预览**：代码里没有 `InteractiveViewer`、没有全屏预览页、没有长按放大。

### 方案

#### B7 单张「原图」标记

1. **选图页**：每张缩略图角上给一个可点的「原图」小标（两态：空 / 实心），点一下在这张图上切换 压缩 ↔ 原图；**默认继承全局设置**（默认压缩），只有点了的才变原图。
2. **导入确认页**（B6 那页）：每行加「压缩/原图」标签，同样可点，和选图页双向同步——因为用户最终是在这一页核对、排序、确认的。
3. **数据流**：`_pickImage()` 不再传 `List<String>`，改成 `List<PickedImage>{path, original}`；`FilesController.importPaths()` 接收逐张质量（现在是统一的 `imageQuality` 参数）。
4. **全局设置保留**：「我的 → 图片导入」继续作为**默认值**，新选图都继承它；已选中的单张可以再覆盖。不推翻已有入口，只是补上逐张覆盖。
5. 影响文件：`photo_picker_page.dart`、`image_import_page.dart`、`entry_editor_page.dart`（`_pickImage`）、`files_controller.dart`（`importPaths` 签名）、`settings_controller.dart`（默认值含义）；`image_processor.dart` 不动。

#### B8 选图大图预览

1. 新增全屏预览页 `photo_preview_page.dart`：`PageView` 左右滑 + `InteractiveViewer` 双指缩放；顶部返回 + 序号 `3/12`；底部「选择 / 取消选择」按钮，和缩略图选中态双向同步；预览里角上同样能切「原图」。
2. 触发方式按微信布局改：
   - 点缩略图 = 进预览（现在点缩略图是选中/取消）；
   - 选中改为点缩略图右上角的选择圈。
   （若不想动现有交互，可退一步用「长按预览」，但用户明确要"像微信那样"，推荐第一种。）
3. 影响文件：`photo_picker_page.dart`（布局与交互）+ 新增 `photo_preview_page.dart`；不碰数据层。

### 优先级划分（沿用 §八 口径）

| 编号 | 需求 | 级别 | 为什么这个级别 | 改动面 | 预估 |
| --- | --- | --- | --- | --- | --- |
| **B8** | 选图大图预览 | **P1** | 纯 UI、独立、无数据风险；选图是高频操作，看不清缩略图就挑不对图；不依赖任何外部条件，本机可验 | 1 个新页面 + 选图页交互调整 | 半天 |
| **B7** | 单张「原图」标记 | **P1** | 用户明确要，且是对 B5 交互模型的返工：从「全局开关」变成「全局默认 + 逐张覆盖」，要改数据结构与三处 UI | `PickedImage` 数据类、选图页、确认页、`importPaths` 签名 | 1 天 |

**为什么不是 P0**：P0 的口径是"影响每天用、改动小、当天能做完并验证"。B5/B6 本身已经能用，这两条是体验补齐不是功能坏掉；B7 还要改 `importPaths` 的数据流，不该塞进待发的 8.5.0。

**为什么不是 P2**：没有外部依赖（不要双设备、不加协议），纯本机改、本机能验。

### 建议落地顺序

1. 先把当前 8.5.0 收尾（B5/B6/#13/#18 真机验收 → 发版）。
2. 接着做 **B8 + B7 一起**（都要改选图页，合成一轮改完只验一次）：先出预览页与点图交互，再叠单张原图与 `importPaths` 改签名。
3. 这一轮做成 **8.5.1**，不要把已测过的 8.5.0 内容再返工。

## 十二、B3 复现与 B9 自动备份周期可选（2026-12-28 晚，只分析未改动）

### 需求 1：预览页与渲染页显示仍不一样

**这不是新问题，是 B3 的复现。** 状态表里 B3 一直是 🚧：8.4.1 只统一了「图片」这一类（详情页图片改块级渲染、尺寸/间距与编辑页一致），**列表（无序/有序/任务）、段落间距、标题字号等还没对齐**。用户现在再次反馈「预览页和渲染页显示不太一样」，说的就是这部分剩余。

- 判定：**仍属 B3 一档，P1**（原本就在 P1 批里）。
- 归属：需要把两页的块渲染样式收敛成同一套 token，和 B4 的「空行规则」一起定，改一次两处一起受益。
- 备注：8.4.1 那次的截图对比在 `docs/p1-polish-20261228.md`，可以拿来对照现在到底还差哪几类块。

### 需求 2：自动备份间隔可选 → 新项 B9

**现状（代码证据）**：
- `lib/state/session_controller.dart:136`：`Timer.periodic(const Duration(minutes: 30), ...)` 只是「检查频率」；
- 同文件 `:146`：`DateTime.now().difference(last) < const Duration(hours: 24)` → **实际间隔硬编码 24 小时**；
- `lib/data/backup/auto_backup.dart:30`：`keepCount = 5`，**固定保留最近 5 份**；
- `lib/features/backup/backup_page.dart:256`：文案写死「每天自动备份一次，保留最近 5 份。」，**没有任何设置入口**。

另外要分清两处"自动保存"：编辑时的**草稿自动保存**是停手 700ms 防抖（`entry_editor_page.dart:191-192`），不需要"间隔"、也设不了；用户说的「精确到小时、可能几小时」只能是**自动备份**。

**方案**：
1. 设置项 `autoBackupIntervalHours`（存 `auto_backup.v1.interval_hours`，默认 24），可选档位：1 / 3 / 6 / 12 / 24 小时；
2. `_maybeAutoBackup()` 把 `const Duration(hours: 24)` 换成读设置值；
3. 检查定时器从 30 分钟缩到 5 分钟（或按选定间隔），否则选 1 小时会拖到最坏 1.5 小时才触发；
4. `backup_page.dart` 自动备份卡片里加「备份周期」入口（弹窗单选），文案改成动态（如「每 6 小时自动备份一次」）；
5. 保留份数：现在固定 5 份，间隔缩短后 5 份只覆盖很短的历史（1 小时档只剩 5 小时），建议**份数随档位联动**或提到 10–20 份（需定夺）。

**定级**：**P1（其中最小的一项，约半天）**。
- 不算 P0：现状 24 小时一备份能用，不是坏了不能用的高频痛点，是「功能缺一个可选项」；
- 不算 P2：改动小（3 个文件 + 一个设置项）、无外部依赖、当天可做完可验证；
- 风险点：间隔调短后备份更频繁，每次要打包整库 ZIP，写盘与存储占用会上升，所以档位下限建议 1 小时且份数联动。
## 十三、8.5.0 追加：B9 自动备份周期可选 + B3 一档实施记录（2026-12-28）

### B9 自动备份周期可选

- `lib/state/settings_controller.dart`：
  - 新增 `autoBackupIntervalKey = 'auto_backup.v1.interval_hours'`，可选档位 `autoBackupIntervalOptions = [1, 3, 6, 12, 24]`，默认 `24`（保持原来的“每天一次”）；
  - `normalizeAutoBackupInterval()` 把存储值归一，认不出来的值（字符串脏值、不在档位里的数字）一律回退 24；
  - `readAutoBackupInterval(prefs)` 静态读取（`SessionController` 只有 prefs，没有 SettingsController）；
  - 实例 getter `autoBackupIntervalHours` + `setAutoBackupIntervalHours()`（写入并 notify）；
  - `autoBackupIntervalLabel(hours)`：24 → `每天`，其余 → `每 N 小时`。
- `lib/data/backup/auto_backup.dart`：
  - `AutoBackupService.keepCountFor(intervalHours)`：`(24 / hours).ceil().clamp(5, 10)` → 24/12/6h 保留 5 份、3h 保留 8 份、1h 保留 10 份；
  - `AutoBackupService.run(..., keepCount)` 可选参数，`_prune(directory, keep)` 按传入份数清理；
  - `AutoBackupService.isDue(last, now, intervalHours)` 纯函数：从未备份过立即到期；否则看 `now - last >= intervalHours`。
- `lib/state/session_controller.dart`：
  - `_maybeAutoBackup()` 用 `SettingsController.readAutoBackupInterval(_preferences)` + `AutoBackupService.isDue(...)` 判定，不再硬编码 24 小时；
  - 检查定时器 `30 分钟 → 5 分钟`（否则选 1 小时档最坏要等 1.5 小时）；
  - `backupNow()` 传 `keepCount: AutoBackupService.keepCountFor(hours)`。
- `lib/features/backup/backup_page.dart`：
  - 自动备份卡片：文案改为动态「{每天|每 N 小时}自动备份一次，保留最近 K 份。」/「… · 最近：…」；
  - 新增「备份周期」一行（时钟图标 + 当前档位 + 右箭头），点开 `SimpleDialog` 单选 1/3/6/12/24 小时，每项下写「保留最近 K 份」；`Listenable.merge` 加入 `scope.settings` 保证切换后立即刷新。
- 单测 `test/auto_backup_interval_test.dart`（5 项）：默认 24、切 3 小时跨启动保留且 Session 侧读到同值、非法值回退 24、`keepCountFor` 映射、`isDue` 各档判定。

### B3 一档（详情页 / 编辑页渲染一致）

- `lib/features/editor/markdown_blocks.dart`：
  - 新增 `listLineType(line)`（任务 → 无序 → 有序的判定顺序，任务优先），`parseBlockType` 复用它；
  - `splitMarkdownBlocks()`：**同类型连续的列表行合成一块**（`- a\n- b\n  - c` 一块、`- [ ] a\n- [x] b` 一块、`1. a\n2. b` 一块），类型变化或空行才断开 —— 与详情页整篇渲染成同一个 `<ul>/<ol>` 的结构一致；
  - 新增 `toggleTaskRawAt(raw, taskIndex, checked)`：多行任务块里只切第 N 个任务项；
  - `toggleTaskAtIndex()` 改为遍历任务块内每一行任务行计数，合并后的多行任务块也能定位到正确项。
- `lib/widgets/markdown_view.dart`：
  - 新增 `MarkdownView.blockSpacing = 12` 常量，样式表与编辑页共用；
  - 删除 `compact` 参数：块间距、图片上下内边距不再因 compact 变成 0 / 4，详情页与编辑页完全同值。
- `lib/features/editor/live_markdown_editor.dart`：
  - 任务块不再自绘 `Row(Checkbox + taskContent)`，改为 `MarkdownView(data: block.raw, onToggleTask: ...)`，勾选框、缩进（`listIndent: 22`）、列表行距全部与详情页同源；勾选回调 `_toggleTaskAt(index, taskIndex, checked)` 用 `toggleTaskRawAt` 只改对应那一行；
  - 去掉每块底部的 `10 / 4 / 0` 手工 padding 与 `_groupKind`，块间距统一由 `MarkdownView.blockSpacing` 提供（ListView 里相邻块之间插 `SizedBox(height: MarkdownView.blockSpacing)`）；
  - `finishEditing()`：离开编辑时按整篇重新 `splitMarkdownBlocks` 一次，把编辑期间回车拆出来的相邻同类列表块合并回一块（结构一致才替换，避免无谓重建）。
- 测试更新：
  - `test/markdown_blocks_test.dart`：新增「同类型连续列表行合并成一块、类型变化或空行断开」「多行任务块按块内序号切换只改对应行」；
  - `test/live_markdown_editor_test.dart`：原「空任务块文字区可点击进入编辑」改为「连续任务项合并成一块渲染，点文字区可编辑整块」；新增「多行任务块逐个勾选只改对应那一行」「列表块回车新增一项，离开编辑后重新合并为一块渲染」；
  - `test/markdown_view_test.dart`：新增「渲染样式里的块间距等于对外暴露的 blockSpacing」。
- 已知仍不一致（未在本轮做）：
  - 空行数量：编辑页空行块是 28px 占位、详情页按 CommonMark 折叠成一次段落间距（B4 剩余，跟 B3 三档走）；
  - `- [ ] 任务` 紧跟 `  - 子项` 这种“类型不同但有嵌套关系”的相邻行仍会拆成两块（只合并同类型）；
  - 详情页页头用条目标题、正文里再写 `# 标题` 会重复显示（原有行为）。

### 验证

- `flutter analyze lib test`：0 issues。
- `flutter test --timeout 60s`：**130 passed, 5 skipped**（5 skipped 是 `image_import_page_test.dart` 里依赖真实磁盘的用例，仍保留 skip）。
- 真机（平板）验收 B9 备份周期弹窗与 B3 列表/任务渲染对比：待做。

## 十四、2026-12-29 新反馈分析（只分析、未改代码）

### B10 整体页面字号可手动调整

**需求**：整页文字大小可手动调，不是调 Markdown 各级自己的比例，而是整页统一放大/缩小（标题、正文、列表、表格、编辑框一起变）。

**现状（代码证据）**
- `flutter_app/lib/main.dart:141-150` 的 `MaterialApp` 没有 `builder`，全项目没有任何 `textScaler` / `textScaleFactor` 用法 → 应用内字号完全按写死的数值走：
  - `flutter_app/lib/widgets/markdown_view.dart:75,119-207`：正文 `p` 16/1.75、h1 25、h2 21、h3 18、h4 16、h5 15、h6 14、代码/表格 13；
  - `flutter_app/lib/features/editor/live_markdown_editor.dart:506`（活动块 TextField 16/1.75）、`:323-349`（`_measureStyle` 里同样硬编码字号，用于“点哪落哪”的光标定位）、`:800`（表格单元格 14）；
  - `flutter_app/lib/features/entries/entry_detail_page.dart:319,441`（详情页标题 27、正文 16）。
- `flutter_markdown_plus` 的 `Text.rich` / `SelectableText.rich` 会传 `textScaler: styleSheet.textScaler`（默认 null → 跟随 `MediaQuery.textScaler`），所以只要根节点换 `MediaQuery`，Markdown 各级会**按原比例一起缩放**，正好符合“整体调整”。

**方案（推荐：应用内全局 textScaler）**
1. `SettingsController` 加 `fontScale`（键如 `ui.v1.font_scale`，档位 0.9 / 1.0 / 1.15 / 1.3，默认 1.0；或 85%–150% 滑杆），「我的 → 通用」加「字号」入口（仿「图片导入」的 `SimpleDialog` 单选）；
2. `main.dart` 的 `MaterialApp` 加 `builder`：`MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!)` → 整棵树（页面、弹窗、Markdown、编辑器、表格）统一缩放，Markdown 层级比例不变；
3. 必须同步的两处：
   - `live_markdown_editor.dart` 的 `_measureStyle` / `_caretOffsetForTap`：`TextPainter` 要传 `textScaler: MediaQuery.textScalerOf(context)`，否则字号调大后点文字落点会偏；
   - 固定 px 尺寸的小控件要过一遍放大后不溢出：任务勾选框（24）、表格行列选择条（28）、`_minBlockHeight = 28`、工具栏按钮/底部导航、编辑页 ListView 等；顺带 `StrutStyle` 里 `fontSize` 不随 textScaler 变，需确认真机放大后行高不被压；
4. 可选项：只缩放正文/阅读区（不动导航和工具栏）→ 需要给 `MarkdownView`、编辑器单独传倍数，改动面更大、收益一般，不建议第一版就做。

**级别**：**P1**。改动集中（1 个设置项 + 1 处 `MaterialApp.builder` + 1 处 `TextPainter` + 一轮固定高度走查），无数据风险，1 天内可做完可验证；不属于 P0（现状能用，不是坏掉的高频痛点）。风险主要在固定 px 控件在大字号下溢出；与 B3/B11 的块最小高度、行高有交集，建议和 B11 相邻排期。

### B11 预览页与编辑页仍有差异（B3/B4 剩余项复现：空格被删、遗留标记只在编辑页出现）

**现象**：编辑页里打的空行/空格，到详情页（预览）变少或消失；编辑页里能看到的遗留标记（`#`、`-`、`>`、`1.` 等）在预览里看不到。

**根因（已定位到代码）**
1. **空行 / 空格行（“中间空格被删”）**
   - 编辑页：`flutter_app/lib/features/editor/markdown_blocks.dart:70-75` 把每个纯空白行（含只含空格的行）保留成独立 `paragraph` 块；`live_markdown_editor.dart:45,552-559` 再把它们渲染成 `_minBlockHeight = 28` 的占位块。3 个空行 ≈ 84px + 块间距，空格行也一样占 28px。
   - 预览页：`entry_detail_page.dart` 用 `MarkdownView(data: entry.body)` 整篇渲染，CommonMark **把连续空行折叠**成一次段落间距（12），`flutter_markdown_plus` 的 `visitText` 还会用 `trimText` 把段落/列表行首空格删掉（`builder.dart:332-356` 的 `leadingSpacesPattern` / `softLineBreakPattern`）。
   - 这本质就是 B4「多个空行被吞」在“空格行”上的同类表现：两页对空白行的模型不同（逐块保留 vs 整篇折叠）。
2. **遗留标记（“编辑页有、预览页没有”）**
   - 编辑页：`live_markdown_editor.dart:286-291,537-550` 的 `_isMarkerOnly` 专门识别“只有标记没有正文”的块（`# `、`## `、`- `、`1. `、`> `），在渲染态直接用灰色 `Text` 画出标记本身，并给 28px 最小高度，目的是让这个块点得到。
   - 预览页：整篇渲染时这些标记没有文字内容，渲染成空元素/零高度，什么都看不到 —— 这是编辑辅助而不是正文内容，但两边观感不一致，用户就当成“残留符号不消失”。
3. **仍存在的小差异（§十三 已列）**：`- [ ] 任务` 紧跟 `  - 子项` 这种“类型不同但有嵌套关系”的相邻行仍拆两块；详情页页头标题与正文 `# 标题` 重复。属 B3 剩余，不在本轮。

**方案（按成本从低到高）**
- **A 显示层对齐（推荐先做，1–2 天）**
  - 标记-only 块：渲染态不要再把 `# ` / `- ` 当正文文字直接画出来；改为与预览一致的“空块占位”（比如只画一个很浅的可点占位条/光标，不显示标记字符），或只在它是当前活动块时才显标记；
  - 空白块：编辑页空行占位高度改成与预览的段落间距同一口径（连续空行合并为一个固定高度，而不是每个 28px）；只用空格的行不再按“有内容”占位。
  - 回归点：空块/标记块仍必须点得到（`live_markdown_editor_test.dart` 的「只有标记的空标题在渲染态显示 # 且可点击回到编辑」「其它只有标记的块保留标记」等用例是按旧行为写的，要同步改断言并确认点按命中）。
- **B 规则统一（进阶）**：抽一个“显示规范化”函数（空行折叠、行首空格处理一处定义），编辑页与预览页都调它 —— 至少不会再出现“编辑页 84px、预览页 12px”的割裂。
- **C 彻底一致（较大，单独立项）**：做到“打几个空行就留几个、两页完全一样”，只能让两页共用同一套块渲染（B3 三档 / 详情页复用块渲染），属于架构改动。

**级别**：**P1**。用户已在 B3、B4、本次三次提到同一件事，观感影响明显；A 方案改动局限在 `live_markdown_editor.dart` 渲染态（1 个文件 + 测试），当天可完成；但“空行数量保真”仍需 B3 三档，本轮不要承诺。风险：改渲染态会影响空块点击命中与光标定位，需跑 `live_markdown_editor_test.dart`、`editor_focus_test.dart`。

### B12 表格编辑操作繁琐，希望简化

**现状（`live_markdown_editor.dart:629-1173` 的 `_TableBlockEditor`）**
- 每个单元格都是一个 `TextField`（`:770-824`），点单元格会**同时**选中所在行和所在列（还会给整行整列上色）；
- 左侧有行选择条、表头有列选择条（`_selectorCell`，`:826-864`，10px 小字）；
- 底部固定 **7 个按钮**：添加行、添加列、删除行、删除列、左对齐、居中、右对齐（`:1141-1170`）；
- “添加行/列”不是追加到末尾，而是**插到当前选中行/列之后**（`:866-881`、`:922-936`）；“删除行/列”删的是当前选中行列，没选中时默认最后一行/最后一列（`:889`、`:942`）；
- 每次输入都 `_commit()` 重写整张表 Markdown 并进入撤销历史；表格外还有横向滚动条。

**用户体感**：只想加一行/改个单元格，要先点中行和列，再在 7 个按钮里找对按钮，还要理解“插在选中之后 / 删除按选中”的语义，学习成本高、容易误删。

**简化方案（建议 1+2，3 可选）**
1. **去掉“必须先选行列”的心智**：
   - 「+ 行」直接加在最后一行后面，「+ 列」直接加在最右列（不再看选中态）；
   - 删除改成**每行/每列自己带一个小 ×**（挂在行选择条/列选择条上）：哪行不想要点哪行的 ×，点完立刻删，不再靠“选中再点删除”；
2. **按钮精简**：底部只留「+ 行」「+ 列」，以及一个「对齐」下拉（左/中/右三选一，按当前光标所在列生效）；删除入口移到行列选择条上，按钮总数从 7 个降到 3 个以内；
3. **可选兜底**：给表格块加一个「编辑 Markdown 源码」入口（整块在原文模式里改），复杂表格或想整块粘贴时一步到位；
4. **保持不变**：单元格直接输入、选中行列高亮、撤销/重做与焦点保持规则（`TESTING.md` §3：单元格增删行列后焦点与输入法连接不能断）。

**级别**：**P1**。纯 UI 交互优化，改动收敛在 `_TableBlockEditor` 一个类；不涉及数据模型与表格 Markdown 语法，不做也能用（不是 P0），不需要协议/双设备/大规模重构（不是 P2）。风险：表格相关 widget 测试较多（`live_markdown_editor_test.dart` 的表格增删行列、对齐、删最后列移除整表，`editor_focus_test.dart` 的表格焦点保持），按钮语义改变后要同步改测试断言，且不能破坏焦点保持。

### 三个需求的优先级对比（按现有 P0/P1/P2 口径）

| 编号 | 需求 | 级别 | 好改吗 | 改动面 | 预估 |
| --- | --- | --- | --- | --- | --- |
| **B10** | 整体页面字号可手动调 | **P1** | 好改 | `settings_controller.dart` + `main.dart`（`MaterialApp.builder`）+ `me_page.dart` 入口 + `live_markdown_editor.dart` 的 `TextPainter` 同步 + 固定高度走查 | 半天～1 天 |
| **B12** | 表格编辑简化 | **P1** | 好改（集中在 `_TableBlockEditor`） | 只改 `live_markdown_editor.dart` 表格编辑器 + 表格测试断言 | 1 天 |
| **B11** | 预览/编辑空格与遗留标记差异 | **P1** | 显示层好改；空行保真要等 B3 三档 | A 方案只改 `live_markdown_editor.dart` 渲染态 + 测试 | A 方案 1 天 |

- 三项都**不是 P0**：没有坏到影响每天主流程不能用的程度，属于体验/一致性补齐；
- 三项都**不是 P2**：不需要双设备、不改协议、不用架构重写；
- 建议顺序：**B10 → B12 → B11（A 方案）**。B10 最独立、最容易验证（改完看各页面放大是否溢出即可）；B12 与 B11 都改 `live_markdown_editor.dart`，可分两个分支做，避免互相干扰。
- 与剩余老项的关系：B7（逐张原图）、B8（选图大图预览）仍是 P1 未做；B3 三档 / B4 空行保真仍是 P2 单独立项；本次 B11 只做显示层对齐，不改变“空行数量保真”的结论。

### 下一步建议

先确认这三项的口径（字号档位是固定几档还是滑杆、B11 只做显示层对齐还是等三档、表格是否保留源码兜底），确认后再开分支改代码；本次只更新了本文档，没有动代码。

## 十五、2026-12-29 追加反馈：从预览进入编辑记忆滚动位置（B13）

**需求**：在详情页（预览）滑到中间/靠底的位置后点“编辑”，进入编辑页时编辑页应该停在对应的内容位置，而不是回到顶部再让用户手动往下滑。

### 现状与根因（代码证据）

- **详情页**（`flutter_app/lib/features/entries/entry_detail_page.dart`）：
  - 整页用 `ListView`（`:286`，包含 meta 标签、标题、关联资料、正文/原文、标签），**没有 `ScrollController`**；
  - 点顶部编辑按钮（`:242-247`）和右上角菜单里的“编辑”（`:269-274`）都是直接 `Navigator.push(EntryEditorPage(entry: entry))`，不带任何滚动信息；
- **编辑页**（`flutter_app/lib/features/editor/entry_editor_page.dart`）：
  - `EntryEditorPage` 只有 `entry` / `template` 参数（`:27-34`），`_buildBody()` 原样返回 `LiveMarkdownEditor(...)`（`:938-949`），没有位置参数；
  - 原文模式 `_buildSourceBody()` 是 `expands: true` 的 `TextField`（`:851-877`），也没有 `scrollController`；
- **编辑器内容**（`flutter_app/lib/features/editor/live_markdown_editor.dart`）：
  - `_buildBody()` 返回的 `ListView`（`:610-625`）**没有 controller、没有 initialScrollOffset**，每次新建页面必然从 offset 0 开始；
  - 进入编辑页时也没有 `autofocus`（全库 `autofocus` 只在 `entries_page.dart`、`nearby_page.dart`、`template_editor_page.dart` 等搜索/命名处），所以不是键盘把页面顶回去，纯粹就是“新页面从顶部开始”。

### 为什么不能直接“同像素 offset 照搬”

两页的滚动模型不同，这是重点，也是 B3/B11 的连带影响：
1. 详情页是**整页一个 ListView**：正文之前还有 meta 胶囊、27px 标题、分隔线、关联资料等（`:289-426`），正文只是其中一个子项 `MarkdownView(data: entry.body)`（`:447-452`）；整体可滚动高度 = 页头 + 预览渲染后的正文。
2. 编辑页的 ListView **只有正文块**（`_buildHeader()` 在 ListView 外面），且块是 `splitMarkdownBlocks()` 的产物；
3. 同一份正文，两页渲染高度不同：空行在编辑页每行占 28px（`_minBlockHeight`，见 §十四 B11）、预览页按 CommonMark 折叠成一个段落间距；图片尺寸/间距也是两套（B3 仅对齐了一档）；正文里如果有大标题，预览的 27px 页头标题还与正文 `# 标题` 重复。
→ 直接把详情页的 `offset` 像素值传给编辑页，落点一定不准。

### 方案（按成本从低到高）

**方案一：按“正文内滚动比例”记忆（推荐先做，改动小、当天可验）**
1. 详情页 `_DetailBody` 改为持有 `ScrollController`（目前是 `StatelessWidget`，可把 controller 放在 `EntryDetailPage` 的 State 里传进 `_DetailBody`，或把 `_DetailBody` 升为 StatefulWidget），给 `ListView` 挂上；
2. 点编辑前计算“正文区比例”：
   - `bodyTop` = 正文起点在滚动内容里的偏移（用挂 key 的正文 `GlobalKey` 的 `RenderBox.localToGlobal` + 当前 `offset` 推出，或直接按“页头高度”测量）；
   - `fraction = ((offset - bodyTop) / (maxScrollExtent - bodyTop)).clamp(0, 1)`；未滑动/正文不滚动时 fraction = 0；
   - 把这个 fraction 作为新参数传给 `EntryEditorPage(entry: entry, initialScrollFraction: fraction)`（详情页两处入口都传；列表页 `entries_page.dart:32-36` 直接进编辑没有预览上下文，保持从顶部开始）；
3. `EntryEditorPage` 透传给 `LiveMarkdownEditor(initialScrollFraction: ...)`；
4. `LiveMarkdownEditor` 的 ListView 挂 `ScrollController`，在 `initState` 用 `WidgetsBinding.instance.addPostFrameCallback` 里 `if (mounted && controller.hasClients)` 执行 `controller.jumpTo(fraction * position.maxScrollExtent)`；只在首次进入执行一次，之后用户自己滚动/切换原文渲染/保存刷新不重置；空正文（`_blocks.isEmpty` 走占位 `SizedBox.expand`，无滚动）时直接跳过；
5. 原文模式（`_sourceMode`）可选：给 `TextField` 的 `scrollController` 按同一比例在切换到原文或进入原文模式时跳一次，首版可不做，文档写明即可；
6. 注意图片异步加载会改变 `maxScrollExtent`：正文含本地图时首帧高度可能偏小，跳转后可等一帧或图片 `Image` 加载完成后按同一 fraction 再对齐一次（首版可接受偏差，真机回归看效果）。

**方案二：按块锚定（精确，建议作为 B3/B11 之后的一步）**
- 详情页也按 `splitMarkdownBlocks()` 逐块渲染（与编辑页同一份块模型），用 `Scrollable.ensureVisible` / `RenderBox` 记录“视口顶部是第 N 块 + 块内比例”；
- 编辑页按同一块 index 做 `ensureVisible` + 块内偏移，做到“同一段文字就是同一段”。
- 前提是先解决 B11（空行占位与预览折叠）和 B3 剩余；成本在详情页渲染模型改造，不建议现在直接做。

**方案三：按“顶部文本锚点”找回块（不推荐）**
- 详情页取视口顶部附近的文本前缀，编辑页在 `_blocks` 里查包含该前缀的块再 `ensureVisible`；
- 问题：详情页是整篇 `MarkdownView` 单个 widget，拿“视口顶部文本”需要拆 RenderBox 做 hitTest，难度不比方案二低，收益还更不精确。

### 返回详情页时的位置（顺带确认）

- 详情页是通过 `Navigator.push` 进入编辑页的，详情页所在的 route 和 `ListView` 的 `ScrollPosition` 一直保留；保存后条目更新走 `ListenableBuilder` 重建 `_DetailBody`，`ListView` 没有换 key/controller，滚动 offset 一般会保留（不会自动回到顶部）；编辑后正文变短导致 `maxScrollExtent` 变小时 Flutter 会自己 clamp。
- 所以本项主要缺的是“预览 → 编辑”的方向；返回方向现有实现基本满足，但建议真机回归一次“滑到底进编辑、保存返回”看是否停在原处，并在测试里补一条断言防止以后误加 key/重建导致回顶。

### 级别

**P1**（工作量最小，甚至可以排在三项新需求最前面做）。
- 不是 P0：不坏、能用，只是每次读长文进编辑都要重新滑，属于体验问题；
- 不是 P2：方案一只动 3 个文件（详情页挂 controller+传参、编辑页透传、编辑器首帧 jump），不碰数据与 Markdown 渲染，1 天内可做完可验证；
- 精度受 B11/B3 影响（空行/图片高度两页不一致），第一版目标定成“进入编辑大致落在同一段、不用再从顶部滑”，不要承诺像素级一致。

### 改动面与风险

- 文件：`entry_detail_page.dart`（controller + 计算 fraction + 两处入口传参）、`entry_editor_page.dart`（参数透传、可选原文模式）、`live_markdown_editor.dart`（ScrollController + 首帧 jump + dispose）；
- 风险：
  - `_DetailBody` 从 StatelessWidget 改 StatefulWidget 或传 controller，注意 `ListenableBuilder` 重建时 controller 不能被重建（否则位置会丢）；
  - `postFrameCallback` 里要判 `mounted` 与 `hasClients`，并在 `dispose` 时释放 controller；
  - 含图片条目首帧高度不稳，需真机看落点偏差；
  - 测试：新增 widget 测试（长正文用于可滚动）——先 `jumpTo` 详情页 controller 到中间，点编辑，`pumpAndSettle` 后断言编辑页 `Scrollable` 的 offset 明显大于 0 且在预期区间；并回归 `editor_focus_test.dart`、`live_markdown_editor_test.dart`（新增 controller 后焦点/点按用例不受影响）。
- 建议顺序：若下一轮只做一项，**B13（方案一）** 投入最小、感知直接；和 B10（字号）、B12（表格）、B11（显示对齐）互不冲突，可单独开分支。

### 下一步建议

确认方案（按比例 vs 等 B3/B11 后按块锚定）以及原文模式是否一起做，再开分支改代码；本次仍只更新文档，未改代码。

## 十六、2026-12-29 追加反馈：手机编辑页布局（B14 底栏 / B15 行间距 / B16 头部收起）

三条都集中在同一个文件：`flutter_app/lib/features/editor/entry_editor_page.dart`（页面骨架 + 头部 + 底栏），另涉及 `flutter_app/lib/features/editor/live_markdown_editor.dart`（正文块渲染）与 `flutter_app/lib/widgets/markdown_view.dart`（块间距常量）。

编辑页手机端当前从上到下的固定占位（不含键盘）：
- `AppBar`（约 56px，`:1004-1050`）：返回、标题「编辑条目」、「原文/渲染」切换、保存；
- `_buildHeader()`（约 86px，`:792-849`）：24px 标题输入框 + 三个 pill（分类 / 标签 / 关联资料）+ 分割线；
- `Expanded(child: _buildBody())`（`:1091`）：`LiveMarkdownEditor` 的 `ListView` 或原文 `TextField`；
- `_buildCountRow()`（约 40px，`:952-993`）：`N 字 · 撤销 · 重做 · 即时渲染/原文`，padding `(20,2,20,8)` + 30px 图标按钮；
- `MarkdownToolbar`（46px + 底部安全区，`:1096-1103`，`markdown_toolbar.dart:352-400`）：横向工具按钮 + 右侧「更多」，**仅在 `_sourceMode || _liveEditing` 时显示**；
- 页面所有元素都在一个 `Column` 里（`:1053-1105`），没有任何浮层或折叠逻辑；全文件没有按屏宽/手机平板的断点判断。
→ 手机竖屏 844 逻辑高度下，固定 chrome 约 56+86+40+46 ≈ 228px；键盘弹出（约 300px）后正文可视区约只剩 300px 出头。这就是三条反馈的共同来源。

### B14 底部「字数 / 撤销 / 重做 / 即时渲染」栏，希望只剩工具栏、或透明不挡内容

**位置**：`entry_editor_page.dart:952-993` 的 `_buildCountRow()`，在 `build` 的 `Column` 里位于 `Expanded(_buildBody())` 和 `MarkdownToolbar` 之间（`:1087-1094`）。

**根因**：这行不是“覆盖在正文上”，而是 `Column` 里的独立子项，实打实占了约 40px 高度；它本身没有背景色（透明，露出的是 `Scaffold` 的 `AppColors.paper`），所以**单纯改成透明不会有任何变化**。用户感觉“挡住后面的界面”，实际是键盘弹出后它和工具栏一起吃掉键盘上方空间。`_buildCountRow` 目前无论是否在编辑块、是否弹键盘都一直显示。

**方案**
- **A 合并（推荐）**：手机端去掉这一整行，把内容并进已有区域：
  - 撤销 / 重做：移到 `AppBar` 的 actions（和「原文/渲染」「保存」同排；手机 AppBar 已有 2 个文字按钮，空间偏挤，可用图标按钮或收进 `EntryMoreMenu`），或并进 `MarkdownToolbar` 左端（两枚 30px 图标，不影响横向滚动工具列表）；
  - 字数 / 模式提示：字数并到工具栏右端或「更多」里，或只在 `_liveEditing == false`（没有弹键盘）时展示；
  - 结果：底部只有工具栏一行，直接省约 40px，没有遮挡。
- **B 浮层透明（用户提的做法）**：用 `Stack` 把这一行 `Positioned` 浮在正文底部、底色透明/渐变，`ListView` 底部加同高 padding 让最后一行能滚到浮层上面。能省出布局高度，但按钮区域仍会盖住正在看的文字，编辑时容易误触；只适合“轻提示”不适合放可点按钮，不建议单独做。
- **C 自动隐藏（改动最小）**：在 `_liveEditing || _sourceMode`（正在输入、键盘已弹）时隐藏 `_buildCountRow`，退出块编辑再显示；省 40px 且不动 AppBar/工具栏。适合作为第一步。
- 推荐组合：**C 立即可做 + A 的 AppBar 版作为最终形态**；平板保持现样。

**级别**：**P1**（改动小、只在 1 个文件，但属于体验优化不是坏掉；若想最快，可排在所有新需求最前）。风险：撤销/重做按钮挪位后需要同步 `entry_editor_page.dart` 里 `_undo`/`_redo` 的 `enabled` 判定（依赖 `_bodyHistory.canUndo`/`canRedo`）以及 `editor_focus_test.dart`、`widget_test.dart` 里对「撤销」「重做」tooltip 或图标的查找；原文模式的撤销对象是 `_bodyHistory`，要确认移过去后仍作用于当前模式的 history。

### B15 编辑页行间距偏大，希望适当调小

**位置**：三处数值共同决定“间距大”：
1. **行高**：编辑活动块 `TextField` `fontSize: 16, height: 1.75`（`live_markdown_editor.dart:505-508`），即每行 28px；预览页正文同样 `height: 1.75`（`markdown_view.dart:119`），文本编辑器原文模式也是 16/1.75（`entry_editor_page.dart:862-865`）；
2. **块间距**：`MarkdownView.blockSpacing = 12`（`markdown_view.dart:62`），编辑器相邻块之间插入 `SizedBox(height: MarkdownView.blockSpacing)`（`live_markdown_editor.dart:616-617`），详情页块间距也用同一个常量（B3 一档特意统一的，`markdown_view_test.dart` 有断言）；
3. **空行块占位**：`_minBlockHeight = 28`（`live_markdown_editor.dart:45,552-555`），每个空行是一个 28px 高的块，再叠 12px 块间距 → 打一个空行实际占约 40px，而预览页把空行折叠成一次 12px 段落间距（B11）。**如果用户觉得“打一行空行间距很大”，主因是这条，不是 1.75。**

**需要先确认口径**：“行间距”指哪一种——
- ① 段内行距（1.75 → 如 1.55/1.6）：影响阅读与编辑点按；
- ② 段与段、块与块之间的距离（12 → 如 8）：两页共用，会一起变；
- ③ 空行/空块的间距（28 占位）：只影响编辑页，实际是 B11 的同一件事。

**方案与注意**
- ① 若改行高：编辑页 `:507`、`_measureStyle()`（`live_markdown_editor.dart:323-349`，`_caretOffsetForTap` 用它算点击落点）里的 `height: 1.75` 必须同步改成同一常量，否则“点哪落哪”会偏；预览页 `markdown_view.dart:119` 同步改以保持 B3 一致（`markdown_view_test.dart` 可能断言样式需同步），另外原文档 `entry_detail_page.dart:438-444` 的原文视图也用 1.75 可一并对齐；列表/任务/引用等高度都是 `body.copyWith`，随 `p` 自动跟随，但标题样式是各自写死的 height（1.35–1.5）不随行高变。
- ② 若改块间距：只改 `MarkdownView.blockSpacing` 一个常量（12 → 8/10），编辑页与详情页自动同时生效，`markdown_view_test.dart` 的「块间距等于对外暴露的 blockSpacing」断言自动通过；但这是 B3 一档专门定下的视觉参数，改小需两页真机对比确认，并注意空行块（28px）不随它变。
- ③ 空行/空块间距属 B11，按 §十四 B11 一起做（编辑页空行不再每行 28px 占位），不建议单独为“行间距”再改一套。
- 建议做法：把 1.75 抽成常量（如 `MarkdownView.bodyLineHeight`）或在「我的」里跟随 B10 字号/行距设置；先确认用户指①还是②，再改最小的一处，不要同时动三处。

**级别**：**P1**（改动很小但需先确认口径 + 两页/点按回归；不是 P0，因为现状可读可编辑；不是 P2，不需要架构改动）。风险：任何一处改了没同步，都会出现编辑页与预览差一截（回到 B3 老问题）或点按落点偏移；需跑 `markdown_view_test.dart`、`live_markdown_editor_test.dart`、`editor_focus_test.dart`。

### B16 手机编辑页顶部标题 + 分类/标签/资料区可收起

**位置**：`entry_editor_page.dart:792-849` 的 `_buildHeader()`，在 `build` 里固定挂在 `Column` 顶部（`:1090`），不随滚动隐藏，也没有任何折叠状态。

**组成与高度**：标题 `TextField`（24px 字号、height 1.3 → 约 31px，`:798-816`）+ 8px 间距 + `Wrap` 三个胶囊（分类/标签/资料，每个约 26–30px 高、可换行，`:818-843`）+ 8px + 1px 分割线 + 顶部 8px padding ≈ 86px（三个胶囊在窄屏换行时还会更高）。

**方案**
- **A 折叠胶囊行（推荐）**：
  - 标题行右侧加一个收起/展开小按钮（chevron 图标）；收起时只保留标题输入框（必须可见、可改），下面的三个胶囊换成一个单行摘要，例如「未分类 · 标签 0 · 资料 0」点击展开；展开时恢复现有 `Wrap`；
  - 状态放 State 字段 `_headerCollapsed`（本次会话记住即可）；若要跨次记住，放 `SettingsController` 或按屏宽默认（手机默认收起、平板默认展开）。注意 `_EditorPill` 的点击测试依赖文字「分类」「标签」「关联资料」存在，默认收起会让相关 widget 测试找不到节点，需同步测试或在测试里点击展开。
- **B 随滚动自动收起（进阶）**：`LiveMarkdownEditor` 的 `ListView` 挂 `ScrollController`（与 B13 同一个），向下滚动时把胶囊行滚出/折叠，回到顶部再展开；体验更自然，但跨组件联动、和 B13 的 controller 复用要统筹，成本比 A 高。
- **C 极简**：手机上把三个胶囊移到 AppBar 的「更多」菜单或详情页，编辑页顶只留标题；改动更小但操作路径变长，不推荐优先。
- 建议：先做 **A**（折叠按钮 + 收起摘要），默认手机收起/平板展开可后续按需定；注意不要默认隐藏整个标题输入框。

**级别**：**P1**（改动集中在 `_buildHeader` 一个方法 + 1 个 State 字段；手机收益直接，预计半天）。风险：折叠后 `find.text('分类')` 等既有 widget 测试需要适配；胶囊里已选的值（分类名/标签数/资料数）在收起摘要里必须仍能看到，否则用户会以为丢了数据。

### 三条汇总与建议顺序

| 编号 | 问题 | 位置 | 级别 | 改动量 | 关键注意 |
| --- | --- | --- | --- | --- | --- |
| **B14** | 底部统计栏占约 40px，希望只剩工具栏/不挡内容 | `entry_editor_page.dart:952-993,1087-1103` | P1 | 小（1 文件） | 它不是覆盖层，透明无效；隐藏或并入 AppBar/工具栏 |
| **B15** | 编辑页间距偏大 | `live_markdown_editor.dart:45,507,616`、`markdown_view.dart:62,119` | P1 | 很小（常量/同步） | 先确认是行高、块间距还是空行占位；改哪处都要两页同步+`_measureStyle` 同步 |
| **B16** | 头部标题/分类标签区占约 86px，希望可收起 | `entry_editor_page.dart:792-849,1090` | P1 | 小（1 方法） | 标题不能收；已选值要在摘要里可见；测试适配 |

- 三条都是手机端体验优化，**都不是 P0**（功能正常，不挡主流程），也**不是 P2**（都限在编辑页 1–2 个文件）。
- 若下一轮集中改手机编辑页：建议顺序 **B14(C+A) → B16(A) → B15（确认口径后）**；B14/B16 与 B13（滚动记忆 controller）有轻微交集（B13 的 controller 可顺便给 B16 的滚动收起用），但互不依赖，可分开提交。
- 本轮仍只更新本文档，未改代码。

### 下一步建议

确认：① B14 选隐藏统计栏还是并入 AppBar/工具栏；② B15 指行高（1.75）还是块间距（12）还是空行间距（28 占位）；③ B16 是手动折叠按钮即可，还是要随滚动自动收起、手机/平板默认状态。确认后开分支改代码。

## 十七、2026-12-29 追加反馈：可折叠 Markdown 目录（B17）

**需求**：条目正文都是 Markdown，希望有一个可展开/折叠的目录（按 `#` / `##` / `###` … 标题生成大纲），点目录项能跳到对应位置，不用手动滑找。

### 现状与可行基础（代码证据）

- 全库没有任何目录/大纲相关代码（搜 `toc` / `outline` / `目录` 只在 `app_theme.dart` 的 OutlineInputBorder 等无关处命中）。
- 但**标题解析已经有现成的**：`flutter_app/lib/features/editor/markdown_blocks.dart`
  - `splitMarkdownBlocks()`（`:68-110+`）按块切分，其中 `^#{1,6}\s+` 判为 `heading` 块（`:103-107`），代码块 fence（`:84-101`）优先处理，代码块里的 `#` 不会被误认成标题；
  - `parseBlockType()`（`:37-57`）同样能判 heading，`isMarkdownBlockStart()`（`:19-35`）有行级判断；
  - 引用块里的 `> # 标题` 不匹配 `^#{1,6}\s+`，不会进目录（符合直觉）。
- **页面落点**：
  - 详情页（预览）：`entry_detail_page.dart:239-282` 的 `Scaffold` + `AppBar`（现在 actions 只有「原文/渲染」`IconButton`、`EntryMoreMenu`）；正文是 `ListView`（`:286`）里的 `MarkdownView(data: entry.body, ...)`（`:447-452`）。**整篇 Markdown 是一个 widget**，没有给标题单独挂 key，所以“跳到第 N 个标题”需要改造 `MarkdownView`：
    - `flutter_markdown_plus` 的 `MarkdownBody` 支持 `builders`（`h1`–`h6`）自定义标题 widget → 可以在 `MarkdownView` 增加可选参数（如 `List<GlobalKey>? headingKeys`），按出现顺序给每个标题套一个 `KeyedSubtree(key: headingKeys[i])`；
    - 跳转用 `Scrollable.ensureVisible(key.currentContext!, duration: 200ms, alignment: 0.05)`（外层 `ListView` 会自动处理滚动）；
  - 详情页 `_showHistory()`（`:164-231`）已经用 `showModalBottomSheet` 做浮层列表，目录若做弹层可复用同样写法；
  - 编辑页：`live_markdown_editor.dart` 按块渲染（`splitMarkdownBlocks`），heading 块已经在 `_blocks` 里；但每个块目前只有 `_activeEditorKey`（活动块那个），没有“每块一个 GlobalKey”，要在编辑页做目录跳转需要新增块 key 或按块 index 累加高度估算——成本高于详情页，建议放后面。

### 方案（按成本从低到高）

**方案一：详情页内联可折叠目录（推荐第一版）**
1. 新增一个纯函数（放 `markdown_blocks.dart` 或新文件 `features/entries/entry_toc.dart`）：`extractHeadings(String body)` → `List<({int level, String text, int index})>`：复用 `splitMarkdownBlocks` 筛 `type == 'heading'`，正则 `^ {0,3}(#{1,6})\s+(.*)$` 取级别与文本，去掉尾部 `#`、去掉简单行内标记（`**`、`*`、`` ` ``、`[文字](url)`→文字），`level` 1–6 用于缩进；
2. 详情页正文上方（或标题区下方）放一个**折叠区块**：
   - 收起态只有一行：「目录 ▾」/「目录（N）」小字按钮，不占地方；
   - 展开态用缩进列表显示 `level` 层级（h1 顶格、h2 缩进 1 级…），点某项 `ensureVisible` 跳转，跳完可自动收起（手机上更省屏）；
   - 正文没有标题（`extractHeadings` 为空）时不显示入口；
   - 折叠状态用 State 字段 `_tocExpanded`（默认收起，避免反而占屏，和 B14/B16 的省屏思路一致）。
3. 与 B13 共用 `ScrollController`：B13 方案一本来就要给详情页 `ListView` 挂 controller，B17 跳转/后续“当前章节高亮”都可以用同一个，建议一起排期。

**方案二：AppBar 按钮 + 底部弹层/侧边抽屉**
- AppBar 加一个目录图标（`Icons.toc` / `Icons.list`），点开 `showModalBottomSheet` 展示可滚动目录（类似 `_showHistory`），适合标题特别多的长文；手机上比内联展开更省正文空间，但多一步点击、有浮层。
- 可与方案一并用：内联折叠作默认，AppBar 图标是快捷入口；或二选一，按真机观感定。

**方案三：编辑页也支持目录（建议后续，P2 或单列）**
- 编辑页 `_blocks` 里 heading 块可直接生成目录；但要点目录跳到块，需给每块挂 `GlobalKey` 或按块定位滚动；还要处理“编辑中正文变化目录刷新”“跳转后焦点是否切到该块”“和表格/图片块高度变化”等；成本明显大于详情页，等详情页版本验收后再看是否需要。

### 需要注意的点

- **标题序号与渲染顺序必须一致**：`MarkdownView` 里 `MarkdownBody` 的 `builders` 只会对真正被解析成标题的节点触发；而 `extractHeadings` 用 `splitMarkdownBlocks` 的规则（fence 优先、引用里不算）与之基本一致，但 Setext 标题（下一行 `===` / `---`）、缩进 4 格代码块里的 `#` 等边界要写单测对齐，避免目录项数量与 key 数量错位；
- **标题文字清洗**：`## **加粗** 标题` 渲染后是“加粗 标题”，目录显示文本要剥离行内标记，否则目录里会带 `**`；
- **重复标题/空标题**：用列表下标（第 N 个标题）做 key，不用文字做唯一键；
- **目录很长时**：内联展开可能又变成占屏大户，建议展开区限制最大高度（如 40% 屏高，内部可滚），或直接用方案二的弹层；
- **深色主题**：目录项文字颜色用 `AppColors` 现成 token（`ink/ink2/muted/accent`），别写死黑色；
- **测试**：新增 `extractHeadings` 的纯函数单测（多级标题、代码块里的 `#` 不算、引用里的 `#` 不算、行内加粗/链接、空标题、无标题）；widget 测试覆盖“无标题不显示入口、展开显示 N 项、点目录项后页面滚动到对应位置”（用 `Scrollable` offset 断言）；
- **和 B11/B3 的关系**：目录跳转用 `ensureVisible` 依赖标题 widget 的真实位置，所以不要求两页渲染一致；但空行/图片高度差异不影响详情页内部跳转的准确性（都在同一个 ListView 里）。

### 级别

**P1**（只做详情页；解析复用现有代码、UI 一个折叠区 + `ensureVisible`，1 天内可完成可验证）。
- 不是 P0：现有手动滑动可用，不是坏掉；
- 不是 P2：不涉及数据模型与协议，改动集中在 `markdown_view.dart`（可选参数）+ `entry_detail_page.dart`（目录区）+ 1 个纯函数和单测；
- 编辑页目录按方案三另算（P2 或等真机需要再加）。
- 建议顺序：可和 **B13（滚动记忆）** 放同一轮做（共用详情页 `ScrollController`），或排在 B13 之后；与 B14/B16 的省屏目标一致（目录默认收起）。

### 下一步建议

确认：① 详情页做「内联可折叠目录」还是「AppBar 图标 + 底部弹层」；② 目录默认收起还是默认展开（手机/平板是否区分）；③ 编辑页要不要目录（建议第一版不做）。确认后开分支改代码；本次仍只更新文档，未改代码。

## 十八、2026-12-29 追加反馈：B 站截图（`Screenshot_70` 目录）不能自动出现在选图页（B18）

### 现象

手机上用哔哩哔哩截图后，图片保存在名为 `Screenshot_70` 的目录；直接打开拾笺选图页经常看不到这些新图，去文件管理器找到这个目录后图片才出现。其他应用保存的截图/照片一般能直接看到。

### 根因分析（三个叠加方向）

1. **选图页只读系统媒体库索引（主因）**：`photo_picker_page.dart` 通过 `photo_manager` 的 `getAssetPathList(type: RequestType.image)` 列出相册和图片，底层查询的是 Android `MediaStore`。应用自己往某个子目录写文件、但没广播媒体扫描时，`MediaStore` 里就没有这些记录，选图页自然看不到；等文件管理器触发一次媒体扫描、把目录登记进 `MediaStore` 后才能看到。所以不是拾笺没刷新，而是“这个目录还没进系统索引”。
2. **`asset.file` 为空时被静默丢弃**：确认/提交选图时如果取不到 `asset.file`（未索引、无权限、已删除），当前实现会跳过这张图且不提示，用户只会觉得“选了没反应/图少了”。至少应该给出可见提示。
3. **Android 14 部分照片权限的影响**：`READ_MEDIA_VISUAL_USER_SELECTED`（“仅选择照片”）模式下系统只把用户勾选过的图片放进 `MediaStore` 结果里，选图页和权限弹窗之间的表现可能不一致；另外权限被拒/只给了部分照片时也会缺图。

### 级别

**P1**（高频路径受阻、有绕路办法：先去文件管理器打开目录触发扫描；不属于数据丢失类 P0）。

### 修复方向（按成本从低到高）

- **先做（小改）**：
  1. 选图页打开时/回到前台时主动刷新一次媒体列表，并在页面加一个“刷新/重新扫描”入口，给出 `Screenshot_70` 这类未索引目录的提示文案；
  2. 取 `asset.file` 失败时不再静默跳过，弹出或列表内提示“有 N 张图片无法读取/尚未被系统索引”；
  3. 检查并补齐 Android 13/14 权限请求与“仅选择照片”状态识别，漏权时提示去系统设置允许全部照片。
- **再评估（改动大一些）**：
  4. 通过原生通道对常见截图目录（如 `Pictures/Screenshot_70`、`DCIM/Screenshot_70`）调用媒体扫描，让未索引图片尽快进入 `MediaStore`；需先在真机上确认 B 站实际保存目录路径和 Android 版本，再决定是否加。
  5. 选图页保留“系统文件选择器”兜底入口，可直接从任意目录选图（不依赖 `MediaStore` 索引）。

### 验证路径

- 真机：用 B 站截图一张（保存到 `Screenshot_70`），不打开文件管理器，直接进拾笺选图页，分别验证“刷新/扫描后可见”“不可读时提示”“仅选照片权限提示”；
- 单测/Widget 测试：`asset.file` 为 null 时的提示、刷新按钮触发重新加载；
- 不为绕过索引而把整个磁盘目录漏洞写死，先确认真实路径与权限状态再动手。

### 下一步建议

先确认手机系统版本和 B 站截图实际目录，再按「小改」1–3 开分支实现并真机验证；本轮只补文档分析，未改代码。

## 十九、2026-12-29 追加反馈：希望增加一键复制全文按钮（B19）

### 现象

编辑页即时渲染按块编辑，选中文字时只能选中单个块，想把整篇内容复制出来很不方便，希望有一个快捷的一键复制按钮。

### 与 #17 / #7 的关系（2026-12-29 核对）

- 之前确实修过一次，但修的是 **#17「Ctrl+A 只选中当前行」**：8.3.3 → 8.4.0 在即时渲染里拦截 `SelectAllTextIntent`，按键盘 Ctrl+A 时切到原文并全选整篇（`entry_editor_page.dart` 的 `_selectAllBody`）。这解决的是外接键盘/电脑上的全选。
- 2026-12-28 的 `c3592a0` 又补了触屏路径：长按渲染块 → 切到原文模式并选中**当前这一块**（SnackBar 提示「已切到原文，可跨行选择、复制或剪切」）。它的设计目的是先帮你进原文态，再拖选区手柄扩展到别的块；**它不是「长按直接选中所有块」**。
- 所以触屏上“只能选一个块”仍然存在，对应总表 **#7「跨块选择/移动到」🚧 未做**（`feedback-analysis-20261227.md` 第 17 行明文记录）。之前如果汇报成“选中所有块已修好”是不准确的，准确说法是“Ctrl+A 全选已修；长按单块可进原文继续拖选”。文档原有 #17 写「✅」容易被误读，本轮已在总表补充说明。

### 归类和难度

**P1（体验增强，改动小，不是 P0，也不是 P2）**：现有路径仍可通过右上角「原文」进入整篇文本后全选复制，或长按某块进原文后拖选手柄，不会造成数据丢失或功能不可用，只是多步骤、不顺手。实现难度低，属于小改（1–2 个页面 + 测试），不需要改数据存储和渲染结构；无外部依赖，不属于需要单独立项的 P2。

**与 #7 分开定级**：`#7 跨块选择/移动到` 本身是 **P1（中等改造，需要跨块选区模型和交互设计）**；B19 只是用「一键复制全文」绕开复制整篇这个高频场景，不改变 #7 的跨块选择能力。两者都属 P1，但工作量不同：B19 小改， #7 是编辑器交互改造。

### 原因

- 即时渲染编辑器 `LiveMarkdownEditor` 是逐块渲染、逐块进入 `TextField` 编辑的架构；每次点进其中一块编辑时只能在该块内选择，长按块也只会切到该块的原文范围（`onSelectRange`）。
- 跨块拖选需要把编辑态从“单块 TextField”改成整篇可选择/可编辑的一体化交互，改动较大；**一键复制全文可以直接复用已有正文内容，不必改跨块选择机制**。
- 项目已有 `Clipboard.setData`（分享页复制 Markdown 时使用），直接复制正文原文即可保留空格、空行和 Markdown 标记。

### 修复方向

1. 在详情页顶栏或更多菜单、编辑页顶栏或更多菜单增加「复制全文」按钮；点击后把当前条目正文原文一次写入剪贴板，提示「已复制全文」。
2. 复制内容默认取正文原文（保留 Markdown 标记与换行）；是否包含标题可在实现时定，建议按钮文案写明「复制正文」或在菜单中区分「复制正文 / 复制标题+正文」。
3. 详情页用当前 `entry.body`，编辑页用实时 `_bodyController.text`，确保复制的是当前内容而不是旧版本。
4. 测试：分别验证详情页与编辑页点击按钮后剪贴板内容等于完整正文、空正文时给出提示、SnackBar 文案正确；再在真机/模拟器上实际点击一次确认。

### 边界

本轮只把需求与分级写入文档，暂不改代码；跨块拖选/整篇选择属于另一项独立交互改造，不和一键复制混在一起做。

### P0 / P1 / P2 划分口径（沿用 §八）

- **P0**：影响每天用、改动小、当天能做完并验证（多为阻断/数据错误/高频小修）。
- **P1**：明确要做、有方案，但需要体验设计或一两天完成（体验改造、跨块选择、分享重构等）。
- **P2**：改动大或前提不具备，需要单独立项（如整篇单 `EditableText` 架构重写、学习/工作分区）。

这是「影响面 + 改动成本」的合并口径，不是单纯按 bug 严重等级划分。B19 属于 P1 里偏轻的一项（改动量接近当天可做完），但因不是阻塞性故障、属于体验补齐，所以不放进 P0；又因无架构改造和外部依赖，不放 P2。

## 二十、2026-12-29 追加需求：传送保留历史与时间、手机标题标签区、电脑端适配、拖拽导入文档（B20–B23，只分析未改代码）

> 本轮只把需求、代码现状、验收标准和 P0/P1/P2 分级写入文档，**没有新建分支、没有修改任何代码**。四项都还没有登记并行占用；B20 改动最小，B21 会碰 `entry_detail_page.dart`（当前被 `fix/p1-top3` 占用），B22/B23 都会碰 `entries_page.dart` 与更多菜单，建议按下方顺序串行或等占用解除后再开 worktree。

### B20 条目传送到另一设备后保留更改历史与原始更新时间

**用户现象与需求**：条目在本机修改过（例如早上 6:05 最后一次修改），8:00 通过「发送到附近设备」传到另一台设备，接收端希望：
- 页面上显示的最新更新时间仍是 **6:05**，而不是收到/导入时的 8:00；
- 「编辑历史」里的记录完整保留（次数、每次时间、字数变化等），不要求把两台设备各自更早的历史做合并。
- 之前的旧包如果没带历史，接收端可以显示为空历史，但原始更新时间仍应尽量保留。

**代码证据（根因已确认）**：
- `flutter_app/lib/data/share/entry_share.dart`
  - `EntrySharePayload` 目前只序列化 `title/body/category/tags/createdAt/updatedAt` 六个字段，**没有 `history`**（`:14-53`）；
  - `toEntry()` 第 94 行写死 `updatedAt: importedAt`，第 95 行写死 `history: const []`，所以即使发送端有历史和 6:05，接收端也一定变成导入时间和空历史；
  - `tryParse` 已经会读 `updatedAt`，只是 `toEntry` 没用它。
- 接收链路：`features/nearby/nearby_page.dart:273` 用 `EntrySharePayload.writeTempFile(entry)` 写包；`state/session_controller.dart:565-580` 的 `importSharedEntries` 调 `payload.toEntry()` 后保存，没有别处补历史。
- `EntryHistory` 本身已有 `toJson/fromJson`（`data/models/entry.dart:5-31`），字段是 `at/delta/size/first`，可直接复用。
- 注意范围：这里只指应用内「附近设备发送条目」的 `.shijian-entry` 包。系统分享面板/复制 Markdown 是纯文本，天然带不了历史；资料原文件传输也不是条目历史。不要把三者混为一个需求。

**建议改法**：
1. `EntrySharePayload` 增加可选 `history` 列表（数组，元素用 `EntryHistory.toJson()`）；为兼容旧版本，建议保持 `version: 1` 并允许缺省 `history`（旧接收端会忽略新字段，新接收端读到缺省字段按空列表），不建议直接升 version 导致旧包/旧端不认。
2. `toEntry()` 改为 `updatedAt: updatedAt`（仅当解析失败时才回退到 `importedAt`），并原样带上解析出的 `history`；`createdAt` 保持现状。
3. 解析 `history` 时逐项容错：无效项跳过，不要让整个包解析失败。
4. 接收端导入后如果历史为空但确实来自旧包，不伪造一条“导入时编辑”，保持空历史即可（避免再次把传送记成编辑）。

**影响范围**：`data/share/entry_share.dart`、`state/session_controller.dart`（只在需要兼容兜底时小改），以及 `test/` 下分享相关单测；不改数据库 schema。

**验收标准**：
- 单测：用固定时间 `createdAt=2026-12-29 05:00`、`updatedAt=2026-12-29 06:05`、2 条 `EntryHistory` 构造 `Entry`，序列化再解析后 `toEntry()`，断言 `updatedAt` 仍为 06:05、`history` 长度和每条 `at/delta/size/first` 完全一致；
- 兼容单测：构造没有 `history` 的旧 JSON（version 1），断言仍能导入，`updatedAt` 保留原值、`history` 为空；
- 控制器/导入测试：`importSharedEntries` 保存后的条目在列表中显示 06:05（不是测试当前时间），详情页显示「编辑 2 次」；
- 页面验收：两个设备互传一条已多次编辑的条目，接收端详情页时间与发送端一致，点开编辑历史逐条对照；再传一条从未编辑的旧包，确认不崩、不谎报编辑次数。

**分级：P0**。属于数据正确性（传过去后历史和修改时间失真），改动集中在 1 个序列化类 + 1 处调用，带测试当天可完成并验证；按 §八 口径属于“数据错误 + 小改”。风险低，主要注意旧包兼容和空历史不伪造。

### B21 手机详情页标题上方的元信息/标签区留空、不美观

**用户现象与需求**：手机上条目标题是「AAA」时，标题上方如果没选分类/标签，会留出一块空空的区域；标签的呈现方式也不好看。希望：
- 未选分类/标签时，**标题上方不要保留空占位或多余留白**；
- 标签以更清晰、紧凑的形式显示在标题附近（已选时可见；未选时不硬塞「标签」占位按钮）；
- 仍能从详情页方便地添加/修改分类和标签，不牺牲原有点击入口。

**代码证据（当前 8.5.1）**：
- `flutter_app/lib/features/entries/entry_detail_page.dart:332-357`：详情页正文顶部是一个 `Wrap`，**无论是否选择都渲染三个 `_MetaPill`**：分类（空时显示「未分类」）、标签（空时显示「标签」）、更新时间；随后 `SizedBox(height: 18)` 再显示 27px 标题（`:358-368`）。
- 窄屏（360/390）下「未分类」+「标签」+完整日期往往换行，导致标题「AAA」上方出现一到两行占位胶囊 + 18px 间距，视觉上就是“空一块”。标签即使已选，标题上方也只显示「标签 N」，真正的 `#tag` 标签块在正文末尾（`:502-530`），与标题区割裂；未选时标题上方仍有一个无内容的「标签」按钮。
- 列表卡片 `entry_card.dart` 的分类/标签/时间布局是另一套样式，和详情页不一致；编辑页 B16 已做手机端头部收起（`entry_editor_page.dart` 的 `_buildHeader`），但详情页头部没有对应整理。

**建议方向（体验设计，不作为唯一方案）**：
1. 详情页顺序调整为「标题 → 元信息行 → 分隔线 → 正文」：分类、更新时间放在标题下方的一行紧凑信息里；已选标签以 `#tag` chip 紧跟标题/元信息行显示。
2. 未选分类：不显示「未分类」占位（或只在编辑入口里提示）；未选标签：不显示「标签」占位，也不保留空行。
3. 添加/修改入口仍然可达：保留标题下方或「更多」里的编辑入口，或在元信息行放轻量的「+ 标签 / + 分类」按钮（未选时才出现，且不占大块高度）。
4. 手机与平板/桌面都可接受：手机优先紧凑，平板/宽屏不因改动出现过大空白；标签很多时自动换行且不遮挡标题。

**非目标**：不重做整个详情页排版，不改条目数据模型，不动 B16 编辑页头部收起逻辑；如真机核对发现用户指的是编辑页上方的摘要行，则把「未选时不显示空摘要」并入本条一起处理。

**影响范围**：`features/entries/entry_detail_page.dart`（**当前被 `fix/p1-top3` 占用，必须等它合并后再改**），必要时同步 `entry_card.dart` 的标签样式和 widget 测试；不改数据库。

**验收标准**：
- Widget 测试 360×640 与 390×844、820×1180：标题为「AAA」且无分类、无标签时，标题上方不出现“标签”占位胶囊，标题距页面顶部不再多出一整块空白（可用标题顶部 y 坐标或控件数量断言）；
- 有 1–3 个标签时，详情页标题附近显示 `#tag` chip，点分类/标签入口仍能打开选择弹层；
- 长标题 + 多标签换行不重叠、不截断按钮；深色主题下颜色正常；
- 回归：原有详情页任务勾选、滚动记忆（B13）、目录（B17）和编辑入口测试仍通过；手机/平板两档截图对比改前改后。

**分级：P1**。不属于功能坏掉或数据丢失，是手机高频页面的视觉/信息层级优化；改动集中在详情页头部一个区块 + 测试，约半天到 1 天，属于“明确要做、需要一点体验设计”的 P1，不是 P0，也不需要 P2 立项。

### B22 电脑端（Windows）界面像手机直接搬过去，缺少桌面适配

**用户现象与需求**：Windows 电脑端用起来像把手机界面原样放大：底部导航、单列窄内容、鼠标和键盘不顺手。希望电脑端按桌面习惯做适配，至少让常用操作在宽屏上自然、不憋屈；不是要求另做一套完全不同的应用。

**代码证据（当前 8.5.1）**：
- `flutter_app/lib/features/shell/app_shell.dart:76-86`：无论窗口多宽都用 `bottomNavigationBar: _BottomBar(...)`，桌面也是底部三个 Tab，没有侧边导航/菜单栏；
- 各主页面统一 `ConstrainedBox(maxWidth: 760)` 居中：`entries_page.dart:135`、`entry_detail_page.dart:326`、`calendar_page.dart:116`、`me_page.dart:161`、`backup_page.dart:196`、`inbox_page.dart:209` 等，1280/1920 宽屏两侧大量空白，仍是手机单列；
- `entry_editor_page.dart:1090` 只按 `shortestSide < 600` 区分手机/平板，没有桌面分栏或桌面编辑布局；
- Windows 窗口：`windows/runner/main.cpp:29` 初始 `1280×720`，未见最小窗口尺寸、窗口位置/大小记忆或桌面菜单；
- 依赖里没有桌面窗口管理/拖拽包（`pubspec.yaml` 仅 `file_picker/open_filex/path_provider` 等），也没有桌面快捷键（新建/搜索/保存/返回）、右键菜单、悬停/焦点样式；横向工具栏在桌面用鼠标拖动也不顺手（文档 §二 已提到 `PointerDeviceKind.mouse` 未加入拖拽）。

**需求拆分（建议分两档，避免一次性铺太大）**：

**P1「桌面基础宽屏版」先做（1–2 天）**：
1. 宽度断点：窗口宽度 ≥ 900 时，主导航从底部栏改为左侧 `NavigationRail`/侧栏；< 900 保持现有底部栏（手机/平板不变）。
2. 宽屏内容不再死卡 760：条目列表可放宽到 1000–1200 或桌面双栏（左列表 + 右详情/占位）；详情页保持舒适阅读宽度但整体居中于可用区域，不出现大片无意义空白。
3. 鼠标可用性：滚动区域在桌面显示滚动条；工具栏/横向列表支持鼠标拖动（`ScrollConfiguration` 加 `PointerDeviceKind.mouse`）或提供左右箭头；按钮有 hover/focus 反馈。
4. 基础桌面快捷键：`Ctrl+N` 新建条目、`Ctrl+F` 搜索、编辑页 `Ctrl+S` 保存、`Esc` 返回/取消（注意不要抢文本框里的 `Ctrl+A/C/V`）。
5. Windows 窗口：设置合理最小尺寸（防止拖到很窄布局溢出），启动尺寸保持 1280×720 或更大；可选记住上次窗口大小。

**P2「深度桌面化」后续单独立项**：
- 顶部菜单栏（文件/编辑/视图/帮助）、右键上下文菜单、列表+详情+编辑双栏/三栏布局、拖拽文件到窗口导入（与 B23 联动）、多窗口/标签页、完整键盘导航与快捷键自定义等；
- 这些牵涉信息架构和多页面联动，不能塞进一次小修里。

**非目标**：不改数据模型/同步协议，不做独立桌面技术栈，不重做视觉风格（保持 A1 清爽风格和现有配色）；手机/平板布局不倒退。

**影响范围**：`features/shell/app_shell.dart`、`entries_page.dart`、`entry_detail_page.dart`、`entry_editor_page.dart`、`calendar_page.dart`、`me_page.dart` 等页面的外层 LayoutBuilder/宽度约束，`windows/runner/main.cpp`（窗口尺寸），新增桌面快捷键与布局测试；会与 B21/B23 共用页面文件，必须排好先后或分 worktree 只读协调。

**验收标准**：
- Widget 布局测试覆盖 390×844（手机）、820×1180（平板）、1280×800、1440×900（桌面）：桌面宽度显示侧边导航、不显示底部栏；页面无 RenderFlex overflow；主要按钮/文字不被截断；
- Windows 实机：1280×720 与最大化下检查条目列表、详情、编辑、日历、我的；鼠标滚轮/拖动、滚动条、快捷键逐项可用；文本框内 `Ctrl+A/C/V` 不被全局快捷键抢走；
- 手机/平板回归：底部导航仍正常，B13/B16/B17 等现有布局测试通过；深色主题正常。

**分级：整体 P2；建议先拆 P1「桌面基础宽屏版」落地**。理由：
- 不是 P0：不影响核心数据与每日基本使用，且跨多个页面，不属于当天小修；
- 直接按整个“电脑端适配”做是 P2（信息架构 + 多页面 + 平台输入/窗口/菜单，需单独立项和独立验收）；
- 但其中“侧边导航 + 宽屏宽度 + 鼠标/滚动 + 4 个基础快捷键 + 最小窗口尺寸”边界清楚、1–2 天可验证，可作为 P1 先交付，再决定是否做 P2 深度桌面化。

### B23 电脑端拖拽导入文档；Markdown 生成普通条目，其他格式仍作为资料并在「更多 → 在其他应用打开」

**用户现象与需求**：
- 电脑端希望能把文件直接拖进应用窗口导入（不用每次点附件按钮再翻文件选择器）；
- 导入 Markdown 文档时，按以前老版本的样子生成**普通条目**（标题 + 正文 Markdown 渲染），不是只有一个空正文 + 资料附件的“资料条目”；
- 非 Markdown 格式（如 PDF、DOCX、图片等）仍按资料文件处理，保留原件，通过系统默认应用打开；
- 条目「更多」菜单里增加「在其他应用打开」，方便对非 Markdown 文件直接调外部程序打开（不用先点进详情找关联资料按钮）。

**代码证据（当前 8.5.1）**：
- 入口：`features/entries/entries_page.dart:84-101` 的 `_pickFiles()` 调 `FilePicker.pickFiles()`（无类型过滤），随后 `session.importFiles(paths)`；
- 导入逻辑：`state/session_controller.dart:536-562` 的 `importFilesDetailed()` 对所有文件一视同仁：`FilesController.importPaths()` 复制原件进资料库，然后创建一条 `Entry(id: 'file_${file.id}', title: file.name, body: file.note（空）, linkedFileIds: [file.id])`，所以现在导入 `.md` 也只是空正文的资料条目，**不会读取 Markdown 内容**；
- 外部打开能力已经有基础：`state/files_controller.dart:117-126` 的 `open(file)` 用 `open_filex` 调系统应用；`entry_detail_page.dart:409-435` 的关联资料按钮已经在调用它；但 `widgets/entry_more_menu.dart:43-75` 只有置顶/编辑/分享/编辑历史/模板/删除，**没有「在其他应用打开」**；
- 拖拽：`pubspec.yaml` 没有 `desktop_drop` 等拖放入口，Windows 端目前只能点按钮选文件。

**建议方案**：
1. **拖拽入口（Windows 桌面）**：在应用主界面（至少条目页）包一层 `DropTarget`（可引入 `desktop_drop`，或原生 Windows 拖放通道），文件拖入窗口时显示“松开导入”提示层，松手后拿到本地路径列表；与现有附件按钮共用同一个导入函数，支持多文件、混合格式；非 Windows 端不显示拖拽提示，按钮路径不变。
2. **按扩展名分流导入**：
   - `.md` / `.markdown`（建议同时把 `.txt` 当纯文本入口可配置；先按用户原话只保证 Markdown）：以 UTF-8（失败时可尝试常见编码/替换非法字符）读取文本；大小做上限保护（如 1–2MB，防止误拖大文件卡顿）；标题取文件名去掉扩展名（或正文第一个 `#` 标题，二选一定文档/测试）；正文就是文件内容；创建普通 `Entry`（`linkedFileIds` 为空，正常进入列表/详情渲染，历史记录按现有新建逻辑）；是否额外保留一份原件作为资料可先不做，避免重复条目。
   - 其他格式：保持现有行为——复制进资料库 + 生成关联资料的条目；不解析正文。
3. **「更多 → 在其他应用打开」**：`EntryMoreMenu` 增加可选动作（如 `showOpenExternal` + `onSelected('open_external')`），当条目有关联资料（`linkedFileIds` 非空且原件存在）时显示；点击调用 `FilesController.open()`（已有 `OpenFilex.open`），Windows 用默认关联程序打开，手机走系统选择器；无关联资料/无可用应用时隐藏或给出明确错误提示，不崩溃。
4. 混合拖入多个文件时汇总提示：「已导入 X 篇文档、Y 份资料；失败 Z 个（原因）」；单个失败不影响其余；重复拖同一文件可正常生成新条目（是否去重后续再定）。

**影响范围**：`pubspec.yaml`（新增桌面拖拽依赖，若采用 `desktop_drop`）、`features/entries/entries_page.dart`（拖拽监听/提示层）、`widgets/entry_more_menu.dart` 及列表/详情调用处、`state/session_controller.dart` 或新增导入分流工具、`state/files_controller.dart`（复用 `open`）、Windows 构建配置（验证插件注册）与对应测试。**当前 `entries_page.dart` 未登记占用，但和 B22 的桌面布局会重叠；`entry_more_menu.dart` 可能和后续 B21 详情页调整相邻，开工前先登记 worktree。**

**验收标准**：
- Windows 实机：从资源管理器拖入 1 个 `.md`、1 个 `.docx`、1 个 `.pdf`（可一次混拖）到拾笺窗口：`.md` 生成普通条目，标题为文件名去后缀/约定标题，正文完整且图片/表格/标题等 Markdown 正常渲染；`.docx/.pdf` 生成资料条目，正文为空并带关联资料；
- 点非 Markdown 条目的「更多」能看到「在其他应用打开」，点击后系统默认应用打开原件；无可打开应用/原件丢失时给 SnackBar 错误，不崩溃；
- 拖入空文件、超大文件、非 UTF-8 文件、取消拖拽、拖到窗口外不崩溃且有提示；按钮选择导入路径回归正常；
- 自动化：导入分流单测（扩展名、标题/正文提取、非法字节/空文件）、`EntryMoreMenu` widget 测试（有关联资料才显示该项，点击回调正确）、拖拽提示层 widget 测试（用假路径列表注入，不依赖真实 Windows 拖放）；Windows 构建/安装包回归验证插件可用；
- 页面回归：条目列表、详情页关联资料按钮、Inbox 接收文件导入不受影响。

**分级：P1**。是明确的新增能力，范围集中在导入分流 + 拖拽入口 + 一个菜单项，正常 1–2 天可完成并验证；不是 P0（现有按钮选文件 + 详情页关联资料打开仍可用，不涉及数据错误）；也不是 P2（不需要改数据库结构或桌面整体架构，桌面拖拽插件是局部接入）。注意两点风险：① 新增 Windows 插件后必须重新构建安装包并在 Windows 上实测拖放，不能只跑 Dart 单测；② 若 B22 的桌面布局同期进行，两者在 `entries_page.dart` 上会有冲突，建议 B23 排在 B22 基础宽屏版合并之后，或明确只由 B23 改该文件、B22 等其合并。

### 本轮四项的建议顺序

1. **B20（P0）** 先做：数据正确性 + 改动最小，不碰当前被占用的详情/编辑器文件；独立 worktree 可直接开工；
2. **B21（P1）** 等 `fix/p1-top3` 合并后做：详情页头部与标签样式，和 B13/B17 同文件必须串行；
3. **B23（P1）** 可与 B21 并行（文件不重叠时），但若 B22 已占用 `entries_page.dart` 则等 B22 基础版合并；
4. **B22（P2 整体，P1 基础版）** 最后或单独立项：先做左侧导航 + 宽屏布局 + 鼠标/快捷键，深度桌面化留到下一轮。

以上只更新状态文档，未修改代码、未创建新 worktree（当时的状态记录已迁移到 `docs/feedback-status.md`）。

## 二十一、2026-12-29 追加需求：日历热力图改成纯圆形相对色块（B24，只分析未改代码）

**用户现象与需求**：
- 日历里“过去每天写了多少条”的热度，希望直接做成**热力图形式**：每天一个**同样大小的圆**，只用**颜色深浅**表示相对热度，不需要显示具体条数；
- 现在有的日期下面带数字、有的没有，带数字的看起来比没数字的“高出来一截”，整行不齐、显乱，而且数字本身也没提供多少有用信息；
- 现在格子是**圆角矩形**，里面又套一个**深色圆形/胶囊**，不好看；
- 希望去掉数字和“圆角矩形 + 内嵌深色块”的样式，改成干净的圆形热力图；这仍只是分析和写入文档，先不改代码。

**代码证据（当前 8.5.1）**：
- `flutter_app/lib/features/calendar/calendar_page.dart:120-135`：按 `entry.updatedAt` 的日期分桶统计每天条数，月度汇总与选中日列表也基于这套 `byDay`；日历热力数据来源不用改。
- `:372-397` 的 `_MonthCard`：`GridView.builder` 7 列、`mainAxisExtent: 48`，把 `counts[key] ?? 0` 传给 `_DayCell`。
- `:404-477` 的 `_DayCell`：
  - 外层是 `Material(color: selected ? AppColors.blueFill2 : Colors.transparent, borderRadius: 12)` + `Container(borderRadius: 12)`，即圆角矩形底；
  - 内部 `Column` 先放日期数字（13px），`SizedBox(height: 4)`，**仅当 `count > 0` 时才追加**一个 `Container`（`minWidth: 14`、`borderRadius: 999`、`accentSoft` / 选中时 `accentDeep` 背景）+ 数字 `Text('$count', fontSize: 9)`；
  - 所以 0 条和 >0 条的 `_DayCell` 内部子节点数量与总高度不同，`Column(mainAxisAlignment: center)` 让有数字的日期内容更“满/更高”，视觉上不齐；圆角矩形 + 内嵌胶囊/深色块叠加，正是用户觉得难看的原因。
- 头部「本月 X 条 · Y 天有改动」与选中日下方「N 条」列表仍保留精确数字，不在本次“去掉日历格子里的具体条数”范围内。

**目标（按用户口径）**：
1. 每个日期都渲染一个**固定直径的圆**（建议 26–30px，居中放在 48px 格子里），0 条也画一个最浅档的圆，不出现空白格或大小不一。
2. **只用颜色深浅表达相对热度**：按当月（当前筛选后可见数据）的最大条数归一化，分 4 档热度 + 1 档零值；同一个月里条数越多颜色越深，跨月不要求固定绝对阈值。若整月都是 0 条，全部为最浅档。
3. **圆内不显示任何条数数字**，也不在圆旁边/下方加数字徽标；日期数字放在圆内或圆上方需保持每个月排布整齐——推荐日期数字仍居中显示在圆内（同一字号/字重，仅靠颜色深浅表达热度），或者日期数字放圆外固定位置、圆单独在下方；两种都必须保证所有格子的圆大小一致、基线一致、无额外高度差。
4. **去掉圆角矩形底 + 内嵌深色圆形的叠加**：每个日期只有一个圆形热力块；选中态/今天用圆环描边（如 `Border.all` / 外圈 2px accentDeep 或 accent）区分，不把整格变成圆角矩形，也不在圆里再套一个深色实心圆。
5. 点击某天仍选中并在下方显示当天条目列表，拖动/切月/筛选行为不变；颜色使用 `AppColors` 现成 token，深色/浅色主题都要可读。
6. 如考虑无障碍，可在 `Semantics` 里保留“几月几日，N 条”的读屏标签，但**界面上不显示数字**。

**非目标**：不改“按 `updatedAt` 统计”的口径，不改筛选/选中日列表/月度汇总文字，不改数据库或日历外页面；不做 GitHub 贡献图那种跨年长条（本次只针对现有月历）。

**影响范围**：仅 `flutter_app/lib/features/calendar/calendar_page.dart` 的 `_MonthCard` / `_DayCell` 及新增的热度分级纯函数（可放在同文件或 `core/utils` 便于单测），以及对应 widget 测试；文件当前未被 `fix/p1-top3` / `fix/p1-photo` 占用，可与 B20 并行（不同 worktree、不同文件），但开工前仍按文档登记占用。

**验收标准**：
- 单测：固定输入 `{0: 0, 1: 1, 2: 2, 3: 5}`、当月最大 5，断言颜色档位单调加深且 0 条为最浅档；整月全 0 不除零/不报错；
- Widget 测试（360×640 与 820×1180）：所有日期格子的圆尺寸完全一致（取 `Key` 或 `Finder` 断言 Size），0 条与有记录日期的格子中心 y 坐标一致、无高低错位；格子内不出现条数文本（例如设 5 条时 `find.text('5')` 不在日历网格中），但日期数字仍在；
- 选中态：点某天后该日只出现圆环/描边高亮，不出现圆角矩形底 + 内嵌深色圆；今天与选中的区分清楚，选中后下方列表条数与内容正确更新；
- 切换上/下月、点「今天」、切分类/标签筛选后，热力颜色按当月数据重新归一化；深色主题下零值和最深档可区分；
- 页面验收：手机真机或模拟器截一张有 0/1/2/多条分布的月份图，人工核对整月圆点排列整齐、无数字徽标、无圆角矩形套圆。

**分级：P1（偏轻，预计半天）**。不是 P0：只是日历视觉呈现优化，不影响查看/选择/数据正确性；也不是 P2：只改日历一个页面 + 一个分级函数和测试，不涉及数据结构或跨页面架构。与 B20 互不冲突，可并行；比 B22（桌面适配）和 B23（拖拽导入）更小，建议排在 B20 之后优先做。

<<<<<<< HEAD
## 附录 A、2026-12-29 当前实现核对：关联资料入口、Word/PDF 导入与正文内嵌套引用（#25，仅分析）

> 本节按 `v8.6.0` 覆盖重发现状核对，只更新文档，**未改代码**。状态登记见 `docs/feedback-status.md` 的 B21/B23 说明与 #25。

### A.1 为什么现在看起来「关联资料」没有了、也找不到添加入口

结论：**「关联资料」功能还在运行，没有被删除；§4「停用关联资料改正文内引用」只是 P2 设计、未实施。** 现在看起来像没有了，是两处 UI 变化叠在一起：

1. **详情页只在已有资料时显示，空的时候没有添加入口**（`flutter_app/lib/features/entries/entry_detail_page.dart:640-702`）：
   - 已有 `linkedFileIds` 时，在元信息下方显示资料按钮（点击用系统应用打开原件）和「关联资料 N 篇」；
   - 没有资料时，整段 `if (entry.linkedFileIds.isNotEmpty)` 不渲染；同页给分类和标签都做了「添加分类 / 添加标签」胶囊（`:611-629`），但**没有「添加资料」胶囊**，所以详情预览页没法直接给当前条目挂资料。
2. **手机编辑页的标题信息区默认收起**（`flutter_app/lib/features/editor/entry_editor_page.dart:69, 833-929`）：
   - `_headerCollapsed ?? isPhone`，`isPhone = shortestSide < 600`（`:1129`），手机进入编辑页只看到标题输入框 + 右侧展开箭头（key `header-toggle`）；
   - 点箭头（或点收起态摘要行「未分类 · 标签 0 · 资料 0」）展开后，才出现「分类 / 标签 / 关联资料」三个胶囊；平板/电脑默认展开；
   - 当前唯一能直接给条目添加关联资料的入口在这里：编辑页 → 展开标题信息 → 点「关联资料」胶囊 → 底部弹层「关联资料」（`:661-823`）→ 勾选已有资料，或点「从本机添加」选文件 → 「完成」→ 保存条目。
3. **首页顶栏回形针不等于「关联到当前条目」**：条目列表右上角的回形针按钮（`entries_page.dart:358-361`，tooltip「导入文件」）和 Windows 拖入窗口（B23）共用 `importDocumentsDetailed`（`session_controller.dart:564-630`）：
   - `.md` / `.markdown`：读取正文，创建普通条目；
   - Word / PDF / 图片等其他格式：复制进资料库 `files`，同时生成一条 `id = file_<fileId>`、正文为空、`linkedFileIds: [fileId]` 的**独立资料条目**；
   - 它不会把文件挂到某条已有笔记下。
   - 另外，在编辑页「关联资料 → 从本机添加」走的也是 `importFilesDetailed`（`session_controller.dart:536-562`），所以会同时进资料库并生成对应的 `file_*` 资料条目，再把 fileId 加入当前条目的 `_linkedFileIds`。
   - 条目卡片只在 `linkedFileIds` 非空时显示回形针计数（`entry_card.dart:125-153`）。

因此，当前实际操作路径是：**打开某条笔记 → 编辑 → 点标题右侧向下箭头展开 → 点「关联资料」→ 从本机添加/勾选 → 完成 → 保存**。详情页暂无直接添加入口，这是现状而非功能被移除。

### A.2 Word/PDF 独立导入 + 外部打开是哪个版本实现的，为什么手机 8.6.0 没有

- **实现版本：8.6.0 覆盖重发版**。代码提交是 `26451a0`（`feat: 完成剩余体验修复（B7/B10/B12/B15/B20-B24）`），合入后 `v8.6.0` 标签当前指向 `3dea20b`（`merge: 覆盖发布 8.6.0（剩余 B 项与反馈状态总表）`）。
- **为什么手机上的 8.6.0 没有**：版本号故意保持 `8.6.0` 不变，用新构建产物**覆盖了 GitHub Release `v8.6.0` 的安装包**。在原 8.6.0（PR #53，含 B17/B18/B19/B13 等，不含 B23）之后，手机如果装的是旧 APK、或没有重新下载覆盖重发后的 `quizbook.apk`，版本显示仍然是 8.6.0，但里面没有 B23 的导入分流与「在其他应用打开」。而且应用内「检查更新」按版本号比较，`8.6.0 == 8.6.0` 会显示已是最新，不会提醒你覆盖更新。需要手动重新下载当前 Release `v8.6.0` 的 APK 覆盖安装；安装后可见：条目页右上角回形针「导入文件」、导入 Word/PDF 生成资料条目、该条目三个点「更多」出现「在其他应用打开」。
- 原文档中的 B23 确实就是「非 Markdown 格式作为资料文件保存 + 外部打开 + 更多入口」，不是另一个未做的需求；代码核对它支持的入口包括移动端回形针「导入文件」、Windows 拖拽和编辑页关联资料弹层里的「从本机添加」。

| 用户想要的能力 | 原文档是否已有 | 当前程序实际状态（8.6.0 覆盖重发） |
| --- | --- | --- |
| 导入 Word / PDF 等其他格式，作为独立文件保存，不强行转 Markdown | **有**：B23 | 已实现：回形针「导入文件」、Windows 拖拽、编辑页「从本机添加」都会保留原件；生成资料库文件和 `file_*` 资料条目（或挂到当前条目） |
| 在「更多」菜单里通过其他应用打开非 Markdown 文件 | **有**：B23 | 已实现（列表卡片 `entry_card.dart:85-96`、详情页 `entry_detail_page.dart:523-537`） |
| 在编辑正文时，通过工具栏按钮插入指向本设备其他文档的可点击内部链接，选择时支持搜索/分类标签筛选并可在详情页点击跳转 | **没有独立项**；§4「正文内引用」设计里有 `shijian-entry://<entryId>` / `shijian-file://<fileId>` 语法和点击跳转方案，但 §4 整体未实施，本次把这块拆出为 #25 | **已在 `feat/p1-batch@6556479` 实现（待合并）**：工具栏「更多」新增「插入文档」；新增选择页 `EntryLinkPickerPage`（搜索标题/正文/分类/标签 + 分类筛选，排除当前条目）；插入 `[标题](shijian-entry://<id>)`；`MarkdownView` 识别内部 scheme，详情页与编辑页渲染态点击可跳转并返回，失效目标提示；`shijian-file://` 资料链接与 §4 迁移仍未做 |
| 真正的「嵌套文档」（在正文内展开显示另一个文档全文） | **没有**：原文档没有任何内联嵌套/子文档设计 | 未实现；用户已澄清要的是「可点击跳转的内部文档链接」，不是内联展开全文，因此不作为 #25 范围 |

**结论**：原来的 B23 已经覆盖「非 Markdown 独立导入 + 外部打开」；用户这次澄清的「嵌套文档」实际是**工具栏插入本设备文档内部超链接 + 搜索/筛选选择器 + 点击跳转**，原文档只有 §4 里的部分设计、没有独立项，现整理为 #25。

### A.3 #25：工具栏插入文档内部链接（搜索/筛选选择器 + 点击跳转，P1）

**用户澄清后的需求**：
- 在编辑正文的工具栏增加「插入文档」按钮；
- 点击后选择一个本设备上的文档（不是外部网址），选择界面类似分享页：支持关键词搜索、分类/标签等筛选条件，单选一个目标；
- 选中后插入一条内部超链接，正文渲染后可以点击；点击后跳转到目标条目的详情页（能返回）；
- 与普通外部超链接区分：外部链接继续用浏览器打开，内部文档链接走应用内跳转；
- 注意：用户已明确不是「在正文内展开另一个文档全文」；Word/PDF 仍是独立资料文件，不在正文内解析/编辑其内容。

**当前代码与可复用点**：
- 工具栏：`features/editor/markdown_toolbar.dart` 已有 `link`（外部链接）等 15 个工具；可新增独立工具（如 `id: 'docLink'`、label「插入文档」、图标 `Icons.article_outlined` 或 `Icons.note_add_outlined`），不改已有用户保存的工具顺序（未保存的新 id 会自动补到末尾）。
- 选择器：`features/share/share_page.dart` 已有分享选择页（应用内条目列表、搜索、分类/标签筛选、多选）；可抽出可复用的选择列表核心，供分享多选和 #25 单选（排除当前条目，显示标题/摘要/分类/标签/更新时间）。
- 现有设计：`docs/feedback-analysis-20261227.md` §4 已给出内部链接语法与点击方案：条目用 `[标题](shijian-entry://<entryId>)`，资料用 `[文件名](shijian-file://<fileId>)`；`MarkdownView.onTapLink` 需新增内部 scheme 分支（`widgets/markdown_view.dart:156-164` 当前统一 `launchUrl` 外部浏览器）；`MarkdownEditing` 已有在光标处插入/包裹文本的工具函数，可新增插入内部链接的小工具。
- 详情跳转：复用 `EntryDetailPage(entryId: ...)` 路由；资料文件链接调用 `FilesController.open(file)` 用系统应用打开；失效目标（已删/已进回收站/资料丢失）给 SnackBar 提示，不崩溃。

**建议方案（最小可用版）**：
1. **语法只增不改**：正文写入 `[文档标题](shijian-entry://<entryId>)`，不替换现有 `linkedFileIds` 和「关联资料」胶囊，不改数据库结构、不迁移旧数据（是否逐步停用关联资料仍按 §4 的 P2 另行决定）。
2. **工具栏入口**：新增「插入文档」图标按钮（和外部「链接」图标区分），点击弹出全高/半屏选择页；顶部搜索框（匹配标题/正文/分类/标签，复用 `EntriesController` 或分享页的过滤逻辑）+ 分类/标签筛选；只允许单选，排除当前正在编辑的条目；列表项显示标题、摘要、分类/标签、更新时间；点击即选中并关闭。
3. **插入位置**：即时渲染态插入到 `_activeBodyController` 当前光标处，原文模式插入到 `_bodyController` 光标处；不在编辑态时插入到正文末尾并切到原文/定位光标（与现有工具栏工具行为保持一致）。
4. **渲染与点击**：`MarkdownView` 增加 `onOpenEntry` / `onOpenFile` 或内部 scheme 回调；详情页与编辑页渲染态遇到 `shijian-entry://` 时 `Navigator.push(EntryDetailPage(entryId: ...))`；其他链接仍走外部浏览器。内部链接在视觉上沿用现有链接样式，但可加一个小文档图标/前缀区分（不改变 Markdown 原文）。
5. **跳转与返回**：详情页返回后回到来源编辑页；连续跳转复用现有路由栈；删除/缺失目标显示明确提示，不误跳空白页。
6. **传送边界**：`EntrySharePayload` 不带目标条目/资料（`data/share/entry_share.dart:12-13,102-113` 已写明），正文中的内部链接文本会随正文发送，但接收方点击时目标不存在，应提示「链接指向的文档不在本机」；后续若要做附带引用目标随包发送，属于更大的协议扩展，不在最小版内。

**级别建议：P1**。范围是「一个工具栏按钮 + 可复用搜索/筛选选择器 + 内部链接渲染/跳转」，不改数据库/同步协议、不迁移旧数据、不删除现有关联资料；正常 1–2 天可完成并加测试。§4 中「停用关联资料、旧数据迁移、跨端引用携带」的部分仍保持 P2，不混入本轮。

**验收标准**：
- 编辑页工具栏出现「插入文档」入口（和外部「链接」区分清楚），点开选择页有搜索框和分类/标签筛选；列表不出现当前正在编辑的条目；搜索/筛选后列表正确过滤；
- 选中后正文当前光标处插入 `[标题](shijian-entry://<id>)`；即时渲染态与原文模式插入位置都正确，保存后正文保留该文本；
- 详情页和编辑页渲染态中该链接可点击，点击后进入目标条目详情页，返回能回到原页面；目标被删除/不存在时提示且不崩溃；普通 `https://` 链接仍用外部浏览器打开；
- 选择器样式与分享页一致（A1 风格、深浅主题正常），长列表可滚动；自动化测试覆盖选择器过滤、插入、点击跳转和失效目标；不新增数据库列/不迁移数据。

**实施结果（2026-12-29，`feat/p1-batch@6556479`，待合并）**：
- 新增 `flutter_app/lib/features/entries/entry_link_picker_page.dart`：标题搜索（标题/正文/分类/标签）+ 分类 chips，单选即返回，自动排除当前编辑条目；标签仅通过搜索匹配，未单独做标签 chips。
- `MarkdownToolbar` 新增 `docLink`（label「插入文档」，图标 `Icons.article_outlined`）；模板编辑页未传 `onPickDocument` 时自动隐藏，不改变已保存工具顺序；「更多」重置顺序只保留当前可用工具。
- `MarkdownEditing.documentLink` 插入转义后的 `[标题](shijian-entry://<id>)`；`MarkdownView` / `LiveMarkdownEditor` 新增 `onOpenEntry`，详情页与编辑页渲染态点击进入 `EntryDetailPage`，失效目标 SnackBar 提示；普通外链仍走浏览器。
- 自动化：`markdown_editing_test.dart` + `widget_test.dart` 新增 4 项（选择器过滤/插入、详情与编辑渲染态跳转、失效提示）；截图见 `docs/p1-batch-20261229.md` §四。
- 边界：未做 `shijian-file://` 资料内部链接；`EntrySharePayload` 仍不携带目标引用，接收方点击内部链接会提示目标不在本机；未改数据库/未停用「关联资料」。

### A.4 #26：编辑页/预览页操作按钮「图标优先、文字按需」优化（P1）

**用户观察**：编辑界面或预览界面有些按钮不需要显示文字（例如原文/渲染切换），图标本身能表达含义；视觉设计应当让用户看到图标就知道作用，按钮更紧凑。

**当前代码核对（8.6.0 覆盖重发）**：
- 详情页 AppBar：返回、原文/渲染切换、更多菜单都已是图标按钮 + tooltip（`entry_detail_page.dart:510-537`），编辑 FAB 也是图标；没有多余文字按钮。
- 编辑页 AppBar：返回、更多是图标；但「原文/渲染」是 `TextButton.icon` 带文字（`entry_editor_page.dart:1160-1173`），「保存」是纯文字 `TextButton`（`:1174-1183`）；这是最明显的可优化处。
- 编辑器底部工具栏 15 个工具已经是图标按钮（无文字，点击弹层里显示名称）；字数统计行里撤销/重做是图标，右侧「Markdown 原文 / 即时渲染」是状态文字（`:1066-1106`），属于状态提示不是按钮，可保留但不必重复。
- 详情页「添加分类 / 添加标签」和编辑页标题下的「分类 / 标签 / 关联资料」胶囊是表单语境文字 chip，不是顶栏动作；建议保留文字以便理解（不改语义）。

**设计原则（建议统一成小组件规范，避免各页各写）**：
1. **图标优先**：返回、更多、搜索、筛选、导入、目录、原文/渲染切换、保存、撤销/重做等有通用图标的动作，一律用 `IconButton`（图标 20–22，点击区域 ≥44–48dp），不额外带文字标签。
2. **可识别性与状态区分**：
   - 每个图标按钮必须有 `tooltip`（桌面 hover 可用于说明）和 `Semantics(label)`（读屏/测试可定位）；tooltip 写「动作」而不是模糊词，如「切换到原文」「切回渲染」「保存」「目录」；
   - 双态按钮（原文/渲染）要在图标和底色/选中态上同时区分状态，不能只靠图标猜：渲染态用 `Icons.visibility_outlined`，原文态用 `Icons.code` 并给一个浅色选中底/边框；tooltip 说明点击后的动作，避免“当前态/动作态”混淆；
   - 保存按钮保留主操作视觉重量：可用 `IconButton.filledTonal`/带主题色底的图标按钮或强调色 `Icons.check_rounded`，`tooltip: '保存'`，保存中禁用并显示进度；不要和普通图标长得完全一样；
   - 有文字仍更清楚的场景保留文字：确认弹窗的「取消/删除/保存」、空态引导按钮、分类/标签 chip、选择器里的说明；不要为了简洁把关键操作变成猜谜。
3. **一致布局**：详情页、编辑页、条目列表页的 AppBar 图标尺寸、间距、颜色、图标风格统一（线性图标为主）；手机 390px 宽度不拥挤，桌面端 hover 有明确 tooltip/背景反馈；深色主题下图标与选中底色对比度达标。
4. **不牺牲可访问性**：不删除 tooltip/Semantics；按钮状态（禁用/选中）有视觉区别；测试用 `find.byTooltip`/`find.bySemanticsLabel` 定位而不是依赖可见文字。

**预计改动范围**：`features/editor/entry_editor_page.dart`（顶栏按钮改图标化、原文/渲染状态底色、保存图标主按钮、同步调整相关 widget 测试）；可顺带检查 `widgets/markdown_toolbar.dart` 工具弹层文案和 `entry_detail_page.dart` 顶栏一致性；不涉及数据/协议/页面结构。

**级别建议：P1（偏轻，预计 0.5–1 天）**。不是 P0（纯粹视觉/易用性优化，不影响功能可用）；不是 P2（不改数据结构或跨端协议）。

**验收标准**：
- 编辑页 AppBar 不再出现「原文」「渲染」「保存」可见文字标签（改为图标按钮），点击区域足够且不挤压标题；图标均有 tooltip/Semantics；原文模式有明确选中态；
- 详情页/编辑页/列表页顶栏按钮尺寸与间距一致；浅色/深色主题图标对比度正常；
- 保存功能、原文/渲染切换、返回、更多、撤销/重做全部回归通过；更新依赖 `find.text('渲染')`/`find.text('保存')` 的测试，改用 key/tooltip/Semantics；
- 390×844 手机与桌面宽屏截图核对：顶栏不拥挤、无文字溢出，关键操作一眼可辨。

**实施结果（2026-12-29，`feat/p1-batch@8ce7351`，待合并）**：
- `entry_editor_page.dart` 顶栏：模式切换改为 `IconButton`（`ValueKey('editor-mode-toggle')`），渲染态 `Icons.visibility_outlined` + tooltip「切换到原文」，原文态 `Icons.code` + tooltip「切回渲染」+ 浅色选中底 + `Semantics(selected: _sourceMode)`；保存改为强调色对勾 `IconButton`（`ValueKey('editor-save')`，tooltip「保存」/「保存中」，保存中禁用并显示 16–18px 进度圈）。
- 弹窗按钮、分类/标签/关联资料胶囊、状态栏「即时渲染 / Markdown 原文」保留文字；详情页顶栏原本已是图标 + tooltip。
- 测试：`widget_test.dart` 保存操作改用 `editor-save` key，模式切换断言无可见「渲染/保存」文字且 tooltip/选中态正确；`entry_linked_files_test.dart` 同步改用 key；`flutter analyze --no-pub` 0 issues、`flutter test --no-pub` 195 通过/5 跳过。
- 截图：`docs/p1-batch-20261229.md` §五（渲染态、原文态、编辑更多菜单）。

### A.5 剩余 P1 盘点（2026-12-29 更新）

- **#7 跨块选择与「移动到…」**：P1，唯一未开工的旧 P1 大项，和 B3 整篇编辑架构耦合，不适合跟 #23/#24 塞进同一小轮。
- **#23 三点菜单不一致**：✅ 已在 `feat/p1-batch@2b386a5` 完成（待合并）；动作矩阵统一、列表补复制/历史、编辑页补置顶/历史/外开/删除；截图 §二。
- **#24 Markdown 目录改侧栏**：✅ 已在 `feat/p1-batch@c8a2c35` 完成（待合并）；手机右侧抽屉 + 宽屏右栏，移除顶部内联卡；截图 §三。
- **#25 工具栏插入文档内部链接**：✅ 已在 `feat/p1-batch@6556479` 完成（待合并）；选择器 + 内部 scheme 跳转；截图 §四。
- **#26 图标优先/按钮视觉优化**：✅ 已在 `feat/p1-batch@8ce7351` 完成（待合并）；编辑页模式切换/保存改图标按钮；截图 §五。
- **#19 关于/检查更新入口合并 + 浏览器查看常驻**：P1，已在未合并分支 `fix/update-about-entry` 改完代码和测试（`ae5efbc`），文档 #19–#22 在 `d357e75`；不在 main，等合并/发版授权，不用重复修。
- 其余 #8、§4（停用关联资料/迁移/跨端引用携带）、#15、#4、B3 剩余、B22 深度均为 P2。

## 二十二、2026-12-29 追加反馈：关于/检查更新修复（#19）+ 运行日志/回形针/备份记录（#20–#22）

### #19 关于里的入口重复 + 检查更新中「在浏览器查看」消失（本轮修复，P0）

**用户现象与期望**：
- 「我的 → 关于」第一行「拾笺 8.6.0」点不动，下面又单独放了一行「检查更新」；用户希望不要保留一个点不动的关于第一项再放第二项检查更新，而是第一项本身就能直接进检查更新页。
- 检查更新页在正在检查时，右侧的「在浏览器查看」会消失；用户希望无论是否还在检查，右侧始终有「在浏览器查看」，不用在页面里等加载完成。

**根因（代码证据）**：
- `flutter_app/lib/features/me/me_page.dart` 关于组第一行 `_InfoRow(title: '拾笺', value: updates.currentVersion)` 没传 `onTap`，所以点不动；下面第二行 `_InfoRow(title: '检查更新', onTap: push UpdatePage)` 才负责跳转，入口重复。
- `flutter_app/lib/features/update/update_page.dart` 的按钮区用 `if (update.latest?.pageUrl.isNotEmpty == true)` 包住「在浏览器查看」；`latest` 只有检查成功且解析到 Release 后才赋值，首检前/检查中/失败时都是 null，按钮消失，只能等检查结束。
- 即使改成常驻，原来 `launchUrl(Uri.parse(update.latest!.pageUrl))` 仍依赖 `latest`；需要提供一个不依赖检查结果的兜底地址。

**修复**：
1. `UpdateController` 增加 `fallbackReleasePageUrl = https://github.com/xf94666/quizbook/releases/latest` 和 `releasePageUrl` getter：有 `latest.pageUrl` 用它，否则回退到 `releases/latest`。
2. `UpdatePage` 按钮区改为「重新检查」+ `Spacer` + 始终显示的「在浏览器查看」，检查中按钮仍可点击并打开 `releasePageUrl`。
3. `MePage` 关于组只保留一行「拾笺」版本行，点击直接 push `UpdatePage`；有更新时值显示「8.6.0 · 有新版本」并高亮，删除单独「检查更新」行。
4. 测试：新增 `flutter_app/test/update_page_test.dart`（2 个 widget 测试，390×844）：关于页不出现单独「检查更新」行且点「拾笺」进入 `UpdatePage`；`checking=true` 且 `latest=null` 时仍显示可点的「在浏览器查看」。`update_controller_test.dart` 增加回退地址单测。

**验证**：`flutter analyze --no-pub` 0 issues；`flutter test --no-pub` 191 通过、5 跳过。尚未合并发布，也未做真机点验。

**分级：P0**。属于高频「我的」页和检查更新入口问题，改动集中在 3 个小文件 + 测试，不改数据结构/协议，当天可验收。

### #20 运行日志最新记录应在最上面（仅记录，未修复）

**用户现象与期望**：运行日志现在最新的在最下面，应该最新的在最上面；用户明确先记到文档，等后续再改。

**代码证据**：
- `flutter_app/lib/core/logging/run_log.dart:50-53` 用 `FileMode.append` 按时间顺序把新日志追加到 `run.log` 末尾；`:73-81` 的 `read()` 原样返回文件内容；`:55-64` 超过 512 KB 时保留尾部最新 384 KB，顺序仍是旧→新。
- `flutter_app/lib/features/logs/run_log_page.dart:24,103-111` 直接把 `_text` 放进 `Text` 展示，没有按行倒序，所以越新的记录越靠下。

**改法方向**：只在 `RunLogPage` 展示层处理，按行拆分后 `reversed` 再拼接（保留空行/多行堆栈），不改日志文件写入顺序和截断格式；清空/空日志仍显示「还没有日志」。分级：P1（只影响查看顺序，不阻塞；用户要求先记录）。

### #21 回形针导入非 Markdown 文件后条目正文为空（先回答，未改代码）

**用户现象**：点首页回形针（导入文件）导入 PDF/DOCX 等文件后，看着像「这个文件是空的」。

**代码证据**：
- `flutter_app/lib/features/entries/entries_page.dart` 顶部回形针按钮是 `导入文件` 入口，点击后调 `session.importDocumentsDetailed(paths)`（或旧的 `importFilesDetailed`）。
- `flutter_app/lib/state/session_controller.dart:570-620`：只有 `.md` / `.markdown` 会按 UTF-8 读成正文，创建普通条目（标题为文件名去后缀，正文是 Markdown 内容）。
- `session_controller.dart:627-630` 把其他格式交给 `importFilesDetailed`；`:536-562` 对每个资料文件创建 `Entry(title: file.name, body: file.note, linkedFileIds: [file.id])`。新建资料 `file.note` 默认为空，所以条目正文为空，但原件已经被复制保存在资料库，`linkedFileIds` 指向它。
- `flutter_app/lib/features/entries/entry_detail_page.dart:640-665` 在详情页显示关联资料按钮，可调系统应用打开；`:527` 的「更多」菜单也有「在其他应用打开」。

**结论/回答**：不是文件丢失或真的空文件；非 Markdown 文件按设计只作为「资料原件」保存，不解析成正文，所以自动生成的资料条目正文为空。要打开原件，点详情页标题下的关联资料按钮，或右上角「更多 → 在其他应用打开」。若用户说的是点顶部回形针后系统文件选择器目录为空，则是系统文件选择器默认位置/授权问题，不是文件被清空。

**后续可选优化（待确认）**：详情页空正文提示改为「这条没有正文，原件已作为资料保存，可点下方资料打开」；导入非 Markdown 后 SnackBar 提示「已作为资料导入，可在条目里打开」。分级：P1（体验/提示问题，不丢数据）。

### #22 自动备份「下载/拾笺备份、卸载仍保留」的边界（先回答，未改代码）

**用户疑问**：手机上当前备份目录，删除应用之后数据还存在吗？能不能保证？

**代码证据**：
- `MainActivity.kt:125-156`：Android 10+ 用 `MediaStore.Downloads` 写入 `Download/拾笺备份/`，每次写入后 `pruneMediaBackups` 只保留最近 5 个 `auto-*.zip`（`:229-254`）。Android <10 需要 `WRITE_EXTERNAL_STORAGE` 权限，未授权时 `saveBackupToDownloads` 返回 null（`:158-168`）。
- `lib/data/backup/auto_backup.dart:39-83`：每次先在应用私有目录 `.../backups` 写 zip 并校验长度，再尝试发布到公共目录；`publicPath` 可能为 null。
- `lib/state/session_controller.dart:179-184,201-228`：`publicPath != null` 才把备份位置显示为 `下载/拾笺备份`，否则回退到应用私有目录；列表查询公共目录为空时也会回退私有目录。`listAutoBackups` 公共有记录时只返回公共记录。
- `lib/features/backup/backup_page.dart:507-517`：备份详情对任何备份（包括私有目录回退的备份）都显示「可在手机『文件管理 → 下载 → 拾笺备份』中找到，卸载应用后仍会保留」，没有按 `backup.location` 判断来源。

**回答**：
- 正常情况下 Android 10+ 写入公共 `Download/拾笺备份/` 的 zip 属于共享存储，卸载应用本身通常不会自动删除，所以「删除应用后文件还在」一般成立；但不能说绝对保证：手动删除、手机管家/清理工具、恢复出厂或换机不会保留；自动备份只保留最近 5 份，旧备份会被应用自己清理；若公共目录写入失败（权限、低版本系统或 MediaStore 异常），备份只存在应用私有目录，卸载或清除数据会一起丢失。
- 当前详情页文案在「回退私有目录」时是不准确的，这是记录待修的说明问题，不是本次已修项。

**改法方向**：根据 `backup.location` 是否属于 `Download/拾笺备份` 显示不同说明；公共目录文案明确「卸载通常保留，但手动删除/清理/恢复出厂不保留，且只保留最近 5 份」；私有目录明确「仅本应用可用，卸载或清除数据会丢失，请先确认公共目录权限或手动导出」。不改备份格式/写入逻辑。分级：P1（说明与风险提示问题，不直接导致数据丢失，但可能误导用户）。
## 二十三、2026-12-29 B22 首版实施记录（Windows 最小窗口尺寸 + 桌面顶部菜单栏）

**范围**：按用户确认的 B22 首版口径，只做 Windows 最小窗口尺寸和桌面宽屏顶部菜单栏；不改数据库、同步协议、手机/平板布局，双栏与窗口记忆留到后续。

**实现**：
- `flutter_app/windows/runner/win32_window.cpp`：处理 `WM_GETMINMAXINFO`，按窗口 DPI 缩放把最小拖拽尺寸限制为 900×600 逻辑像素（随系统缩放换算）。
- `flutter_app/lib/features/shell/app_shell.dart`：桌面宽屏（宽度 ≥900 且桌面平台）在左侧栏上方新增 36px 顶部菜单栏，沿用 A1 配色与浅色边框；菜单包含：
  - 文件：新建条目（Ctrl+N）、导入文件（切到条目页并复用现有选择文件流程）
  - 编辑：查找（Ctrl+F，复用搜索框聚焦）
  - 视图：条目/日历/我的（Ctrl+1/2/3）与阅读字号子菜单（标准 100% / 大号 115% / 特大 130%，带当前勾选）
  - 帮助：检查更新、运行日志、关于拾笺（切到我的页）
- `flutter_app/lib/features/entries/entries_page.dart`：新增 `EntriesPage.importFileRequest`，让顶部菜单的「导入文件」复用页面现有 `_pickFiles()`，不改动原有导入逻辑。
- `flutter_app/test/widget_test.dart`：新增/扩展 B22 widget 测试，覆盖宽屏菜单显示、窄屏隐藏、菜单新建、切页、查找、字号勾选、检查更新、运行日志与关于入口。

**验证**：
- `flutter analyze --no-pub`：0 issues。
- `flutter test --no-pub`：189 通过、5 跳过。
- `node tests/desktop-remote-test.mjs`：24/24 通过。
- `flutter build windows --release --no-pub`：构建成功；桌面实机启动检查菜单可展开、导入文件能打开系统文件选择器、日历/我的页切换正常；本机数据测试后已恢复。最小窗口拖拽限制由 Win32 消息处理实现，未在本次自动化中实际拖拽到 900×600 边界复验。
- 效果截图与说明见 `docs/拾笺_B22桌面菜单栏与最小窗口效果演示_20261229.docx`。

**后续**：待合并后做 Windows 实机最小尺寸拖拽复验；双栏/三栏布局、窗口位置大小记忆、右键菜单等深度项未做。

## 二十四、2026-12-31 追加需求：局域网共享文档（#27，只分析未改代码）

**用户需求**：软件里增加「共享文档」，主要支持局域网下的共享；共享文档可以自动检测，再次分享时只做更新或覆盖更新，不产生重复；涉及文件同步；有些时候可能重复，希望通过一定方式比较，像 Git 一样标记哪些不同。要求先分析需求是什么、属于哪个层级，再给初步方案，只写文档不改代码。

**结论**：完整分析见 [`docs/shared-document-lan-analysis-20261231.md`](shared-document-lan-analysis-20261231.md)。
- 需求定义：选中一篇或多篇条目组成共享文档集合，同一 Wi-Fi/热点下其他设备自动发现；按稳定文档身份 + 内容指纹（SHA-256）+ 上次同步基线做三方比较，只传差异，重复分享原地更新/覆盖不新建；两端都改时标冲突并展示差异。
- 层级：整体 **P2**（跨端协议 + 新数据结构/迁移 + 冲突合并 + 双设备联调，超出 P1 的 1–2 天口径）；可先做 P2 基础档：单向发布、自动发现、清单指纹对比、原地更新/覆盖、跳过相同、冲突只标记不自动覆盖，附件事先按哈希去重传输。
- 现状缺口：现有附近设备（`lan_controller.dart`）是 UDP 发现 + HTTP 一次性文件投送，只在打开附近设备页时启动；`EntrySharePayload.toEntry()` 每次生成新的 `shared_<uuid>` 且不带附件，是重复的直接根因；条目无内容指纹/版本/共享映射，数据库无共享表。
- 方案要点：复用现有发现/配对/HTTP 通道并新增 `/shared/v1/manifest|doc|blob`；以 `docId + contentHash + baseHash` 比较；文档可复用 `entries` 表并新增 `shared_spaces`、`shared_doc_links` 映射表；冲突不自动覆盖，展示行/块级差异并让用户选择覆盖/保留/两边都留。
- 待确认口径：共享集合还是单篇；接收端只读还是可编辑双向；自动更新还是确认；是否同步附件；入口位置。确认后再另开分支实施，本次不改代码。
