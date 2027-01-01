# SlipBook AI 接手状态

> 面向：AI 助手。新对话没有历史时，先读 `AGENTS.md`，再读本文件、[`docs/requirements.md`](../requirements.md) 和最近几条 [`docs/ai/CHANGELOG.md`](CHANGELOG.md)，涉及具体需求时再读 `docs/plans/` 或 `.agents/skills/` 对应 Skill。
> 更新时间：2027-01-01
> 代码基线：`v8.7.2`（`8.7.2+80702`）

## 项目地图

- `flutter_app/`：SlipBook Flutter 客户端（Android + Windows），版本见 `flutter_app/pubspec.yaml`，构建脚本在 `flutter_app/scripts/`，测试与验收见 `flutter_app/TESTING.md`。
- `server/`：账号、同步指针与桌面更新接口的 Node.js 服务（`server/server.js`）。
- `auth-center/`：独立账号中心服务（OAuth 与应用授权，`auth-center/server.mjs`）。
- `tests/`：服务端与回归测试（`tests/*-test.mjs`、`tests/doctester/`）。
- `tools/`：管理、反馈、文档自检（`check-docs.mjs`）等命令。
- `deploy/`：反向代理与部署配置。
- `docs/`：需求、计划、决策与 AI 状态；`docs/command-failure-playbook.md` 是命令排障手册。

## 当前基线与产品标识

- **应用名**：SlipBook（旧名 QuizBook / 拾笺）。
- **Android 包名**：`com.slipbook.app`。
- **Windows 安装目录**：`%LOCALAPPDATA%\Programs\SlipBook`；安装器 AppId：`{BA4AB293-6248-4A0F-ADD0-863B9344A137}`。
- **Windows 应用数据目录**：`%APPDATA%\com.slipbook\SlipBook`；启动阶段插件不可用时降级到 `%APPDATA%\com.slipbook\slipbook`。
- **Android 签名**：发版必须复用本机原始 keystore；证书 DN 保留 `CN=QuizBook`，目的是维持原签名身份，不能因改名重建密钥。keystore 路径、别名、证书指纹只记录在 `.local/dev-local.md`，不要写进仓库文档。
- **旧版数据迁移**：旧版 8.7.2 先「我的 → 导出全部数据」生成 ZIP，新版登录后导入；旧 id 去重导入，不携带 token。
- **分支/合并**：当前分支状态以 `git status --short --branch` 为准；合并、发版必须得到用户明确授权。

## 编辑器与 Markdown 渲染

- 即时渲染编辑器按 Markdown 块拆成多个输入框，同一时间只有一个活动块是 `TextField`，无法天然跨块选择；原文模式是覆盖全文的单一 `TextField`，可任意跨行选择/剪切/粘贴。`#7` 已定 ➖ 不作，原文模式保留现状。
- `splitMarkdownBlocks` 会把同类型连续列表行合并成块；`toggleTaskAtIndex` 依赖任务序号定位，改切块规则必须同步回归。
- 目录：详情页与编辑页共用 `extractHeadings`；手机端顶栏目录图标打开右侧 `endDrawer`，宽屏（≥900）右侧常驻栏，点击目录项用块 key + `Scrollable.ensureVisible` 跳转。编辑页渲染模式走 `LiveMarkdownEditor` 的块 key，原文模式需把标题块换算成字符位置再滚动定位。
- 阅读字号：标准 100% / 大号 115% / 特大 130%，只缩放详情页、编辑页正文区（原文 `TextField` 与渲染块），顶栏、标题、标签、工具栏不缩放。注意不要因 `MediaQuery` 重建导致 `MarkdownBody` 任务复选框索引跳变。
- B11 口径：编辑/预览一致靠块切分与渲染规则对齐，必须保留 Markdown 原文的空格、连续空行和标记块（纯空白行不归一成空串），不靠修改原文隐藏差异，否则会吞内容。
- 内部链接：`[文字](slipbook-entry://<entryId>)` 跳条目详情，`[文字](slipbook-file://<fileId>)` / `![说明](slipbook-file://<fileId>)` 打开资料或嵌入图片；#25 新增 `EntryLinkPickerPage` 和工具栏「插入文档」，未改数据库、未迁移旧数据、不携带目标条目随分享包发送。
- §4 设计要点（未实施）：`entries.linked_file_ids` 列保留为遗留字段但不 `DROP COLUMN`；启动/加载后做幂等迁移——跳过 `file_<id>` 资料条目，把非空的 file id 在正文末尾追加 `引用资料：` + `- [名称](slipbook-file://<id>)`（缺失文件也保留文字引用），清空该列，迁移不改 `updatedAt`/不写历史；新写入一律 `[]`；导出继续按旧格式输出 `[]` 兼容旧版；旧 ZIP/备份导入时把 `linkedFileIds` 转成正文引用；同步指纹去掉 `files` 字段并升 `version: 3→4`。待确认：引用统一追加到末尾是否可接受；用稳定 ID 的 Markdown 链接还是 `[[标题]]` 写法；是否需要「返回上一来源」；删除被引用项是否提示。

## 数据、备份与分享

- 数据库表：`entries / categories / tags / templates / files`；条目字段含 `id/title/body/category/tags/linkedFileIds/createdAt/updatedAt/history/pinned/trashedAt`。`linkedFileIds` 仍在用（旧导入/导出/分享/同步指纹）；不存在独立关联资料中间表。
- 资料附件：`importDocumentsDetailed` 按扩展名分流——`.md/.markdown` 读成普通条目（body=Markdown，`linkedFileIds=[]`），其他格式复制原件进资料库并建 `file_<id>` 资料条目（body 空、`linkedFileIds=[file.id]`）；`FilesController.open()` 调 `OpenFilex.open` 交给系统外部应用（手机可选 WPS），**不解析 Word/PDF 正文**。
- 备份：Android 10+ 用 `MediaStore.Downloads` 写公共 `Download/SlipBook备份/`，每次写入成功后只保留最新 1 份 `auto-*.zip`（`AutoBackupService.keepCount = 1`，Kotlin 侧 `backupKeepCount = 1`；写入/校验失败不删旧备份）；先写应用私有目录 zip 再尝试发布公共目录，失败时 `publicPath=null` 回退私有目录。#22 已按 `backup.location` 区分公共/私有目录说明。
- 条目分享包 `EntrySharePayload`（`.slipbook-entry` JSON）已保留 `history` 与原始 `updatedAt`（B20），但不带源条目 id、不带附件，`toEntry()` 每次生成新的 `shared_<uuid>`——这是同一篇重复分享会产生重复条目的直接根因；#27 共享文档须改为稳定 `docId` + 接收端映射复用。
- 旧 WebView 版已在 8.7.0 清理删除；历史过渡方案是旧版导出 ZIP（`data.json` + `docs/`，不含 token）再导入，该链路仅作历史参考，不再维护旧版构建。

## 局域网与多设备同步

- 现有「附近设备」：同局域网 UDP 45873 发现（`appTag = slipbook-lan-v1`）+ 本机 HTTP 临时端口 `/info` `/connect` `/offer` `/upload`，把收到文件放进 inbox 待导入，是一次性文件投送，不是数据库同步；`LanController` 仅在打开「附近设备」页时 `start()`，离开页面即停止。配对：设备级配对码 + 首次确认后下发 secret 存 SharedPreferences，重连用 HMAC-SHA256 免确认。`session.syncHash` 只是全库排序后 SHA-256 指针展示，不能当增量同步协议。
- 多设备同步调研结论：Wi-Fi Direct 不推荐做跨平台主方案（Android↔Windows 不可靠、iOS 不支持）；偶尔传输用 LocalSend 或现有「附近设备」（同一 Wi-Fi/手机热点），首次搬迁 20MB 用 USB 最快；App 内跨网络自动同步首选 WebDAV（坚果云，备选 InfiniCLOUD），每篇笔记一个文件 + 附件按哈希分开存放，按 `updated_at` 与上次同步版本判断上传/下载/冲突副本，不建服务器；Syncthing/微力同步只能同步普通文件夹，应用私有目录读不到；免费云数据库不是首选；不要同步整个 SQLite 文件；修改时间以笔记 `updated_at` 为准；冲突至少留副本；坚果云免费版约 30 分钟 600 次请求，需批量列目录、只传变化。
- #27 局域网共享文档的方案与 5 个待确认口径见 [`docs/plans/27-local-shared-docs.md`](../plans/27-local-shared-docs.md)。

## 桌面端与 Windows 打包

- B22 首版（8.7.0）：`win32_window.cpp` 处理 `WM_GETMINMAXINFO` 按 DPI 把最小拖拽尺寸限制为 900×600 逻辑像素；`app_shell.dart` 在宽屏（≥900 且桌面平台）左侧栏上方加 36px 顶部菜单栏（文件：新建条目 Ctrl+N、导入文件；编辑：查找 Ctrl+F；视图：条目/日历/我的 Ctrl+1/2/3、阅读字号标准/大号/特大；帮助：检查更新、运行日志、关于 SlipBook），沿用 A1 配色。深度项（双栏/三栏、窗口位置大小记忆、右键菜单、完整键盘导航/快捷键自定义等）未做。
- Windows 启动崩溃（8.7.0 → 8.7.1）：根因是打包后的 `app.so` 缺少 Dart 插件注册，启动即抛 `MissingPluginException`（`shared_preferences`）；修复为启动阶段插件不可用时降级为内存偏好存储，并用 `%APPDATA%\com.slipbook\slipbook` 兜底数据目录，同时打包脚本增加 `check_windows_bundle.ps1` 静态校验注册符号并纳入哨兵 S-36。原则：局部插件/小组件失败应降级，不应拖垮整个应用启动。
- Windows 构建卡在 MSVC `link.exe`（2027-01-01）：MSBuild FileTracker 注入 `link.exe`，循环读取 `GDI32.LIB/OLE32.LIB/COMDLG32.LIB`，`link.read.*.tlog` 膨胀到二十多 MB；已在 `flutter_app/windows/CMakeLists.txt` 的 `project()` 前设置 `CMAKE_VS_GLOBALS TrackFileAccess=false` 并加入 `CMAKE_TRY_COMPILE_PLATFORM_VARIABLES`。清空 build 后 `flutter build windows --release` 约 93.5 秒成功。详见 `docs/adr/0002-windows-disable-msbuild-filetracker.md`。
- Android release 构建不要带 `--no-pub`；若 `GeneratedPluginRegistrant` 被 dev 依赖 `integration_test` 污染，release 不会自动重建，会启动闪退（`ClassNotFoundException`/`FindClass`），需重新生成只含 release 插件的注册文件。

## 验证与流程

- 改动前先读 `.agents/skills/verify-slipbook/checklists.md`，按任务类型执行固定命令、收尾回归与回归哨兵；新问题/复发问题按规则回写。
- Flutter 改动：在 `flutter_app` 下跑 `flutter analyze --no-pub`（0 issues）与相关 `flutter test --no-pub`；一键入口 `pwsh -NoProfile -File scripts/verify.ps1`。
- 服务端：保留的 13 个 `tests/*-test.mjs` 按改动范围回归；改动前先 `node --check`。
- Android 发版：用原始 keystore 构建，核对指纹/版本/仅 arm64；真机安装只用 `pwsh -NoProfile -File flutter_app/scripts/install_android.ps1`。
- Windows 打包：`pwsh -NoProfile -File flutter_app/scripts/build_windows_installer.ps1`；打包后跑 `check_windows_bundle.ps1` 并真实启动主界面。
- 验收优先真机，模拟器仅作辅助证据并写明设备类型；未验证项必须明说；合并/发版需用户明确授权。
- 文档自检：`node tools/check-docs.mjs`（在仓库根目录执行；脚本已改为从自身位置定位仓库根）。
- 详细必测矩阵与哨兵见 `.agents/skills/verify-slipbook/checklists.md`；命令报错排障见 `docs/command-failure-playbook.md`。

## 文档更新约定

- 每次完成一次代码/文档改动：在 `docs/ai/CHANGELOG.md` 追加一条记录；需求状态变化同步 `docs/requirements.md`。
- 复杂需求：在 `docs/plans/` 建/更新计划，用 checkbox 记录进度和验证证据。
- 架构、版本、已知坑变化：更新本文件 `docs/ai/STATE.md`。
- 重大且不易回退的决策：补 `docs/adr/NNNN-*.md`；已接受的 ADR 不改写，改变主意写新 ADR 并标 Superseded。
- 不再新建分散的 `feedback-analysis-*`、`feedback-details` 等文档；历史细节可压回本文件或 `CHANGELOG.md`。
