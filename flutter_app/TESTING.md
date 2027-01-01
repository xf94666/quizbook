# 拾笺 Flutter 测试与验收方法

这份文档是 `flutter_app` 的统一测试入口：记录当前功能、对应的自动化检查、焦点/键盘类问题的专门验证方法，以及发布前的固定命令。改代码前先看「按改动选测试」，修完 bug 按「修 bug 流程」先补回归测试再提交。

## 1. 一键命令

在 `flutter_app` 目录执行：

```powershell
# 日常门禁：analyze + 全量单元/Widget 测试（约 10 秒）
pwsh -NoProfile -File scripts/verify.ps1

# 发布门禁：再加 arm64 单架构 APK 构建与架构校验
pwsh -NoProfile -File scripts/verify.ps1 -BuildApk

# 需要模拟器包时单独构建 x86_64，并校验架构
pwsh -NoProfile -File scripts/verify.ps1 -BuildEmulator

# Windows 桌面构建回归
pwsh -NoProfile -File scripts/verify.ps1 -BuildWindows

# Windows 安装器（需要 Inno Setup 6，支持覆盖升级）
pwsh -NoProfile -File scripts/build_windows_installer.ps1
```

本机未把 Flutter 加入 PATH 时，脚本会自动使用 `../.local/flutter-sdk/bin/flutter.bat`。

改编辑器、表格、撤销或焦点相关代码时，先跑定向测试（更快定位）：

```powershell
..\.local\flutter-sdk\bin\flutter.bat test --no-pub `
  test\editor_focus_test.dart `
  test\live_markdown_editor_test.dart `
  test\markdown_blocks_test.dart `
  test\edit_history_test.dart `
  test\widget_test.dart
```

## 2. 测试分层与职责

| 层级 | 用什么 | 擅长发现 | 不能替代 |
| --- | --- | --- | --- |
| 静态检查 | `flutter analyze --no-pub` | 类型错误、未定义引用、废弃 API、拼写错误 | 运行时交互 |
| 单元测试 | `flutter test` 中的 `test()` | 数据模型、SQLite 仓库、导入导出/备份校验、Markdown 解析、历史栈、控制器逻辑 | 页面真实布局和焦点 |
| Widget 行为测试 | `testWidgets()` + 假仓库/真实页面 | 用户点击流程、页面跳转、渲染结构、焦点/键盘输入连接、溢出和异常 | 真机权限、OEM 输入法、Android 原生目录 |
| 集成冒烟 | `integration_test/`（Windows 启动、账号登录） | 应用真实启动、真实平台通道、服务器联调 | 大多数 UI 边界；依赖环境，不能替代快速回归 |
| 构建与产物检查 | `scripts/verify.ps1 -BuildApk/-BuildEmulator/-BuildWindows` | Dart/Kotlin 编译、APK 架构、产物大小与哈希 | 业务行为 |

## 3. 焦点与键盘（IME）测试规范

之前反复出现的「焦点消失 / 键盘收起」不能只测 `FocusNode.hasFocus`：Flutter 里 `hasFocus` 可能还是 `true`，但旧的 `EditableText` 被重建后没有重新连接输入法，表现为键盘关闭、无法继续输入。

所有涉及输入框增删、换行、切换块的测试，至少断言以下三件事：

1. 恰好一个 `EditableText` 的 `focusNode.hasFocus == true`；
2. `tester.testTextInput.isVisible == true`（输入法连接存在）；
3. 对换行、连续输入、切换编辑块等应保持连接的操作，检查 `tester.testTextInput.log` 在操作后没有 `TextInput.clearClient` 和 `TextInput.hide`。

实现上的两个关键点（改动时不要退回旧写法）：

- 即时编辑器的活动 `TextField` 必须由稳定的 `GlobalKey` 承载，按回车拆块或切换编辑块时让同一个 `EditableText` 在列表中移动，而不是销毁重建。
- 表格单元格的 `TextEditingController`、`FocusNode`、`GlobalKey` 必须一起随行列增删迁移；`TextField` 自身的 key 不能依赖会变化的行列下标。

这些规则由 `test/editor_focus_test.dart` 和 `test/live_markdown_editor_test.dart` 自动覆盖。

## 4. 当前功能 → 自动化检测矩阵

| 功能 | 主要用户行为/风险 | 自动化测试 | 说明 |
| --- | --- | --- | --- |
| 条目 CRUD、时间轴排序、搜索/筛选、置顶、回收站、更多菜单 | 新增/保存/列表排序/筛选/还原/过期清理；编辑保存保留置顶；无改动保存不刷新 `updatedAt`/不加历史；列表/详情/编辑页更多菜单由同一动作矩阵决定（列表/详情含置顶/编辑/分享/复制全文/历史/外开/删除，编辑已有条目含置顶/分享/复制/历史/外开/存为模板/删除，新建仅分享/复制/选模板/存为模板）；置顶状态保存不覆盖 | `entry_repository_test.dart`、`entry_more_menu_test.dart`、`widget_test.dart` | 假仓库与真实 SQLite 仓库都有；#23 |
| 卡片布局 | 分类名长短不改变右侧三个点位置 | `entry_card_alignment_test.dart` | 组件级布局回归 |
| 分类/标签管理 | 新建、改名、删除、联动条目与模板 | `entry_repository_test.dart`、`widget_test.dart`、`template_repository_test.dart` | 管理页与选择弹层 |
| 模板 | 新建/编辑/删除、JSON 往返、分类标签联动 | `template_repository_test.dart` | 模板入口页面级流程用于后续继续补 widget 用例 |
| 旧数据库兼容 | 旧 `kind` 列保留、v5 升级 v6 | `entry_db_compat_test.dart`、`template_repository_test.dart` | 使用真实 SQLite 迁移 |
| 本地资料文件 | 文件元数据、缺失回退 | `files_controller_test.dart`、`entry_linked_files_test.dart` | |
| 条目关联资料（入口已移除） | 旧 `linkedFileIds` 数据原样保留（导出/同步指纹依赖）；详情页/编辑页不再显示关联资料列表与添加资料入口；资料条目空正文提示用其他应用打开 | `entry_linked_files_test.dart` | 2027-01-01 删除 #21 添加入口，只保留正文内「插入文档」 |
| 编辑页与即时渲染 | 点击进入源码、回车拆块、工具栏插入代码/表格/图片/内部文档链接不拆碎；只有标记的块（`# `、`## `、`- `、`1. `、`> `）在渲染态不显示标记字符、按对应样式留空行高度并可点回编辑；连续空行/空格行逐个保留一行高度不折叠、原文不变，详情预览与编辑页规则一致；纯空白行原样保留；空任务块文字区可点进编辑；编辑页顶栏模式切换/保存为图标按钮（tooltip/Semantics/原文态选中底） | `live_markdown_editor_test.dart`、`markdown_blocks_test.dart`、`markdown_view_test.dart`、`markdown_tools_all_test.dart`、`markdown_editing_test.dart`、`editor_focus_test.dart`、`widget_test.dart` | 含输入连接回归；#25/#26 |
| 编辑页滚动与手机布局 | 从预览滑到中间进编辑按正文块锚点恢复位置（纯文字/图文混排/图片异步加载/代码块表格不偏，用户手动滚动后不被拉回，旧比例兜底）；手机（最短边 `<600`）头部标题胶囊默认收起可展开、输入时隐藏统计栏只留工具栏并带撤销/重做；平板保持统计栏常驻 | `live_markdown_editor_test.dart`、`widget_test.dart`（手机编辑页…、从预览滑到中间进入编辑…、按正文块锚点定位…、按块锚点恢复图文混排…、原文预览进入编辑…） | B13/B14/B16 |
| 详情页目录、内部链接与复制全文 | 目录不再放正文顶部：无标题不显示、原文模式隐藏、手机顶栏目录按钮打开右侧抽屉（长目录抽屉内独立滚动、跳转后关闭、中段可重开）、宽屏 ≥900 常驻右侧栏；详情页/编辑页更多菜单一键复制正文原文（保留代码/表格/任务/空白，编辑页取实时内容），空正文或纯空白给提示不写剪贴板；工具栏「插入文档」选择页与分享页复用主页同款搜索与筛选（常用分类最多 4 个 + 更多筛选含标签、不提供新建）、排除当前条目，插入 `shijian-entry://<id>`，详情与编辑渲染态点击跳转并返回，失效目标提示 | `markdown_blocks_test.dart`（extractHeadings）、`markdown_editing_test.dart`、`widget_test.dart` | 覆盖 #24/#25、B17/B19 |
| 编辑焦点/键盘 | 回车换行、切换块、表格增删行列、单元格内输入换行后焦点和键盘保持；即时渲染 Ctrl+A 切原文并全选整篇 | `editor_focus_test.dart`、`live_markdown_editor_test.dart`、`widget_test.dart` | 必测三层断言见 §3 |
| 表格编辑 | 任意行列选择/插入/删除、删最后列移除整表、对齐、横向滚动、部分选择 | `markdown_blocks_test.dart`、`live_markdown_editor_test.dart`、`editor_focus_test.dart` | 覆盖行号选中不取消选择 |
| 撤销/重做 | 连续输入合并、结构操作独立成步、redo 截断、编辑页/表格/字数行按钮 | `edit_history_test.dart`、`widget_test.dart`、`live_markdown_editor_test.dart` | 含整表删除后撤销恢复 |
| Markdown 编辑命令 | 加粗/斜体/列表/标题/代码块/链接/内部文档链接/表格等生成的 Markdown 都可解析；内部链接标题方括号转义 | `markdown_editing_test.dart`、`markdown_tools_all_test.dart`、`markdown_blocks_test.dart` | #25 |
| Markdown 渲染 | 标题、强调、删除线、代码块、引用、列表、任务、表格、图片占位、单换行、窄屏表格不溢出；传 `onToggleTask` 时勾选框可点并回调下标，不传时保持只读图标；详情页多个分离任务块勾选后可取消且不误改其他项；预览页连续快速点多个任务不丢前一次、连续点同一任务可取消（保存未落盘时也即时生效）；顶部原文/渲染切换按钮显示当前状态；`shijian-entry://` 内部链接走 `onOpenEntry` 回调而不是外部浏览器，未知/缺失目标提示 | `markdown_rendering_all_test.dart`、`markdown_view_test.dart`、`widget_test.dart` | #25；详情页任务勾选与顶部状态见 `widget_test.dart`（S-37） |
| 日历概览 | 按天统计与列表；按分类/标签筛选（本月统计与当天列表同步过滤） | `widget_test.dart`（日历概览可按分类筛选） | 2026-12-27 新增 |
| 导出/导入 | manifest 校验、逐项校验、失败项、旧版 ZIP 导入、往返不重复 | `backup_verify_test.dart`、`data_exporter_test.dart`、`legacy_importer_test.dart` | 文件系统用临时目录 |
| 自动备份 | 写出带校验 ZIP、本地列表读取、保留份数 | `backup_verify_test.dart` | 安卓公共目录/卸载保留属于真机边界，见 §5 |
| 账号/同步 API | 地址归一化、登录、错误文案、同步检查 | `api_client_test.dart`、`session_controller_test.dart` | 网络用 mock；真实登录用 `integration_test/login_smoke_test.dart` |
| 局域网/待导入 | 接收确认、文件落盘、缓存列出/删除 | `lan_controller_test.dart`、`inbox_controller_test.dart` | |
| 更新检查 | 版本比较、Release 资产选择、同版本不提示 | `update_controller_test.dart` | |
| 应用启动/导航 | 首屏、底部三栏、编辑页流程、撤销操作；桌面宽屏顶部菜单栏（文件/编辑/视图/帮助）与手机窄屏隐藏菜单栏 | `widget_test.dart`、`integration_test/windows_start_test.dart` | B22 首版：桌面菜单栏仅宽屏桌面显示 |
| Windows 安装器/更新 | 优先选择 Setup 安装器、静默覆盖当前目录、保留数据 | `update_controller_test.dart`、`scripts/build_windows_installer.ps1` | Setup 编译与静默安装需实际执行脚本验证 |
| Android 构建产物 | 默认只出 arm64-v8a 手机包；模拟器另出 x86_64 | `scripts/verify.ps1 -BuildApk/-BuildEmulator` | 校验只含目标 ABI 的 `libflutter/libapp/libsqlite3` |

## 5. 无法在主机纯测的部分与替代方法

这些需要 Android 运行时或外部服务器，宿主测试不能假装覆盖：

- **Android 公共「下载/拾笺备份」写入、卸载后保留、MediaStore 列表**：`MainActivity.kt` 已通过 release 编译；在模拟器/真机上用 `adb install -r dist/...apk` 安装后，执行一次「立即备份」，再用 `adb shell ls /sdcard/Download/拾笺备份/` 与「备份记录」页面核对。不要用单元测试的临时目录结果声称真实公共目录通过。
- **Android 分享接收 / 系统打开文件**：需要真实 `Intent` 或 `adb shell am start` 触发，当前未进入全自动回归。
- **OEM 输入法键盘行为**：`TestTextInput` 能验证 Flutter 输入连接是否被 `clearClient/hide` 断开（本轮焦点 bug 的根因），但不同厂商键盘动画仍需模拟器/真机确认一次。
- **真实账号登录**：按 `README.md` 的账号联调章节启动本机临时服务器后运行 `integration_test/login_smoke_test.dart`；临时账号不要写入仓库。
- **真机/模拟器安装包**：手机用 `dist/8.7.2/QuizBook-8.7.2-Android-arm64.apk`，标准 Windows 模拟器用 `...-Android-x86_64.apk`；两者不能混用。安装统一走 `pwsh -NoProfile -File scripts/install_android.ps1`（自动定位 adb、检查 `adb_install_need_confirm`、校验 `installerPackageName=null`、启动并查崩溃），不要用文件管理器点 APK。
- **真机安装弹「允许安装」**：小米/HyperOS 上 `adb install -r` 若停下等确认，是 `adb_install_need_confirm=1`，跟「USB 调试」开关无关；判定和处理见 `docs/command-failure-playbook.md` §3.4。装完用 `adb shell dumpsys package com.quizbook.shijian | grep installerPackageName` 确认是 `null`（adb 装的）而不是文件管理器装的。

## 6. 修 Bug 的固定流程（避免反复出现）

1. 先在对应测试文件写一个会失败的用例，断言用户能观察到的结果（如文本、焦点、`testTextInput.isVisible`、日志里无 `clearClient/hide`）。
2. 只改根因；能在模型层回归的补 `test()`，只能在页面发生的补 `testWidgets()`。
3. 先跑目标文件，再跑 `scripts/verify.ps1` 全量门禁。
4. 把这类问题按 `.agents/skills/verify-quizbook/checklists.md` §4 的规则写回哨兵和本矩阵；新页面流程补到 `flutter_app/TESTING.md` 与本文件的矩阵。
5. 涉及 Android 发布产物时跑 `scripts/verify.ps1 -BuildApk`，把新的 arm64 APK 放到固定 `dist/` 目录后再交付。
