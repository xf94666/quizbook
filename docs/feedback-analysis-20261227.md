# 拾笺 8.3.3 反馈问题分析（2026-12-27）

> 来源：用户截图中的 16 条反馈（含 1 条空白项）+ 对话补充的局域网同步问题。
> 分析阶段未改业务代码；**2026-12-27 晚已按本文 P0 清单完成修复**，状态见下方「实施状态」。
>
> **各项（#1–#18、§4 以及 8.4.0 之后新报的问题）的最新状态统一维护在 `docs/feedback-status.md`，以那张总表为准**；B1–B24 的需求分析、方案与历史实施记录见 `docs/feedback-details.md`。本文只保留逐条根因分析与当时的实施细节。
> 行号基于当前工作区 `release/8.3.3`（`d954a4a`）。

---

## 实施状态（2026-12-27 晚）

**P0 六项已全部完成**，`flutter analyze --no-pub` 0 issues，`flutter test --no-pub` 99 个测试全过，`flutter_app/scripts/verify.ps1` → `VERIFY OK`。

- ✅ **#1 空标题/空标记块**：`live_markdown_editor.dart` 对只有标记没有正文的块在渲染态直接显示标记（`#`、`##`、`-`、`1.`、`>`）并给最小高度 28；`markdown_blocks.dart` 的 `splitMarkdownBlocks` 保留纯空白行原样（不再归一成空串）。
- ✅ **#5 空任务块/空段落**：所有渲染块套最小高度 28，空任务块文字区可点击进入编辑。
- ✅ **#14 置顶丢失**：`entry_editor_page.dart` 的 `_save()` 改为基于 `base.copyWith(...)`，保留 `pinned`（及 `trashedAt` 等未改字段），新条目才走 `Entry(...)`。
- ✅ **#11 概览口径与筛选**：编辑页没有任何改动的保存直接关闭不写库（不刷新 `updatedAt`、不加历史）；详情页重选同一分类/标签直接返回；日历页新增分类/标签筛选条（「全部」可清空），筛选后本月统计与当天列表同步过滤。
- ✅ **#17 Ctrl+A**：即时渲染编辑器用 `Actions` 覆盖 `SelectAllTextIntent` → 回调宿主切到原文模式并全选整篇正文（之前只选中当前块）。
- ✅ **#10 详情页任务勾选**：`MarkdownView` 增加 `onToggleTask`（通过 `checkboxBuilder` 渲染真 `Checkbox`），详情页用 `toggleTaskAtIndex` 写回正文并按正常修改记历史/更新时间；不传回调时仍是只读图标。

改动文件：`flutter_app/lib/features/editor/markdown_blocks.dart`、`live_markdown_editor.dart`、`entry_editor_page.dart`、`lib/widgets/markdown_view.dart`、`lib/features/entries/entry_detail_page.dart`、`lib/features/calendar/calendar_page.dart`。
新增/补充测试：`test/markdown_blocks_test.dart`、`test/markdown_view_test.dart`、`test/live_markdown_editor_test.dart`、`test/editor_focus_test.dart`、`test/widget_test.dart`。
回写哨兵：`.agents/skills/verify-quizbook/checklists.md` S-28～S-33；矩阵：`flutter_app/TESTING.md`。

**P1 第一轮（2026-12-28）**：✅ **#2 深色主题**完成。

- 新增 `flutter_app/lib/core/theme/app_palette.dart`：`AppPalette extends ThemeExtension<AppPalette>`，浅/深两套、24 个语义色（paper/card/ink/muted/line/accent*/blue*/indigo*/amber*/violet*/coral*/danger*/shadow）。
- `AppColors` 保留全部 token 名，改为读取当前 `AppPalette`（`AppColors.palette` 由 `ShijianApp` 在构建整棵界面前按主题设置），所以 27 个文件、560 处 `AppColors.xxx` 调用一处不用改；只机械去掉了 267 处非法 `const`。
- `ShijianApp` 改为 `StatefulWidget` + `ListenableBuilder(settings)` + `WidgetsBindingObserver`：`themeMode` 接 `settings.themeMode`，跟随系统时监听平台亮度变化；`AppScope` 的 notifier 改为 `Listenable.merge([session, settings])`，切换主题时各页随设置通知重建。
- 「我的 → 外观 → 主题」改为可点，弹「跟随系统 / 浅色 / 深色」，主题行显示当前模式；`AppShell` 状态栏/导航栏图标亮度按 `Theme.of(context).brightness` 动态给。
- 顺手修掉深色下会露白/低对比的点：日历与条目的计数徽标文字改用 `AppColors.paper`（深色下为深底字）、编辑器空态占位文字改用 `AppColors.muted`。

**P1 #2 真机验收（2026-12-28，小米平板 23043RP34C / Android 14，Release 8.3.3，`installerPackageName=null`）**：造 6 条内容覆盖 H1、无序列表、任务清单、表格、引用块、长段落；浅/深两套逐页比对「我的、条目列表、详情（普通/表格/任务/引用）、编辑页、日历、卡片更多菜单、主题弹窗」——无白块、无浅底深字、对比度正常；切回浅色后与改动前截图一致。

**P1 #2 测试**：`flutter analyze` 0 issues；`flutter test` **102 个全过**（新增用例「我的页可以切换浅色与深色主题」）。

**已发布（2026-12-28）8.4.0**：PR #45 合并进 `main`（merge commit `f56bf99`），版本号 `8.4.0+80400`（提交 `b39d6e1`），GitHub Release `v8.4.0` 已发（非 draft / 非 prerelease，latest 指向它），资产 `QuizBook-8.4.0-Android-arm64.apk` 21.78 MB、`QuizBook-8.4.0-Windows-Setup.exe` 11.79 MB、`QuizBook-8.4.0-Windows-x64.zip` 14.05 MB。平板 23043RP34C 上从 8.3.3 覆盖升级到 8.4.0 验证：`installerPackageName=null`、无安装确认弹窗、升级前写入的条目升级后仍在；应用内「检查更新」显示「已是最新版本 当前 8.4.0，远端 8.4.0」。旧构建产物（`flutter_app/dist` 下 8.2.0~8.3.3）已删除，各版本在 GitHub Release 留有资产。

**P1 第二轮（2026-12-28）**：✅ **#6 渲染态按落点定位光标**、✅ **#7 原文/渲染切换文字化**、✅ **模板编辑复用即时渲染编辑器**、✅ **#3/#16/#8/#13 分享选择页 + 系统分享 + 复制 Markdown + 附近设备多条目**。改前改后截图对比与实测记录见 `docs/p1-polish-20261228.md`。本轮未做 **#18 局域网配对记忆/手动 IP** 与 **§4 正文内引用**（均涉及协议、安全模型或数据迁移，建议单独立项）。

**踩到并已修**：release 构建报 `找不到 dev.flutter.plugins.integration_test` → `GeneratedPluginRegistrant.java` 被 `flutter test integration_test` 写成了含 `integration_test` 的 debug 版本（且该文件在 `.gitignore` 中），Flutter 3.50 在 release 构建时不会自动重建，删掉后 APK 缺插件注册会直接闪退（`libdartjni.so FindClass`）。处理：手写该文件并只注册 release 依赖（不含 `integration_test`）。

**未做（仍按下方批次）**：P1 其余项（#3/#16 分享重构、#6 点击定位光标、#7 移动文本、#8/#13 与其他应用互通、#18 局域网配对）、§4 正文内引用、P2（#15 分区、#4、单 EditableText 编辑器）。
**未验证边界**：只跑了 Flutter 主机测试 + 平板真机；`verify.mjs device` 未做手机真机验证，也没有用平板冒充手机布局。

---

## 0. 结论速览

| # | 反馈 | 归类 | 根因定位 | 改动量 | 建议批次 |
|---|---|---|---|---|---|
| 1 | 空标题的 `#` 消失 / 多行空格书写（含纯空白行） | 编辑器 | 空标记块渲染成 0×0、不可点；空白行被归一成空串 | 小 | P0 |
| 2 | 没有暗色/深色主题 | 主题 | 入口写死浅色 + 504 处硬编码浅色 | 中（面广） | P1 |
| 3 | 分享：多选 + 搜索/过滤 + 调系统分享接口 | 分享 | 分享只做了「附近设备单条发送」 | 中 | P1 |
| 4 | 页面逻辑可以改进 | 笼统 | 无具体条目，待补充 | — | 待确认 |
| 5 | 空勾选框点不进去，要借上一项回车 | 编辑器 | 空任务块渲染高度为 0，点不到 | 小 | P0 |
| 6 | 只能在行尾/下一行改（渲染后） | 编辑器 | 点渲染块时把光标固定放到块尾 | 中 | P1 |
| 7 | 手机上选中一部分后移动/剪切粘贴 | 编辑器 | 每块独立输入框，无法跨块选择 | 中 | P1 |
| 8 | 怎么和飞书等软件连接 | 集成 | 只有「接收分享」，没有系统分享出 | 小~中 | P1 |
| 9 | （空白项） | — | — | — | — |
| 10 | 查看界面不能点按钮（任务勾选框） | 查看页 | Markdown 渲染的勾选是静态 Icon | 小 | P0 |
| 11 | 只看没改不要进每日概览 + 概览可过滤 | 日历 | 保存就刷新 updatedAt；日历无筛选 | 小 | P0 |
| 12 | 关联资料可过滤选择 → **改为正文内引用，停用关联资料字段（见 §4）** | 编辑器/数据 | 关联资料是 `entries.linked_file_ids` 一列；弹层只有全量复选列表 | 中 | P1（替代 P0 的“加筛选”） |
| 13 | 里面打开别的应用 / 别的软件难复制粘贴 | 集成 | 只能系统打开原件；缺分享接收与粘贴导入 | 小~中 | P1 |
| 14 | 置顶会自己掉 | 数据 | 编辑保存时构造 Entry 漏传 pinned | 小 | P0 |
| 15 | 学习/工作彻底分区 | 结构 | 单库单时间轴，只有分类字段 | 大 | P2（暂缓） |
| 16 | 分享应先选应用内笔记 | 分享 | 与 #3 同一个分享流程问题 | 与 #3 合并 | P1 |
| 17 | Ctrl+A 只选中当前一行 | 编辑器 | 活动块只有一个 TextField | 小 | P0 |
| 18 | 局域网：每次重连都要确认；手机发现不了电脑 | 局域网 | 配对不落盘；电脑端广播走错网卡/掩码假设 | 中 | 单列 P1 |

**优先级建议**

- **P0（先做、改动小、收益明确）**：✅ #1 空标题/空标记块可见可点 → ✅ #5 空勾选框点不进去 → ✅ #14 置顶丢失 → ✅ #11 概览口径与筛选 → ✅ #17 Ctrl+A 全选 → ✅ #10 查看页勾选框可点。**（2026-12-27 晚已完成，见文首「实施状态」；#12 关联资料筛选已作废，改为 §4 的正文内引用，归 P1）**
- **P1（体验改造，需要设计确认）**：#2 深色主题、#3/#16 分享重构、#8/#13 与其他应用互通、#6 点击定位光标、#7 移动文本、#18 局域网配对与发现。
- **P2（架构级，先不动）**：#15 学习/工作分区、#4 页面逻辑细化、把即时渲染编辑器升级成单 `EditableText`。

> 其中 #1/#5/#6/#17 都指向同一个设计选择：**即时渲染编辑器按「块」拆成多个输入框**。小的点可以分别补；如果想彻底解决，需要单输入框 + 行内样式渲染的改造（放在 P2 评估）。

---

## 1. 逐条分析

### #1 空标题的 `#` 消失 / 多行空格书写（用户 2026-12-27 补充，已复现）

**用户描述**：在即时渲染里点「一级标题」（或手打 `# `），不写标题、直接回车往下走，这个 `#` 就消失了；同样的操作在「原文（Markdown）」界面完全正常：可以无限回车，`# ` 一直留在那里。对比 Typora，Typora 会把这行的 `#` 显示出来，让人知道这里有一个空标题。

**结论**：这是**两个相关但不同的现象**，都出在「非活动块交给 Markdown 渲染器渲染」这一层：

1. **空标题（marker-only 块）在即时渲染里变成 0×0**：`# `、`## ` 这类只有标记、没有正文的块是合法的 Markdown 空标题；渲染出来没有任何文字，`MarkdownView` 的尺寸是 0×0，直观感受就是“# 消失了”，而且这一行点不进去（与 #5 空勾选框同一个命中区问题）。**数据没有丢**（`# ` 仍在正文里，切到原文能看到），丢的是“可见性 + 可点击性”。
2. **纯空白行会被归一成空串**：用空格做缩进/纯空格行排版时，按回车后空格被吞掉。

**复现证据（临时探针，未入库）**

- 渲染空标题：`MarkdownView(data: '# ')` → `Size(0.0, 0.0)`，文本为空；`## `、`### ` 同样 0×0。
  对比：空列表项 `- ` 渲染成 26×24 的「•」；空任务 `- [ ] ` 渲染成 26×14 的勾选框图标；空引用 `> ` 渲染成 26×16 的竖线。**标题是唯一彻底变成 0×0 的**。
- 即时编辑器里输入 `# ` 再回车：`controller.text` 变成 `"# \n"`（`# ` 块 + 新的空段落块），再回车变成 `"# \n\n"` —— **数据是保留的**。
- 结束编辑回到渲染态后，`# ` 这个块不显示任何内容（高度 0），点击它不会出现输入框；空标题/空段落这类 0 高度块都不可点。
- 在「原文」模式里 `"# \n\n"` 就是一个普通 TextField 的文本，`#` 原样可见、可以继续回车 —— 与用户描述一致。

**代码路径**

- `flutter_app/lib/features/editor/markdown_blocks.dart:37-58` `parseBlockType`：`# ` 被识别为 `heading`（`^#{1,6}\s+`），识别本身是对的。
- `flutter_app/lib/features/editor/live_markdown_editor.dart:416-426` 非活动块：`MarkdownView(data: block.raw.isEmpty ? ' ' : block.raw)`；`# ` 交给 `flutter_markdown_plus`，空标题渲染为 0 高度。
- `flutter_app/lib/features/editor/live_markdown_editor.dart:187-244` `_handleMultiline`：回车时只对 `bullet/task/ordered/quote` 做「新块继承前缀 / 空项退出列表」，**`heading` 不在其中**，所以回车后空标题原样留在上面、下面新建空段落。这个行为本身接近 Typora（保留空标题），问题只在于它渲染不可见。
- `flutter_app/lib/features/editor/live_markdown_editor.dart:331-435` `_buildBlock`：渲染块外层只有 `Padding`，没有最小高度；`GestureDetector(behavior: opaque)` 在 0 高度时没有命中区域 → 无法点回去编辑（与 #5 同源）。

**为什么 Typora 看得到**：Typora/Obsidian 的即时渲染会把当前行的 Markdown 标记显示出来（`#`、`- `、`>` 等），空标题没有正文可渲染时就直接显示标记本身；本项目是「非活动块一律交给 Markdown 渲染器」，空标题没有内容可渲染就成了空白，且没有兜底显示。

**修复思路（小改，建议并入 P0）**

1. 在 `_buildBlock` 里识别 marker-only 块（去掉块前缀后正文为空：`# `、`## `、`- `、`1. `、`> `、`- [ ] ` 等），非活动态不走 `MarkdownView`，直接渲染原始标记（如 `# `）+ 浅色占位提示（如「空标题」），并加 `minHeight`（建议 28~32）。
2. 所有渲染块统一加最小高度（如 `ConstrainedBox(minHeight: 28)`），保证空段落/空标题/空任务都可点、可回到编辑态；这一条同时修 #5。
3. 保持 `# ` 原样存回（现在已经是），不要为了“看起来有内容”往正文里塞占位字符。
4. 纯空白行：`splitMarkdownBlocks` 保留原始空格（不要 `trim()` 后置空），见下一小节。
5. 回归：新增 widget 用例 —— `# ` + 回车 → 渲染态能看到 `#`、点击能重新进入、正文仍是 `"# \n..."`；`## `、空列表项、空任务项、空引用各一条；再补「原文模式与即时渲染保存后文本一致」。

**同一类问题：纯空白行的空格丢失**

- `flutter_app/lib/features/editor/markdown_blocks.dart:60-75`：`splitMarkdownBlocks` 对 `line.trim().isEmpty` 的行统一塞成 `MarkdownBlock(raw: '', type: 'paragraph')`，纯空格行被改成空串。
  - 探针结果：`"   "` → `""`；`"a\n   \nb"` → `"a\n\nb"`；`"a    b"` 能保留。
  - 即时编辑器每次回车都会走 `_handleMultiline` → `splitMarkdownBlocks`（`live_markdown_editor.dart:187-244`），所以一按回车空格就丢。
- 渲染端 `flutter_markdown_plus` 会吃掉行首空格（探针：`"  缩进"` 渲染成 `"缩进"`）。行内多个空格不丢；`softLineBreak: true` 下段落内换行保留。
- 修复：保留纯空白行的原始内容（`MarkdownBlock(raw: line, type: 'paragraph')`），只有 `raw.isEmpty` 才当空块；渲染层需要缩进可见时，把行首/连续空格在非代码块里转成不换行空格，或给纯空白块固定高度占位。

**风险**：改动块拆分与渲染兜底是编辑器核心路径，需保证现有 `连续回车保留多个换行`、`删空回上一行`、焦点/IME 连接等测试仍通过。

---

### #2 颜色没有暗色深色主题

**根因**

- `flutter_app/lib/main.dart:80`：`themeMode: ThemeMode.light` 写死。`SettingsController.themeMode`（`settings_controller.dart:17-38`）其实已经能存 light/dark/system，但没接到 `MaterialApp`，`AppScope` 在 `MaterialApp` 之上也不会随设置刷新。
- `flutter_app/lib/features/me/me_page.dart:145-153`：「外观 → 主题」是一行不可点的静态文字 `浅色`，没有入口。
- `AppTheme.dark`（`core/theme/app_theme.dart:55-65`）只给了 7 个深色 token；全仓库 27 个文件、**504 处**直接写死 `AppColors.paper/card/ink/line/accentSoft/blueFill/...`（浅色值）。所以只打开 `themeMode: dark` 会出现大片白底/浅蓝底、深色字。
- `main.dart:16-25`、`features/shell/app_shell.dart:62-72` 的状态栏/导航栏图标亮度也写死浅色。
- README 里也写明了「深色主题下所有页面的细节配色；当前固定浅色」。

**修复思路**

1. 新增语义调色板 `AppPalette extends ThemeExtension<AppPalette>`：把现在的 `AppColors` 全部 token（paper/card/ink/ink2/muted/line/accent/accentDeep/accentSoft/blueFill/blueFill2/blueBorder/indigo/amber/violet/coral 各组、danger、shadow）做成 light/dark 两套，挂在 `ThemeData.extensions`；页面用 `context.palette.xxx` 取色。
2. 机械替换 27 个文件里的 `AppColors.xxx`（约 504 处，大多是 `const` 上下文，替换后去掉相应 `const`）。
3. `ShijianApp` 用 `ListenableBuilder(listenable: settings)` 包 `MaterialApp`，`themeMode: settings.themeMode`；`theme/darkTheme` 都传。
4. 「我的 → 外观 → 主题」改为可点，弹选择：跟随系统 / 浅色 / 深色（`settings.setThemeMode` 已具备）。
5. 状态栏/导航栏样式按 `Theme.of(context).brightness` 动态给（`AnnotatedRegion`）。
6. `MarkdownView` 的 `MarkdownStyleSheet`、表格/代码块/引用底、图片占位都要走调色板。
7. 验收：浅色/深色各截关键页面（条目、详情、编辑、日历、我的、弹层），确认对比度与无白块；现有 widget 测试只断言文案/结构，不受影响，但 `golden` 若有需更新。

**参考**：Material 3 `ColorScheme.fromSeed(brightness: ...)` + Flutter `ThemeExtension` 官方模式；现有 `AppTheme.dark` 骨架。

---

### #3 / #16 分享页面：先选应用内内容、多选、搜索过滤、调系统分享接口

**现状**

- 「分享」入口在列表卡片/详情/编辑页的「更多」里（`entries_page.dart:46-50`、`entry_detail_page.dart:121-125`、`entry_editor_page.dart:310-328`），点开直接进 `NearbyPage(shareEntry: entry)`（`features/nearby/nearby_page.dart:13-16`，标题「分享条目」）。
- 这个页面只能：对**单条**条目 → 发现附近设备 → 连上后点「发送条目」→ 生成 `.shijian-entry` JSON 临时文件走局域网发给另一台装了拾笺的设备（`data/share/entry_share.dart`）。没有多选、没有搜索/过滤、不能选应用内其他笔记。
- 不能调系统分享面板：`pubspec.yaml` 没有 `share_plus`，`MainActivity.kt` 只有接收 `ACTION_SEND`（`225-280`），没有向外 `ACTION_SEND`。
- 反向（别的应用 → 拾笺）是通的：`AndroidManifest.xml:33-42` 注册了 `SEND`/`SEND_MULTIPLE`，`MainActivity.handleShareIntent` 把文件/文本落到 `filesDir/shared`，再通过 `shijian/share` 通道通知 Flutter 进「待导入」（`inbox_page.dart`）。

**根因**：分享被简化成了「局域网单条发送」，不是一个通用的分享流程（选内容 → 选去向）。

**修复思路（重做分享流程，两步）**

1. **第一步：在应用内选内容**（对应 #16）
   - 新建「选择要分享的内容」页：默认显示**应用内条目**列表，支持搜索框 + 分类/标签筛选（复用 `EntriesController.visible` 的过滤逻辑和 `filter_sheet` 的样式）+ 多选勾选 + 「已选 N 条 / 全选当前结果」。
   - 可附带勾选关联资料文件（条目 `linkedFileIds` → `LibraryFile`）。
   - 顶部/底部给「从本机文件选择」入口（`FilePicker.pickFiles` 已支持多选；文件搜索/过滤由系统文件选择器提供，不必自己造）。
2. **第二步：选分享去向**
   - **系统分享**（调系统接口）：引入 `share_plus`（Android 走 `ACTION_SEND`/`ACTION_SEND_MULTIPLE` + 系统 chooser，可发给飞书、微信、QQ、邮件等）。文本类：把选中条目拼成 Markdown（`标题\n\n正文`）；文件类：`XFile` 传临时 `.md` 或 `.shijian-entry`/ZIP。小提示：Windows 没有统一系统分享面板，`share_plus` 的 Windows 支持能力要以接入后实测为准，兜底给「复制为文本/保存到文件/打开所在文件夹」。
   - **附近设备**：复用现有 `NearbyPage` 的局域网发送，支持多条目（逐条发 `.shijian-entry` 或打成一个包）。
   - **复制为 Markdown / 纯文本**：直接进剪贴板（Windows 桌面最顺手）。
   - **导出文件**：复用 `data/backup/data_exporter.dart` 导出 ZIP，或单条 `.md`。
3. 保留现有入口兼容：从某条目的「分享」进入时，选择页默认勾中这条，不改变原有「分享条目」路径。
4. 现有 `EntrySharePayload` 只有单条字段，多选时按「多个 `.shijian-entry`」或加一个 `entries: []` 的 v2 格式（接收端兼容 v1），需一起改 `entry_share_test.dart`、`inbox_page.dart`、`session_controller.importSharedEntries`。

**参考**：`share_plus` 13.x 的 `SharePlus.instance.share(ShareParams(text/files/subject))`；系统分享接收已经在本项目 `MainActivity.kt` 里跑通，可对照；分享选择器参考现有 `filter_sheet.dart` / `taxonomy_pickers.dart` 的弹层交互。

---

### #4 页面逻辑不错但是可以改进

没有具体现象，无法定位。建议用户补充「哪个页面、什么操作、期望什么」。下面这些具体条目（#5/#6/#10/#11/#12/#14/#17）本身就会带出一轮页面逻辑修正；另外可顺手评估：详情页右下角浮动编辑按钮与「更多 → 编辑」重复、编辑页顶栏按钮数量（返回/更多/渲染切换/保存）在小屏的拥挤度。

---

### #5 有时候点不到渲染后的东西（空勾选框）

**复现与验证（探针已确认）**

在只有一条任务 `- [ ] A` 的编辑器里：点进去 → 回车 → 生成新的空任务块 `- [ ] `；让它退出编辑回到渲染态后，新空任务块里 `MarkdownView` 数据是 `' '`，实测渲染尺寸 **高 0.0**：

```
view data=[A] size=Size(732.0, 28.0)
view data=[ ] size=Size(732.0, 0.0)
after tap last: textfields=0   ← 点空任务块没有任何反应
```

**根因**

- `live_markdown_editor.dart:400-413`：任务块文本区 `MarkdownView(data: taskContent(block.raw).isEmpty ? ' ' : taskContent(block.raw))`；一个空格经 Markdown 渲染后高度为 0，外层 `GestureDetector(behavior: opaque)` 实际命中区也是 0，点不到 → 无法进入编辑。
- 同文件 `416-426`：空段落块同样用 `block.raw.isEmpty ? ' ' : block.raw`，也有同样隐患。
- 空标题 `# ` 是同一问题的极端情况：渲染尺寸 0×0，标记和可点区域一起消失，详见 #1 的追加分析。
- 唯一能点的是 24×24 的 `Checkbox`，但它的回调是 `_toggleTask`（`295-303`），只会切换勾选，不会进入编辑。于是用户只能先点上一个勾选框 → 回车，借新块变成"活动块"来进入输入。

**修复思路**

- 给渲染态的空块一个稳定高度：外层 `ConstrainedBox(minHeight: 28)` + `Align(alignment: Alignment.centerLeft)`，或文本用零宽字符/固定 `lineHeight` 的 `Text` 渲染；保证 `GestureDetector` 可命中。
- 空任务块点文字区 → 进入编辑（`_activate(index)`），保持点 Checkbox 仍是切换勾选。
- 补 `live_markdown_editor_test.dart` 用例：回车新建空任务 → 结束编辑 → 点空任务文字区 → 应出现 TextField 且文本为 `- [ ] `。

---

### #6 只能在下一行修改（渲染后的问题）

**根因**

- `live_markdown_editor.dart:254-275` 的 `_activate(index)`：不管点的是渲染块的哪个位置，激活时统一 `selection: TextSelection.collapsed(offset: raw.length)`（263-266 行）——光标永远落在**块尾**。
- 激活后控件从「渲染的 Markdown」切成「源码 TextField」（348-375 行），里面带 `# `、`- [ ] `、`**` 等标记，位置与渲染结果也对不上。用户看到的就是"点哪都只能从行尾/下一行接着写"，要再点一下输入框内部或按方向键才能把光标挪过去。

**修复思路（按成本从低到高）**

- **A. 点击定位（推荐先做）**：给渲染块用 `GestureDetector.onTapDown` 拿到 `localPosition`，用 `TextPainter`（同字体、同宽度、同 `softLineBreak`）对块文本排版，`getPositionForOffset` 把点击点换算成字符 offset，再 `_activate(index, offset: ...)`。对标题/列表/普通段落这类单行块准确率最高；含行内标记（`**粗体**`、`[链接](url)`）的块做「渲染文本 ↔ 原文」的偏移映射（可先按行内 token 顺序对齐，无法映射时退回块尾）。
- **B. 双击/长按进原文**：渲染块长按弹出「在此处编辑」，进入源码后在点击行附近设光标。
- **C. 结构性方案**：整个正文只用一个 `EditableText`，用 `TextEditingController.buildTextSpan` 对非当前行做行内样式渲染（Typora / Obsidian Live Preview 的做法）。这样光标定位、Ctrl+A、跨块选择一次解决，但改动量和回归风险最大，建议放到 P2 评估。

**风险**：A/B 需要补「点击第二行/列表中段」的 widget 测试；注意 `_activeEditorKey` 的 GlobalKey 迁移和 IME 连接不能断（`TESTING.md §3`）。

---

### #7 手机上能否方便地把一部分内容移动到另一部分

**现状与根因**

- 正文是「多个块、每块一个 TextField」，同一时间只有活动块是 TextField（`live_markdown_editor.dart:348-375`），选区无法跨块；切到别的块后原选区也不保留。手机上想「选中一段 → 剪切 → 去另一处/另一条粘贴」只能在同一个块里完成，跨块/跨条目很别扭。
- 应用层没有「移动到…」功能（条目更多菜单只有：置顶、编辑、分享、编辑历史、模板、删除，`widgets/entry_more_menu.dart:43-75`）。
- 其实「原文模式」是一个覆盖全文的单一 TextField（`entry_editor_page.dart:776-802` `_buildSourceBody`），在那里可以任意跨行选中、剪切、粘贴；只是入口不显眼（右上角切换图标），也没有「移动到另一条」的动作。

**修复思路**

1. **低成本（先做）**：
   - 在编辑页把「原文/渲染」切换做得更明显（文字按钮或分段控件），原文模式天然支持跨行选择与剪切粘贴。
   - 列表/详情长按或选中文字后给自定义右键菜单/浮动工具条：「复制」「剪切」「粘贴」「**移动到…**」。「移动到…」弹条目选择器（搜索 + 分类过滤，可排除当前条目），选中目标后：把内容追加（或插到光标/末尾）到目标条目正文，并从源条目删除该段，两边各记录一次历史；源为空则提示是否删除源条目。
   - 也可以提供「把选中部分拆成新条目」（常见笔记软件的 Extract 操作），再让用户拖/移动到分类。
2. **中等成本**：即时编辑器里做跨块选区模型（anchor/focus = 块下标 + offset，支持跨块高亮、复制/剪切/粘贴、删除），并给手机端一个「选择」模式入口。可以和 #17 的 Ctrl+A 共用同一套选区数据结构。
3. **不建议先做**：拖拽手柄式的块移动（移动端冲突多、工期长）。

**参考**：Notion「Move to」/「Turn into」、Obsidian「Extract current selection to a new note」、Flutter `SelectionArea`（跨多个 Text 的选择，但和 TextField 混用有限制）。

---

### #8 怎么和其他软件（飞书等）连接

**现状**：只有「别的 App → 拾笺」：系统分享文件/文本进来（`MainActivity.handleShareIntent`）。反过来没有；条目「分享」只在局域网里发给另一台拾笺。

**可选方案（按投入从小到大）**

1. **系统分享面板（推荐先做，和 #3 一起）**：条目/文本/文件通过 `share_plus` 发到系统 chooser，用户自己选飞书、微信、邮箱等。这是「连接飞书」最实际的方式，不需要飞书审批，也适用于其他软件。
2. **系统「发送到拾笺」**：Android `ACTION_PROCESS_TEXT`（选中文字 → 分享菜单里出现「发送到拾笺」）比 `ACTION_SEND` 更贴合"从飞书里选中一段存进来"；`AndroidManifest.xml:55-60` 的 `<queries>` 已有 `PROCESS_TEXT`，还需要给 Activity 加对应的 `intent-filter` 并在 `MainActivity` 处理 `Intent.EXTRA_PROCESS_TEXT`。Windows 可注册文件关联/「发送到」。
3. **飞书自定义机器人 Webhook**：用户在飞书群加一个自定义机器人拿 webhook 地址，拾笺设置里填上，把条目（文本/卡片）POST 过去。按飞书官方文档，自定义机器人"无需租户管理员审核，通过 webhook 地址推送消息"，适合单向「推到飞书」，不支持双向。需要用户自己建机器人、可选签名校验。
4. **飞书开放平台自建应用 / 多维表格 API**：双向同步需要企业自建应用、tenant_access_token、管理员授权和字段映射，成本高，建议等有明确需求再评估。
5. 通用方向：导出为 Markdown/ZIP（`data_exporter.dart` 已有），用户手动导入其他软件。

---

### #9 （空白项）

截图里的空复选框，无内容。可直接忽略，或请用户补充。

---

### #10 查看界面不能点击按钮（任务勾选框）

**根因**

- 详情页用 `MarkdownView(data: entry.body)`（`entry_detail_page.dart:410-413`），它内部是 `flutter_markdown_plus` 的 `MarkdownBody`（`widgets/markdown_view.dart:35-166`）。
- 该包把 `- [ ]` 任务列表渲染成一个 `Icon(checked ? check_box : check_box_outline_blank)`（package `builder.dart:657-668`），**不是可点的 Checkbox**，而 `MarkdownView` 也没有传 `checkboxBuilder`，所以查看页的勾选框点了没反应。链接能点（`onTapLink` → 外部浏览器，`156-164`）。
- 编辑器的渲染块里任务项是自绘的真 `Checkbox`（`live_markdown_editor.dart:376-415`），所以「编辑页能勾、查看页不能勾」。

**修复思路**

1. `MarkdownView` 增加可选参数 `onToggleTask(int index, bool checked)`（或 `checkboxBuilder` 回调）：用 `checkboxBuilder: (checked) => Checkbox(value: checked, onChanged: ...)`，按出现顺序计数任务项。
2. 详情页传入回调：用现成的 `toggleTaskRaw` 找到 `entry.body` 里第 index 个任务块改 `[ ]`/`[x]`，再 `entries.saveEntry(entry.copyWith(body: next, updatedAt: now, history: ...))`。
3. 只读场景（分享预览、选择器里的小预览）不传回调，仍显示静态图标即可。
4. 验收：详情页点未勾选任务 → 变成勾选；切回列表/重新打开仍保持；`markdown_view_test.dart` 补组件测试。

---

### #11 只是看了没修改不要记入每日概览；概览可过滤

**根因**

- 「日历」每天的条目和小计完全由 `entry.updatedAt` 决定（`calendar_page.dart:60-75, 69-74`），没有独立的「内容修改」口径。
- 实际会发生「没改也刷新 `updatedAt`」的路径：
  - 编辑页点「保存」：无论有没有改，`_save()` 都用 `now` 作为 `updatedAt` 并追加一条 `EntryHistory`（`entry_editor_page.dart:226-260`），哪怕 delta 为 0。
  - 详情页点分类胶囊选回原分类、或打开标签弹层点「保存」但标签没变：`_pickCategory` / `_pickTags` 无条件 `copyWith(..., updatedAt: DateTime.now())`（`entry_detail_page.dart:68-91`）。
  - （纯"点开看"不会写库；用户感知到的"只是看了"多半是上面两种无变化保存。）
- 日历页没有任何筛选（只能按月翻），顶部「本月 N 条 · N 天有改动」也把"无变化保存"算进去了。

**修复思路**

1. **保存去重（no-op 判定）**：
   - `_save()` 先和 `base` 逐字段比较；完全一致就直接返回/关闭，不写库、不加历史、不刷 `updatedAt`（顺带修 #14）。
   - `_pickCategory`：`if (selected == entry.category) return;`；`_pickTags`：排序后和 `entry.tags` 相等则 return。
2. **口径分开**：`updatedAt` 只代表「内容/分类/标签/关联资料发生变化」；置顶、查看等不碰它（置顶目前已经是 `copyWith(pinned:)` 不动 `updatedAt`，`entries_controller.dart:148-151`，保持）。可新增 `lastViewedAt` 字段只记查看，不参与日历统计。
3. **概览筛选**：日历页加一行筛选：分类多选、标签、条目类型（全部 / 资料 / 普通条目）、以及「全部 / 只看有改动」。统计与列表共用同一过滤结果；可把 `EntryFilter`/`FilterSheet` 抽成可复用组件。
4. 验收：编辑页不改内容保存 → 日历当天计数不变；详情页重选同一分类 → 不变；改一个字 → 变。

---

### #12 关联资料可以过滤选择

> **2026-12-27 更新**：用户决定不再要「关联资料」字段，改成在正文里按 Obsidian 的方式写引用（工具栏搜索插入、点击跳转）。本节原来的「给关联资料弹层加筛选」方案作废，完整分析见文末 **§4**。

**根因**

- `entry_editor_page.dart:553-715` `_pickLinkedFiles`：底部弹层就是一个 `ListView` 全量列出 `files.files` 的 `CheckboxListTile`（只有名称 + 分类小字），没有搜索框、没有分类筛选、没有排序，文件多了很难找；只有「从本机添加」。

**修复思路**

- 弹层顶部加：搜索框（按名称/分类模糊匹配）、分类筛选胶囊（从文件列表里的 `category` 去重）、可选排序（最近 / 名称）。
- 底部显示「已选 N 项」，筛选变化时保留已勾选项（`current` Set 不动，只过滤展示列表）。
- 复用 `LibraryFile` 的 `category`/`tags` 字段；可参考 `filter_sheet.dart` 的多选胶囊样式与 `EntriesController.visible` 的过滤写法。
- 补 `entry_linked_files_test.dart` 用例：搜索过滤后勾选、取消筛选后已选项仍在。

---

### #13 在里面打开一些别的应用 / 有些软件界面难复制粘贴

**现状**

- 能"打开别的应用"的只有两处：资料原件用系统应用打开（`files_controller.dart:84-93` `OpenFilex.open`），Markdown 链接用外部浏览器（`markdown_view.dart:156-164`）；没有内置浏览器/嵌入其他 App 的能力（Android 也不允许一个普通 App 嵌别人的界面）。
- 从别的 App 进拾笺只有系统分享（`ACTION_SEND` 文件/文本）；飞书文档、公众号文章这类"界面里选不中/复制受限"的内容，目前没法一键送入。

**能做的（在系统允许范围内）**

1. **系统分享 / 选中文字发送**：`ACTION_SEND`（文本/图片/文件）已有接收；再加 `ACTION_PROCESS_TEXT`（在别的 App 里选中文字 → 分享菜单出现「发送到拾笺」），一步存成条目草稿，不用先复制。
2. **前台剪贴板导入**：新建条目/待导入页加「从剪贴板粘贴为条目」按钮（Android 10+ 前台可读剪贴板），用户在其他软件里能复制的内容一键进来；顺带在应用回到前台时提示「剪贴板有一段文字，导入吗？」（可选，注意别自动读）。
3. **截图/图片分享**：已走系统分享的图片文件 → `LibraryFile`，做缩略/预览即可。
4. 不建议：无障碍服务抓取其他 App 界面文字（高权限、合规风险大）。

---

### #14 置顶会自己掉

**根因（明确）**

- `entry_editor_page.dart:250-260` `_save()` 里 `Entry(...)` **没有传 `pinned`**（也没传 `trashedAt`），默认 `pinned = false`。
- `EntryRepository.saveEntry` 是整行 `ConflictAlgorithm.replace`（`entry_repository.dart:82-97`），于是：**置顶 → 打开编辑 → 保存（哪怕只改一个字）→ 置顶被清掉**。
- `togglePinned` 自身没问题（`copyWith(pinned: !entry.pinned)`，不动 `updatedAt`）。这也解释了为什么"打开之后置顶就没了"。

**修复思路**

- 最直接：`Entry(..., pinned: base?.pinned ?? false)`；更稳：用 `base?.copyWith(...) ?? Entry(...)`，避免以后再加字段又漏。
- 补测试：`widget_test.dart` / `entry_repository_test.dart`：置顶 → 编辑保存 → 仍置顶、仍在置顶分组；`entry_editor_page` 保存后 `updatedAt`、历史条数符合新口径（#11）。

---

### #15 学习和工作彻底隔离开（分区）

**现状**：一个账号一个 SQLite 库、一条时间轴，`category` 只是条目上的字符串字段（可筛选）；「我的」里可以管理分类/标签。用户自己也说"当前这个分类就可以解决"。

**可选做法**

1. **不开发**：约定用「学习 / 工作」两个分类 + 标签，现有分类筛选与快捷胶囊即可；最多在分类管理里支持把常用分类置顶。
2. **轻量分区**：给 `Entry` 加 `space`（学习/工作/自定义）字段，顶部提供切换器，条目列表/日历/搜索/统计都按当前 space 过滤；分类、标签仍共享。
3. **彻底隔离**：`AppDatabase` 按 space 分库（类似现有的按账号分库），备份/导出按 space；工作量大，也会让跨区搜索、同步指针复杂化。

建议先停在第 1 步，等有明确需求再做第 2 步。

---

### #17 Ctrl+A 只选中当前一行

**根因**

- 即时渲染编辑器「同一时间只有一个 `TextField`」（`live_markdown_editor.dart:348-375`），Ctrl+A 走 Flutter 的 `DefaultTextEditingShortcuts` → `SelectAllTextIntent` → `EditableText` 只全选它自己那一块（而块通常就是一行/一个段落）。所以只选中当前行。
- 原文模式（`_buildSourceBody` 单一 TextField）下 Ctrl+A 是全选，没问题。

**修复思路**

- 在 `LiveMarkdownEditor` 外层包 `Actions`，用 `Action.overridable` 覆盖 `SelectAllTextIntent`：触发时切到原文模式并把 `_bodyController.selection` 设为 `TextSelection(baseOffset: 0, extentOffset: text.length)`（最简单，也让 Ctrl+C 能复制全部）；或者与 #7 的跨块选区模型共用：把选区设为「第 0 块开头 → 最后一块末尾」并高亮。
- 注意覆盖范围：只在即时编辑器里覆盖，别影响 `TextField` 自己的全选；同时补 Windows 键盘测试。
- 参考：Flutter `Action` 文档就举了"多个 TextField 共享一个 SelectAllTextIntent"的例子；跨组件选择可用 `SelectionArea`。

---

### #18 局域网：再次连接还要重新确认；手机发现不了电脑

**现状确认（代码）**

- `nearby_page.dart:28-49`：每次打开「附近设备/分享条目」都 `new LanController(...)`，`dispose` 时 `stop()`。
- `lan_controller.dart:83`：`pairingCode = _code()` 每次实例化随机生成（6 位）；`_sessionToken` / `_connectedPeer` 只在内存（95-96），`stop()`（155-173）和 `disconnect()`（258-263）都会清空。没有任何持久化的"已配对/信任设备"。
- `lan_controller.dart:361-392` 的 `/connect`：先校验 6 位配对码，再**无条件**调用 `confirmConnect` 弹「允许连接？」（`nearby_page.dart:51-75`）。所以每次重连 = 输入新配对码 + 对方再点允许。
- 发现：`lan_controller.dart:296-334` 每 3 秒向 `255.255.255.255` 和**假设 /24 的** `a.b.c.255` 广播一次；对方 `_handleDatagram`（271-294）收包写入 `_peers`，12 秒没包就移除（336-347）。手机收到电脑的 `/connect` 单播请求后会弹确认并把 `_connectedPeer` 设为电脑（369-391），所以"电脑连手机时手机能收到通知"，但手机自己的设备列表里从来没有电脑。

**根因分析**

1. **重连要确认**：纯内存的会话 + 每次随机配对码，没有"配对一次、长期记住"的模型。
   - **现成参考就在仓库里**：旧版 0.7.2 已经有成熟实现：`web/js/app.js` 里的 `lanDb.peers`（每个已配对设备存一把 32 位 key），`tools/lan-host.mjs` 的 `state.peers` 落到 `state.json`；配对码只用于第一次配对，之后请求都带 key（见根 `README.md` 局域网同步章节「配对码只用于第一次配对；配对成功后双方各存一把 32 位密钥」）。
2. **手机发现不了电脑（电脑能发现手机）**：发现是"各自周期广播 + 被动听"，对 Windows 端不友好：
   - Windows 常常有多个网卡（以太网/Wi-Fi + Hyper-V/WSL/VPN/蓝牙等虚拟网卡）。未绑定网卡的 socket 发 `255.255.255.255` 时由系统路由选出口，很可能从虚拟网卡出去了，到不了手机所在 Wi-Fi；而手机通常只有 Wi-Fi 一个出口，所以手机→电脑能到。
   - `_subnetBroadcasts()`（319-334）用 `a.b.c.255` 假设 /24，路由器若是 /23、/22 等，算出来的不是广播地址。
   - 手机端没有申请 `WifiManager.MulticastLock`（`AndroidManifest.xml:6` 声明了 `CHANGE_WIFI_MULTICAST_STATE` 但代码没用），部分机型/路由器省电策略会丢广播；电脑侧 Windows 防火墙入站 UDP 45873 未放行时也会出现单向能发现。
   - 另外本项目 `targetSdk = 36`（Flutter 默认），Android 17（SDK 37）开始本地网络需要运行时权限 `ACCESS_LOCAL_NETWORK`，升级 targetSdk 前要提前适配。
   - **旧版参考**：`android/src/com/quizbook/local/LanDiscovery.java` 是「扫描方发 `QB_DISCOVER_V1` 到广播 → 对方单播回复」的问答式，且旧版页面有「手动输入地址」兜底；问答式里请求是从扫描方自己的接口发出去的，回复是单播，天然绕开"对方广播出不去"的问题。

**修复思路**

1. **配对记忆**
   - 新增已配对设备表/存储（SQLite `paired_peers` 或 SharedPreferences）：`peerId`、`name`、`lastHost`、`lastPort`、`sharedSecret`（32 字节随机）、`pairedAt`、`lastSeen`。
   - 配对码改为**设备级持久**（存在本机，不随页面打开重生成）；第一次配对流程保持「配对码 + 对方确认」，成功后双方互换/各自保存 `sharedSecret`。
   - 之后的 `/connect` 带 `fromId + HMAC-SHA256(sharedSecret, nonce)`，校验通过**自动建会话，不再弹确认框**；页面直接显示已配对设备并可一键连接。`/offer`（接收文件）仍可保留确认或对已配对设备提供「信任此设备，不再询问」。
   - 设置里加「已配对设备」管理（改名/删除/解除配对）。`stop()` 不要清配对表，只清会话。
2. **发现**
   - 主方案改成「扫描请求 → 单播应答」（参考旧版 `LanDiscovery.java`）：点击/进入页面时发 2-3 次查询，每个在线设备回一条单播；同时保留周期应答以便新设备加入。
   - 广播按网卡来：`NetworkInterface.list()` 后对每个网卡单独 bind/send；能拿到子网掩码就按掩码算广播地址，拿不到就同时发 `255.255.255.255` + `x.y.z.255`；记录每台设备"从哪张网卡收到"。
   - 加「手动输入 IP:端口」兜底（旧版有），这样即使广播全挂，手机也能直连电脑。
   - Android：接收期间申请 `MulticastLock`；后续升 targetSdk 37 时按官方要求申请本地网络权限。
   - Windows：安装包/首次运行时提示放行防火墙 UDP 45873（或文档说明）。
3. **验证**：`lan_controller_test.dart` 增加"配对后二次连接不触发 confirmConnect"的单元测试；真机双设备（手机 + Windows）走一遍：首次配对 → 关页面重开 → 直接连接；手机端能否列出电脑；手动 IP 连接。

**风险**：涉及安全模型（密钥存储、自动放行范围），需要确认"已配对设备自动连接"的边界；双设备验证必须在真机/真 Windows 上做，单测只能覆盖协议逻辑。

---

## 2. 可参考的实现清单

**仓库内（最有价值，都是现成代码）**

- 局域网配对记忆：`web/js/app.js`（`lanDb.peers`、每设备 key、配对请求）、`tools/lan-host.mjs`（`state.peers` 持久化、`/qb/pair/*`、UDP 应答）、根 `README.md`「局域网同步」章节。
- 局域网发现：`android/src/com/quizbook/local/LanDiscovery.java`（问答式扫描、子网广播、本机 IP）。
- 暗色骨架：`flutter_app/lib/core/theme/app_theme.dart`（`AppTheme.dark`）、`state/settings_controller.dart`（`themeMode` 读写）。
- 弹层/筛选/选择器样式：`features/entries/filter_sheet.dart`、`features/taxonomy/taxonomy_pickers.dart`、`widgets/name_input_dialog.dart`。
- 分享包/导入：`data/share/entry_share.dart`、`state/session_controller.dart`（`importSharedEntries`）、`features/inbox/inbox_page.dart`、`android/.../MainActivity.kt`（`handleShareIntent`）。
- 现有测试：`test/editor_focus_test.dart`、`test/live_markdown_editor_test.dart`、`test/markdown_blocks_test.dart`、`test/lan_controller_test.dart`、`test/entry_repository_test.dart`、`test/widget_test.dart`、`test/entry_linked_files_test.dart`、`test/markdown_view_test.dart`。

**外部文档 / 包**

- `share_plus`（pub.dev，当前 13.x）：`SharePlus.instance.share(ShareParams(text/files/subject))`，Android 封装 `ACTION_SEND` 系统分享面板。
- Flutter `Action` / `SelectAllTextIntent` 文档：多个 `TextField` 共用一次全选的官方示例；`SelectionArea` 跨组件选择。
- Android「网络服务发现 NSD / `NsdManager`」：mDNS/DNS-SD 作为广播发现的替代或补充。
- Android「本地网络权限」文档：Android 17（SDK 37）起本地网络需 `ACCESS_LOCAL_NETWORK`；targetSdk 36 及以下仍用 `INTERNET` 隐式获得。
- 飞书开放平台「自定义机器人使用指南」：群自定义机器人 webhook，无需管理员审核，适合单向推送到群。

---

## 3. 建议的落地顺序

| 批次 | 内容 | 说明 |
|---|---|---|
| P0-1 | #14 置顶、#10 查看页勾选、#11 概览口径 | 都是小改、可单元/组件测试，先止血 |
| P0-2 | #1 空标题/空标记块、#5 空任务块点不到、#17 Ctrl+A | 编辑器小修（#12 已改 §4，归 P1） |
| P1-1 | #3/#16 分享重构（先选应用内条目、多选/搜索/过滤、系统分享） | 顺带把 #8 的第一步做掉 |
| P1-2 | #2 深色主题（调色板 + 入口 + 全量替换 + 页面回归） | 面广，单独跑一轮视觉验收 |
| P1-3 | #6 点击定位光标、#7 原文模式选中/移动到 | 与编辑器相关，一起回归焦点/IME |
| P1-4 | #18 局域网配对记忆 + 发现改造 | 需两台真机联调（手机 + Windows 电脑） |
| P2 | #15 分区、#4 页面逻辑细化、单 EditableText 编辑器 | 需要先和用户确认范围 |

**待确认**

- #4 具体指哪个页面、哪段流程？
- #13 期望是「把别处内容送进来」还是「在拾笺里内嵌打开别的应用」？（后者系统不允许，只能跳转）
- #15 是否接受先用分类解决，不做独立数据库？
- #18 首次配对后自动连接的安全边界（是否所有已配对设备都免确认；文件接收是否也要免确认）？

---

## 4. 追加需求（2026-12-27）：停用「关联资料」字段，改成正文内引用（Obsidian 式）

> 用户要点：不想再考虑「关联资料表」，旧数据要能直接用；希望像 Obsidian 一样在文章任意位置引用别的条目/资料——工具栏加一个按钮 → 快速搜索 → 插入引用 → 在渲染结果里点一下就能跳过去；跳过去后要能回来。

### 4.1 现状：其实没有独立的「关联资料表」

- 数据库 `entries` 表只有一列 `linked_file_ids TEXT NOT NULL DEFAULT '[]'`（JSON 数组，存 `files.id`），见 `flutter_app/lib/data/db/app_database.dart:58-73`（列在第 66 行）；`files` 表是资料库本身（`101-115`），**没有中间表**。
- 模型：`Entry.linkedFileIds`（`data/models/entry.dart:55, 72, 85, 102, 143`）。
- 用到它的 UI：
  - 编辑页顶部「关联资料」胶囊（`entry_editor_page.dart:759-766`）、选择弹层 `_pickLinkedFiles`（`553-715`）、状态 `_linkedFileIds`（`40, 76, 208, 256, 322, 712`）。
  - 详情页「关联资料 N 篇」+ 打开按钮 + 「资料已丢失」（`entry_detail_page.dart:312-320, 327-389`）。
  - 条目卡片上的回形针计数（`entry_card.dart:119-147`）。
- 其它耦合：导出 ZIP 的 `linkedFileIds`/`paperId`（`data_exporter.dart:159-187`）；旧版导入（`legacy_importer.dart:350-387`）；分享包固定写 `[]`（`entry_share.dart:92`）；同步指纹 `'files': entry.linkedFileIds`（`session_controller.dart:282`）；`file_<id>` 资料条目的识别与生成（`session_controller.dart:539-548`、`data_exporter.dart:159-175`、`legacy_importer.dart:462-474`）。
- 测试里 11 个文件、20 处引用（核心是整篇测这套行为的 `test/entry_linked_files_test.dart`）。

**结论**：所谓「删表」= 停用这一列 + 去掉相关 UI/读写，**不需要动表结构**。

### 4.2 数据库要不要改？旧数据怎么办？

**不用改数据库、不用升版本、也不建议 `DROP COLUMN`**（SQLite 3.35+ 才支持删列，Android 各系统自带 SQLite 版本参差，风险大且没收益）。列保留在表里，只是不再读写。

旧数据迁移（一次性、幂等）：

1. 应用启动/加载条目后，扫一遍 `linked_file_ids` 非空的条目；**跳过 `id == 'file_<fileId>'` 的资料条目**（它们的 `linked_file_ids` 是结构性标记，不是用户关联）。
2. 把每个 file id 转成正文末尾的引用（格式见 §4.4），然后把这列的 `linked_file_ids` 写回 `[]`。已经是 `[]` 的不会再处理，重复启动不会重复追加。
3. 迁移**不改 `updatedAt`、不写编辑历史**，否则旧条目会被刷到「今天」和「每日概览」里（与 #11 口径一致）。
4. 文件已丢失的 id 也照样转成引用（文本写「资料 <id>」），点击时提示已丢失——不要静默丢数据。
5. 之后所有新写入一律 `linked_file_ids = []`；列留作遗留字段。

兼容链路：

- **旧 ZIP / 0.7.2 备份导入**（`legacy_importer.dart`）：继续读 `linkedFileIds` / `paperId`，但导入时直接转成正文引用，不再依赖 `linked_file_ids`。
- **导出**（`data_exporter.dart`）：`linkedFileIds` / `paperId` 字段继续按旧格式输出（值为 `[]` / `''`，对旧版兼容）；`file_<id>` 资料条目的识别改成按 `id.startsWith('file_')` + `filesById` 判断，不再依赖 `linkedFileIds`。
- **同步指纹**（`session_controller.dart:282`）：去掉 `'files': entry.linkedFileIds`，payload `'version': 3 → 4`。迁移后指纹会变一次，界面可能显示「本机较新 / 两端不同」——预期的一次性变化，更新说明里提一句即可。
- **分享包**（`entry_share.dart`）：不受影响（本来就是 `[]`）；新增的正文引用会随正文发出，但接收方没有目标条目，点击按「不存在」处理。

### 4.3 文内引用设计（Obsidian 式）

#### 语法/链接格式

| 方案 | 写法 | 优点 | 缺点 |
|---|---|---|---|
| **A. 稳定 ID 的 Markdown 链接（推荐先做）** | 条目 `[显示文字](shijian-entry://<entryId>)`；资料 `[文件名](shijian-file://<fileId>)` | 复用现有 Markdown 渲染与 `shijian-file://` 方案；重命名/重名不断链；改动最小 | 原文模式里 ID 不好看 |
| B. Obsidian wiki 链接 | `[[条目标题]]`、`[[标题\|显示]]`、`![[图片名]]` | 写法直观 | 需要自写预处理（还要避开代码块），重名/改名会断链，工作量大 |

建议先做 **A**。以后想要 `[[...]]` 的观感，可以在渲染/输入前把 `[[标题]]` 转成 A 的链接（存储仍是 ID，避免断链）。

- 已有约定：`![说明](shijian-file://<fileId>)` 是图片嵌入（`markdown_view.dart:40-54` 的 `imageBuilder` 处理）；`[文字](shijian-file://<fileId>)`（无 `!`）就是资料引用，两者天然区分。
- 新增 scheme：`shijian-entry://<entryId>`（条目引用）。

#### 点击行为

- `MarkdownView.onTapLink` 目前一律 `launchUrl(externalApplication)`（`widgets/markdown_view.dart:156-164`）。需要加内部 scheme 分支（或 `onOpenEntry` / `onOpenFile` 回调）：
  - `shijian-entry://` → `Navigator.push(EntryDetailPage(entryId: ...))`
  - `shijian-file://` → 复用 `FilesController.open(file)`（和现在详情页打开关联资料一致；找不到给提示）
  - 其它 scheme → 保持外部浏览器
- 即时渲染编辑器的渲染块里：探针验证「点在块的链接文字上，被链接的 TapGestureRecognizer 命中，整块不会进入编辑态（不会出现 TextField）」，所以渲染态点引用可以直接跳；要编辑那一行就点文字以外的地方进入源码态。
- 从编辑页点引用跳走时：编辑页留在路由栈里（`push` 详情页），详情页左上角返回 / Android 系统返回键回到编辑页，内容还在（草稿机制会自动保存）。连续跳多层想一键回到起点，可以后续加「返回上一个来源」历史栈（Obsidian 的 back/forward）——可选增强。
- 失效目标：条目被删/进回收站 → 现有详情页会显示「这条内容已经不在了」；资料丢失 → 提示「原件不存在，可能已被清理」。
- 目标改名：A 方案里链接的显示文字是写入时的标题，不会自动跟着变（可以用 resolver 在渲染时替换成最新标题，属于可选优化）。

#### 插入入口（工具栏）

- `MarkdownToolbar._allTools`（`markdown_toolbar.dart:38-129`）新增一个工具（如 `id: 'reference'`、label「引用」、图标 `Icons.bookmark_added_outlined` 或 `Icons.link`），并加入 `defaultOrder`。已有用户保存的工具栏顺序 `markdown_toolbar_order.v1` 里没有该 id，`_orderedTools`（`131-142`）会自动把它补到末尾，**无需迁移设置**。
- 点击后弹「引用」选择层：
  - 搜索框：条目按标题/正文/分类/标签（复用 `EntriesController.visible` 那套匹配），资料按名称/分类；
  - 分类筛选胶囊（参考 `filter_sheet.dart` 的样式）；可分段「条目 / 资料」，或一个列表分组显示；
  - 排除当前条目本身；点一项即插入。
- 插入内容：`[标题](shijian-entry://<id>)` 或 `[文件名](shijian-file://<id>)`，插到当前光标位置，光标放在链接之后——在即时渲染态用 `_activeBodyController`、原文模式用 `_bodyController`，与现有工具栏一致（`markdown_toolbar.dart:144-151`）；可在 `MarkdownEditing` 加一个 `reference(controller, label, href)` 小工具（参考现有 `wrap/insert`，`markdown_editing.dart:27-67`）。
- 与现有 `link` 工具（插入 `[文字](https://)` 外部链接）并存，互不影响。

#### 失效与边界

- 不做级联改写（不改链接文字、不删链接），和 Obsidian 的未解析链接类似。
- 分享出去的条目里引用会失效（目标条目不在对方库里）——可接受；后续可在分享前提示「本文引用了 N 个未随分享带出的条目」。
- 导出 ZIP 里引用以 `shijian-entry://` 原样留在正文；旧版不认识这个 scheme，只会当普通外部链接（打不开），不影响文本。

### 4.4 旧「关联资料」迁移后的样子（示例）

原条目 `linked_file_ids = ["f1","f2"]`，迁移后在正文末尾追加：

```
---

引用资料：
- [复习提纲](shijian-file://f1)
- [错题照片](shijian-file://f2)
```

名称从 `files` 表查；查不到就写 `[资料 <id>](shijian-file://<id>)`。写进正文后它就是普通文本，可自由编辑/删除；重复迁移会因 `linked_file_ids` 已清空而跳过。资料条目 `file_<id>` 不追加。

### 4.5 改动面与工作量

| 改动 | 位置 | 量 |
|---|---|---|
| 删编辑页「关联资料」胶囊 / 弹层 / 状态 | `entry_editor_page.dart` | 删约 200 行 |
| 删详情页关联资料区、卡片回形针计数 | `entry_detail_page.dart`、`entry_card.dart` | 删约 90 行 |
| 一次性迁移：旧 `linked_file_ids` → 正文引用 + 清空 | 新迁移函数（启动/加载后执行） | 中 |
| 导出 / 旧版导入 / 同步指纹适配 | `data_exporter.dart`、`legacy_importer.dart`、`session_controller.dart` | 中 |
| 新 `shijian-entry://` + `MarkdownView` 内部链接分支 | `markdown_view.dart`、详情页/编辑页传回调 | 中 |
| 工具栏「引用」按钮 + 搜索选择层 + 插入 helper | `markdown_toolbar.dart`、新 sheet、`markdown_editing.dart` | 中 |
| 测试：重写 `entry_linked_files_test.dart`；清理/改写 11 个测试文件里的 20 处引用；新增迁移、链接点击、工具栏插入测试 | `test/*` | 中 |

### 4.6 参考

- 现有 `shijian-file://` 图片方案（`markdown_view.dart:40-54`）与 `MarkdownEditing.wrap/insert`（`markdown_editing.dart:27-67`）。
- `MarkdownView.onTapLink`（`markdown_view.dart:156-164`）——加内部 scheme 分支的位置。
- Obsidian 的 wiki link / 返回导航体验（`[[...]]`、`Cmd/Ctrl+点击`、back/forward）。
- 旧版导出里的 `linkedFileIds` / `paperId`（`data_exporter.dart:185-187`）——导入兼容要读。

### 4.7 待确认

1. 旧数据迁移时，引用统一追加到正文**末尾**（带「引用资料」分隔块）可以吗？还是希望放开头/其他位置？
2. 引用语法用「稳定 ID 的 Markdown 链接（推荐）」还是必须做成 `[[标题]]` 的 Obsidian 写法？
3. 从编辑页点引用跳转后，是「push 详情页 + 返回键回来」即可，还是要做一键「返回上一来源」？
4. 删除条目/资料时，要不要提示「有 N 篇引用了它」？（可选）

---

## 5. 修复包与人工验证清单（2026-12-27 晚）

### 5.1 产物（8.3.3，版本号未改）

| 文件 | 大小 | SHA256 |
|---|---|---|
| `flutter_app/dist/8.3.3/QuizBook-8.3.3-Android-arm64.apk` | 22773282 B | `56faa3a160b44e36f14d24c12629f212c0c7760ca4fd04ad91941307f45b09af` |
| `flutter_app/dist/8.3.3/QuizBook-8.3.3-Windows-Setup.exe` | 12344300 B | `9e0023a46681b5ab9c1bb4d21d04cfbd6e2edb6d69610846faf1d58ad68806f4` |
| `flutter_app/dist/8.3.3/QuizBook-8.3.3-Windows-x64.zip` | 14715163 B | `804ecbc985ce5671a268989d555433102d23bdd91ccd43aaafda37c87e88bff3` |

构建方式：`pwsh -NoProfile -File scripts/verify.ps1 -BuildApk`（内含 analyze + 全量 test + ABI 校验）、`scripts/build_windows_installer.ps1`，便携包用 `Compress-Archive build/windows/x64/runner/Release/*`。
APK 用项目 `android/key.properties` 的 release 签名，可直接覆盖安装旧 8.3.3（数据保留）。
已在安卓平板 `23043RP34C`（Android 14 / API 34）`adb install -r` 成功、冷启动进入恢复的草稿页且日志无 fatal/ANR。**没有手机设备，手机布局仍未验证。**

> 注意：`flutter build apk --target-platform android-arm64` 生成的包里仍带 `armeabi-v7a`/`x86_64` 目录下的 `libdartjni.so`、`libdatastore_shared_counter.so`（解压后约 208 KB），只是 `libflutter/libapp/libsqlite3` 只有 arm64 —— 这是插件 AAR 预置的 .so，不影响 64 位手机安装运行，但「单 ABI 包」的说法不严谨。

### 5.2 电脑上怎么点（每条对应一个 P0）

1. **#1 空标题**：新建条目 → 输入 `#` + 空格 → 回车 → 上一行留下灰色的 `#`，高度不塌，点它可继续编辑。
2. **#1 其它标记**：`## `、`- `、`1. `、`> ` 重复上面的操作，标记都要保留在渲染态、可点击。
3. **#5 空任务块/空行**：输入 `- [ ] ` 回车，空勾选行的文字区点一下应进入编辑；连按两次回车，空行高度不塌。
4. **#17 Ctrl+A**：即时渲染里按 Ctrl+A → 整篇切到原文模式并全选（不是只选当前块）。
5. **#14 置顶**：置顶一条 → 进编辑改一个字 → 保存 → 仍在置顶区。
6. **#11 无改动保存**：打开条目只翻看不动内容 → 返回列表 → 日历概览里它的日期与「本月 N 条」不变；详情页重选同一分类/标签也不应写库。
7. **#11 日历筛选**：日历页点筛选 → 选分类或标签 → 本月统计与当天列表同步变少；「全部」清空。
8. **#10 详情页勾选**：详情页点任务方框 → 立即变化，重开仍是勾选；编辑页正文同步。

### 5.3 手机上怎么点

`adb install -r flutter_app/dist/8.3.3/QuizBook-8.3.3-Android-arm64.apk`（或把 APK 传到手机点安装），重复 1~3、5~8；Ctrl+A 需要外接键盘或在桌面版验证。重点看窄屏下空标记行、空任务行的可点区域是否好按。

### 5.4 不装包也能验

```powershell
cd flutter_app
flutter analyze --no-pub
flutter test --no-pub
pwsh -NoProfile -File scripts/verify.ps1
```
