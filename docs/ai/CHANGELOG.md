# SlipBook 改动记录

> 面向：AI 助手为主，维护者抽查。
> 每次代码、测试、构建配置或流程文档改动后追加一条；最新在上，不重写历史。需求状态变化同步 `docs/requirements.md`，架构/踩坑变化同步 `docs/ai/STATE.md`。

## 记录格式

```md
## YYYY-MM-DD | <需求号或类型> | <一句话摘要>
- 改动：...
- 验证：...
- 提交/分支：...
- 关联：...
```

## 2027-01-01 | #21 / #25 | 移除添加资料入口，分享页与插入文档选择器复用主页筛选

- 改动：删除详情页「添加资料」胶囊与关联资料列表、编辑页标题曲别针「添加资料」与「关联资料」胶囊及弹窗，只保留正文内「插入文档」（仅插条目链接）；新增共享 `entry_filter_bar.dart`（`EntrySearchField` / `EntryFilterBar`）并让 `FilterSheet` 支持受控模式，主页、分享页、插入文档选择器共用同一套搜索与筛选（常用分类最多 4 个 +「更多筛选」含标签，选择页不提供新建）；`EntriesController` 新增 `setFilter` 并抽出 `filterEntries`；空正文资料条目提示改为指向右上角「更多 → 用其他应用打开」。旧 `linkedFileIds` 字段与保存逻辑保持不动。
- 验证：`flutter analyze --no-pub` 0 issues；`flutter test --no-pub` 214 通过 5 跳过；定向用例 `#25 编辑页工具栏可筛选并插入本设备文档链接（复用主页筛选条与标签筛选）`、`分享页复用主页同款搜索与筛选（常用分类 + 更多筛选含标签）`、`#21 调整：详情页/编辑页不再有添加资料入口，空正文资料条目仍提示原件已保存`、`手机编辑页：标题信息默认收起可展开…（B14/B16）`、`entry_linked_files_test.dart` 均通过。
- 提交/分支：`3a7ae69`，`fix/entry-picker-filter-20270101`（基于 `origin/main`，尚未合并到 main、未发版）。
- 关联：`docs/requirements.md`（#21 移入明确不做、P2 暂不做口径）、`.agents/skills/verify-slipbook/checklists.md`（S-38）、`flutter_app/TESTING.md`。

## 2027-01-01 | 文档 | 拆分需求、AI 状态与变更记录，补充计划和 ADR 模板

- 改动：将 `docs/feedback-status.md` 拆分为 `docs/requirements.md`（需求与验收主表）、`docs/ai/STATE.md`（架构/踩坑/验证约定）、`docs/ai/CHANGELOG.md`（本文件）；新增 `docs/plans/` 与 `docs/adr/` 及 #27 计划；同步 `AGENTS.md`、`README.md`、相关 Skill 引用与 `tools/check-docs.mjs`；未改业务代码。
- 验证：`node tools/check-docs.mjs`（仓库根目录与 `flutter_app/` 子目录各跑一次，均 scanned 22 markdown files、PASSED，0 errors 0 warnings）。
- 提交/分支：`6e4a772`，`chore/rename-slipbook`（已推送 origin，尚未合并到 main）。
- 关联：`docs/requirements.md`、`docs/ai/STATE.md`。

## 2027-01-01 | 构建 | 禁用 MSBuild 文件跟踪，修复 Windows 链接器卡死

- 改动：`flutter_app/windows/CMakeLists.txt` 在 `project()` 前设置 `CMAKE_VS_GLOBALS TrackFileAccess=false` 并加入 `CMAKE_TRY_COMPILE_PLATFORM_VARIABLES`；记录见 `docs/adr/0002-windows-disable-msbuild-filetracker.md`。
- 验证：清空 build 后 `flutter build windows --release` 约 93.5 秒成功，生成 exe 元数据 ProductName/FileDescription=`SlipBook`，CompanyName=`com.slipbook`。
- 提交/分支：`f353449`，`chore/rename-slipbook`（尚未合并到 main）。
- 关联：`docs/ai/STATE.md`「桌面端与 Windows 打包」。

## 2027-01-01 | 改名 | 全面更名为 SlipBook 并更换应用标识

- 改动：项目名/应用显示名改为 SlipBook；Android 包名 `com.slipbook.app`；Windows 安装目录 `%LOCALAPPDATA%\Programs\SlipBook`、数据目录 `%APPDATA%\com.slipbook\SlipBook`；新 Inno AppId `{BA4AB293-6248-4A0F-ADD0-863B9344A137}`；继续使用原 Android 签名 keystore（证书 DN 仍 `CN=QuizBook`）。
- 验证：改名后应用标识/构建检查；Windows release 构建后续由 `f353449` 完成；旧版数据迁移路径为旧版导出 ZIP → 新版登录后导入。
- 提交/分支：`64a464b`，`chore/rename-slipbook`（尚未合并到 main）。
- 关联：`docs/adr/0001-rename-to-slipbook.md`。

## 2026-12-31 | v8.7.2 | P1 体验优化、阅读字号仅作用正文、自动备份只保留最新 1 份

- 改动：#28 编辑页渲染/原文切换保留滚动位置；#29 编辑页目录（手机抽屉/宽屏常驻栏，点击跳转）；#30 底部工具栏常驻模式切换，手机去掉重做；#21 详情页/编辑页「添加资料」入口与空正文资料提示；#20 运行日志最新在上；#22 备份说明区分公共/私有目录。阅读字号 100%/115%/130% 只缩放详情页和编辑页正文区；自动备份无论周期只保留最新 1 份，写入/校验成功后才清理旧备份。
- 验证：analyze 0；Flutter 测试 214 通过 5 跳过；Android 模拟器实测字号只作用于正文、连续备份只剩最新 1 份；发布前构建 Android arm64 APK/Windows 安装包并按发版清单核对。Android 真机安装点验、Windows 安装包覆盖安装实点仍欠。
- 提交/分支：tag `v8.7.2`（`8.7.2+80702`）。
- 关联：`docs/requirements.md`。

## 2026-12-31 | v8.7.1 | 修复 Windows 启动崩溃与详情页连续勾选丢失

- 改动：8.7.0 包 `app.so` 缺 Dart 插件注册 → `MissingPluginException`；启动阶段插件不可用降级为内存偏好存储 + `%APPDATA%\com.slipbook\slipbook` 数据目录兜底；打包脚本新增 `check_windows_bundle.ps1`（S-36）。详情页连续勾选修复为乐观更新 + 排队保存，连点不丢前一次、重复点可取消（S-37）。
- 验证：analyze 0、Flutter 测试 203 通过 5 跳过；Windows release + `check_windows_bundle.ps1` + 真实启动主界面通过；Android arm64 release APK 构建/签名校验通过；GitHub Release 已传 3 资产。Android 真机安装点验欠。
- 提交/分支：PR #58，tag `v8.7.1`。
- 关联：`docs/adr/0001-rename-to-slipbook.md`（沿用原签名身份）。

## 2026-12-31 | v8.7.0 | 界面统一、编辑页内部链接与 B22 Windows 首版

- 改动：#19 关于版本行直接进检查更新、「在浏览器查看」常驻（无最新结果时回退 `releases/latest`）；#23 列表/详情/编辑三点菜单统一；#24 目录改手机右侧抽屉 + 宽屏右侧常驻栏；#25 工具栏「插入文档」选本机文档并插 `slipbook-entry://` 内部链接；#26 编辑页原文/渲染切换与保存改图标优先；B22 首版 Windows 最小窗口 900×600 + 顶部菜单栏；清理旧 WebView 与旧前端/脚本。
- 验证：analyze 0；Flutter 测试 199 通过 5 跳过；服务端 13 项通过；Android 13 x86_64 模拟器真实点验 #19/#23–#26；旧 WebView 清理后服务端回归全过。
- 提交/分支：PR #55/#57。
- 关联：`docs/requirements.md`「已发布但还欠复验」。

## 2026-12-30 | v8.6.0 覆盖重发 | 选图、备份、传送与桌面基础体验

- 改动：B7 选图逐张「原图」（默认压缩）；B8 微信式大图预览/角标选择；B10 阅读字号；B12 表格块直接编辑 Markdown 源码；B15 行距调小；B20 传送保留编辑历史与原始更新时间；B21 手机详情页标题置顶 + 标签 chip；B22 基础宽屏；B23 Windows 拖拽导入 + 外部打开；B24 圆形相对颜色热力图日历。
- 验证：analyze 0；Flutter 测试 188 通过 5 跳过；服务端 9 项、UI 6 项回归通过；Windows release/安装包/zip 构建成功；真机点验欠。8.6.0 为同版本号覆盖重发，旧 8.6.0 包需手动重下覆盖安装。
- 提交/分支：PR #53 后续覆盖重发。
- 关联：`docs/requirements.md`。

## 更早版本摘要

- **8.6.0（PR #53）及 8.5.1（PR #52）**：B13 预览进编辑按正文块锚点恢复滚动；B17 详情页可折叠目录；B18 选图刷新/权限兜底/系统文件选择器；B19 一键复制全文；B11 空格/空行/标记块保真（8.5.1）；B14 手机输入隐藏统计栏、撤销/重做进工具栏；B16 手机编辑页头部默认收起可展开。
- **8.5.0（PR #50）**：B5 图片压缩/原图全局开关；B6 批量导入顺序确认/拖动排序/单张删除；B9 自动备份周期 1/3/6/12/24 小时；#13 外部选中文字/剪贴板导入；#18 局域网配对记忆（`paired_peers` + HMAC）、多网卡广播、手动 IP。
- **8.4.0 – 8.4.2（PR #45/#47 等）**：空标题/空标记块/空勾选框可点、详情页任务勾选与历史、只看不改不刷新更新时间、日历分类/标签筛选、置顶不丢、Ctrl+A 切原文全选、浅/深主题、分享选择页/多选/搜索过滤/系统分享、渲染态按落点定位光标、模板编辑复用即时渲染编辑器、工具栏显示全部工具、相邻图片不互相挤掉、自建选图页列出全部相册。
- **不做 / 并入**：#9 空白反馈项 ➖ 不做；#12 关联资料过滤选择 ➖ 并入 §4；#7 跨块选择与「移动到…」➖ 不作。
