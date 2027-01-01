# SlipBook 任务验证清单（任务类型 → 必测矩阵）

本文件是 `verify-slipbook` 的固定入口：**任何改动 SlipBook 的任务开工即按本文件执行，不需要用户手动调用验证 Skill**。`SKILL.md` 管「怎么驱动真实 UI / 真机」，本文件管「这类任务必须测什么、哪些老问题必须复查、新问题怎么回写」。`slipbook-dev/SKILL.md`、`AGENTS.md` 和 `features/README.md` 都引用本文件。

## 1. 每个任务都必做的固定步骤（不论类型）

1. **改动范围锁**：动手前 3–5 行写清「改什么 / 明确不改什么 / 验收路径 / 文件边界」。
2. **定任务类型**：按改动文件路径查 §2.1（可多选），只跑对应行的必测项 + 收尾全量回归。
3. **语法检查**：改了 JS/MJS 先 `node --check <文件>`（CI 检查范围见 §2.3）。
4. **设备探测**：任何 UI / Android 任务先跑
   `node .agents/skills/verify-slipbook/scripts/verify.mjs device`，按输出与 `device.json` 里的 `kind` / `isPhone` 选路径（手机 > 平板仅功能/原生；平板不得冒充手机布局；未连接设备时该命令会非零退出并说明原因，记录原因后按 390x844 Web 或手机 AVD 路径继续，不冒充真机）。
5. **定向验证**：矩阵对应行的测试与 `verify.mjs drive <feature>`，全部使用**本次新跑出的输出**。
6. **收尾回归**：提交前跑与改动相关的完整回归（§2.3 的 CI 等价套件或其子集），并逐条过 §3 中与任务类型相关的哨兵。
7. **收尾动作**：`cleanup --run <id>`；`git status` 只含预期文件；按 §5 模板汇报。发现新问题/老问题复发 → 按 §4 回写。
8. **反馈状态同步**：改动涉及 `docs/requirements.md` 里的 `#n`、`Bn`、`§4`、`模板` 时，同一分支/提交同步更新对应行（状态/落点/验证），并在 `docs/ai/CHANGELOG.md` 追加一条记录；纯分析任务只更新对应状态行与方案摘要，不把待做标成完成。改动反馈项但未更新需求表/变更记录，不算收尾完成。

## 2. 任务类型 → 必测矩阵

### 2.1 改动路径 → 任务类型速查

| 改动路径 | 任务类型 | 必看文件 |
| --- | --- | --- |
| `*.md`、`.agents/**` | 文档/规范 | 本文件 §2.2 A |
| `web/**`（页面、交互、样式） | 前端界面 | §2.2 B + 该功能 `features/*.md` |
| 资料相关（`web/` 资料页、`server/` 资料/文件落盘） | 资料 | §2.2 B/C + `features/files.md` |
| 记录相关（`web/` 记录页、`server/` 记录同步） | 记录 | §2.2 B/C + `features/records.md` |
| 登录/账号/密码/切换账号/邀请码 | 账号鉴权 | §2.2 C + `features/account.md` |
| 服务器地址/服务器状态/健康检查 | 服务器入口 | §2.2 B/C + `features/server.md` |
| 管理面板、问题反馈、反馈 CLI | 管理 / 反馈 | §2.2 C |
| 局域网同步 / 同账号多设备同步 | 同步 | §2.2 C（含本机 UI 测试） |
| `windows/**`、桌面壳/远程服务器/应用内更新 | 桌面/Windows | §2.2 D |
| `android/**`、WebView 壳、原生桥、内置证书 | Android 原生 | §2.2 E + `features/android.md` |
| `flutter_app/**`（`lib/**`、`test/**`、`README.md`、`TESTING.md`、`scripts/**`） | Flutter 应用 | §2.2 G + `flutter_app/TESTING.md` |
| `flutter_app/android/**`、Flutter APK 构建 | Flutter Android | §2.2 G + `flutter_app/TESTING.md` |
| 发版、tag、Release、升版本号 | 发版 / 版本号 | §2.2 F |

### 2.2 各类型必测项

标记说明：**必跑**＝每次该类改动都要跑；**触发**＝命中条件才跑；`<id>` 为本次唯一 run id。

#### A. 文档 / 规范

- **必跑**：本次新增/修改的命令、路径、脚本名逐条核实存在且能执行（如 `Test-Path` 或实际跑一条只读命令）；相对链接目标存在；`git diff --stat` 只含预期文件。
- **状态表检查**：`docs/requirements.md` 主状态表表头保持 6 列（`编号 | 级别 | 问题 | 状态 | 当前落点 | 下一步 / 验证`），复验表保持 4 列；编号不重复，状态只用 `✅ / 🧪 / 🚧 / ⬜ / ➖`；本次涉及的反馈项都有对应行且落点/验证已更新；旧文档引用不再指向已删除的分析/验收文件；`docs/ai/CHANGELOG.md` 有本次记录。
- **触发**：改了 `.agents/skills/**` 中的 `verify.mjs` 时，至少实跑 `start` → `doctor` → 对应 `drive` → `cleanup` 一遍，证明文档里的命令没写错。

#### B. 前端界面（`web/**`）

- **必跑**：`node --check web/js/app.js`、`node --check web/js/net.js`（改了哪个查哪个）。
- **必跑（UI）**：`start` → `doctor` → `drive <受影响功能>` → `cleanup`，默认 **390x844 手机视口**；界面/样式/弹窗改动必看截图。
- **触发**：`plan-b-ui-test.mjs`（拖入文件、画板/账号安全占位、服务器状态弹窗）；`admin-ui-test.mjs`、`feedback-ui-test.mjs`、`account-ui-test.mjs`、`account-switch-ui-test.mjs`、`desktop-remote-test.mjs` 按改动范围选。
- **无配方的新入口**：先 `click`/`eval`/`shot` 跑通，再按 `features/README.md` 的 4 段合同补 `features/<name>.md` 和 `drive` 配方。
- **哨兵**：S-01、S-02、S-03、S-06、S-16、S-18、S-19、S-20。

#### C. 服务端 / 账号 / 数据 / 同步 / 管理 / 反馈（`server/**`、`tools/**`）

- **必跑**：`node --check server/server.js`，以及改动的 `server/lib/*.js`、`tools/*.mjs`。
- **必跑**：按下面「按功能」映射到的所有相关服务端测试；改动公共鉴权/存储/同步时跑完整服务端列表（§2.3）。仅版本/构建配置变化时跑 `version-consistency-test.mjs`。
- **按功能**：
  - 账号/登录/密码/切换：`auth-restore-test.mjs`、`account-password-test.mjs`、`security-test.mjs`；涉及界面再跑 `account-ui-test.mjs`、`account-switch-ui-test.mjs`、`desktop-remote-test.mjs`。
  - 服务器状态/健康检查：`health-test.mjs` + `drive server`（确认重新检查发出新的 `/api/v1/health` 请求）。
  - 资料/记录保存与同步：`sync-test.mjs`；涉及界面再跑 `drive files` / `drive records`（必须 reload 证明持久化）。
  - 管理：`admin-test.mjs` + `admin-ui-test.mjs`。
  - 反馈：`feedback-test.mjs`、`feedback-cli-test.mjs`、`feedback-ui-test.mjs`。
  - 局域网/多设备：`sync-test.mjs`、`lan-test.mjs`；本机可跑时再跑 `sync-ui-test.mjs`、`lan-ui-test.mjs`（不进 CI）。
- **哨兵**：S-03、S-04、S-06、S-09、S-10、S-11、S-12、S-13、S-14、S-17。

#### D. 桌面 / Windows（`windows/**`、桌面远程/更新）

- **必跑**：`node tests/desktop-remote-test.mjs`；改更新逻辑加 `node tests/desktop-update-test.mjs`；改版本相关加 `node tests/version-consistency-test.mjs`。
- **触发**：重新打包时按 `slipbook-dev` 的 Windows 构建小节核对发布 zip 文件清单与大小；不要强杀用户正在运行的 SlipBook。
- **Windows 打包必跑**：`flutter_app/scripts/build_windows_installer.ps1` 会自动执行 `check_windows_bundle.ps1`（校验必需文件 + `data/app.so` 中 `SharedPreferencesWindows`/`FileSelectorWindows`/`registerWith` 注册符号；缺失即失败）；随后必须真正启动 `build\windows\x64\runner\Release\slipbook.exe` 冒烟，确认进入主界面而不是「SlipBook启动失败」页（仅构建成功不算通过）。
- **哨兵**：S-08、S-09、S-15、S-36。

#### E. Android 原生 / 壳 / 构建（`android/**`、原生桥）

- **必跑（按序）**：
  1. `node .agents/skills/verify-slipbook/scripts/verify.mjs device`（记录 phone/tablet）。
  2. 用原始 keystore 从**当前提交**构建：`pwsh -NoProfile -File android\build.ps1 -Keystore '<原始keystore路径>' -ExpectedCertSha256 '<证书SHA-256>'`（本机路径见 `.local/dev-local.md`）。
  3. `apksigner verify --print-certs android\dist\slipbook.apk` 核对指纹；确认 `assets/server-cert.cer` 存在；版本等于 `android/version.txt`。
  4. 连接手机：`adb install -r` → 启动 → 按 `features/android.md` 实测原生入口与服务器状态；只连平板时按 S-05 如实标注手机布局「未验证」。
- **触发**：改了 `web/**` 且该 APK 用于验收时，先按 B 跑 Web 390x844，再跑本项。
- **哨兵**：S-03、S-05、S-06、S-07、S-08、S-09。

#### F. 发版 / 版本号

- **必跑**：`node tests/version-consistency-test.mjs`；§2.3 的完整 CI 等价套件（服务端列表 + UI 列表，逐个串行跑 UI）；Android APK 按 E 全套；Windows zip 核对。
- **必跑**：发版前 `git status` 干净，不提交密钥/证书/数据/日志/截图/构建产物；合并等待用户明确「合并 / merge」。
- **哨兵**：S-07、S-08、S-09、S-14、S-15、S-17。

#### G. Flutter 应用 / Flutter Android（`flutter_app/**`）

- **必跑**：在 `flutter_app` 下执行 `flutter analyze --no-pub` 和 `flutter test --no-pub`；等价一键入口 `pwsh -NoProfile -File scripts/verify.ps1`（本机 SDK 自动定位 `../.local/flutter-sdk/bin/flutter.bat`）。
- **编辑/表格/焦点改动必跑（先于全量）**：`test/editor_focus_test.dart`、`test/live_markdown_editor_test.dart`、`test/markdown_blocks_test.dart`、`test/edit_history_test.dart`、`test/widget_test.dart`。焦点断言必须同时检查 `FocusNode.hasFocus`、恰好一个 focused `EditableText`、`tester.testTextInput.isVisible == true`；应保持连接的操作还要断言操作后 `TextInput.clearClient` 和 `TextInput.hide` 未出现，不能只看 `hasFocus`。
- **详情页/预览页勾选类交互改动必跑（先于全量）**：`test/widget_test.dart`（覆盖连续快速勾选多个任务不丢前一次、连续点同一任务可取消，使用带延迟的假仓库模拟保存未落盘）。
- **构建触发**：Android 手机发布包用 `flutter build apk --release --target-platform android-arm64`，并跑 `scripts/verify.ps1 -BuildApk` 校验只含 arm64 主体程序库（不产出通用包）；模拟器包 `-BuildEmulator` 单独构建 x86_64；Windows 改动跑 `-BuildWindows`；改原生 Kotlin 必须让 release APK 编译通过。
- **Windows release 打包必跑**：`scripts/build_windows_installer.ps1`（内部调用 `scripts/check_windows_bundle.ps1` 校验 `app.so` 的 Dart 插件注册）并实际启动 `slipbook.exe` 冒烟；启动阶段插件降级有 `test/app_startup_test.dart`。
- **功能矩阵**：当前每个功能对应的测试文件、未自动化边界和修 bug 流程见 `flutter_app/TESTING.md`。新问题先写失败测试，再修复，再更新本清单哨兵。
- **哨兵**：S-21、S-22、S-23、S-24、S-25、S-26、S-27、S-36。

### 2.3 CI 等价回归命令（提交前按需跑子集，发版全跑）

语法检查范围：`web/js/app.js`、`web/js/net.js`、`server/server.js`、`server/lib/*.js`、`tools/*.mjs`、`tests/*.mjs`。

```powershell
# 服务端回归（可并行，端口互不冲突时）
foreach ($t in 'auth-restore-test.mjs','account-password-test.mjs','admin-test.mjs','security-test.mjs','sync-test.mjs','feedback-test.mjs','feedback-cli-test.mjs','health-test.mjs','version-consistency-test.mjs') { Write-Host "=== $t ==="; node "tests/$t"; if ($LASTEXITCODE -ne 0) { break } }

# UI 回归（共享 Chrome/端口，必须串行，单条设 120–180 秒超时）
foreach ($t in 'feedback-ui-test.mjs','admin-ui-test.mjs','account-ui-test.mjs','account-switch-ui-test.mjs','desktop-remote-test.mjs','plan-b-ui-test.mjs') { Write-Host "=== $t ==="; node "tests/$t"; if ($LASTEXITCODE -ne 0) { break } }
```

不进 GitHub CI 的本机测试（按需跑，跑完恢复被改写的 `tests/local-category-manager.png`）：`ui-test-local.mjs`、`lan-ui-test.mjs`、`lanzhen-lan.mjs`。另有未入 CI 的可移植测试：`sync-ui-test.mjs`、`desktop-update-test.mjs`、`lan-test.mjs`，改动对应功能时手动跑。

## 3. 回归哨兵（老问题 / 易误报点，逐条复查）

哨兵编号固定，新增只追加；「历史」列记触发它的提交或事故，便于复发时快速定位。

| ID | 哨兵（必须成立的事实） | 怎么查 | 类型 | 历史 |
| --- | --- | --- | --- | --- |
| S-01 | 手机布局只在 390x844 默认视口声称通过；`≥900px` 才切桌面布局，桌面通过不代表手机通过 | `doctor` 的 viewport/breakpoint 检查；手机改动默认不加 `--viewport desktop` | UI | 验证 Skill 基线 |
| S-02 | 从空数据目录可启动；不碰真实 `data/` 和真实 Chrome profile | `verify.mjs start` 成功 + `doctor` 全过 | 通用 | 隔离原则 |
| S-03 | 服务器入口随代际不同：main 原生/桌面壳登录页 `#authServer`；multi-server 在「我的 → 服务器状态」`#serverNewUrl`；纯网页版隐藏原生字段。先认分支代际，缺失不等于 bug | `drive server` 输出的接口代际快照 + `features/server.md` | UI/Android | 86b13de、f129323 |
| S-04 | 启动时 `/auth/me` 非 401 失败保留已登录账号，只有 401 才清登录态 | `node tests/auth-restore-test.mjs` | 账号 | 8d09c3b |
| S-05 | 平板不是手机代理：按最短边 `<600dp` 判手机；只连平板时平板只做功能/原生验证，手机布局标「未验证」或用 390x844 Web/手机 AVD；临时 `wm size`/`wm density` 必须 `reset` | `verify.mjs device` + 汇报里的设备类型 | Android | 395bc3f |
| S-06 | 不注入 `qb.auth`、`qb.local.v1` 或 token 冒充通过；不用部署网页/无头 Chrome 冒充 APK；不把真实凭据写进证据 | 审阅证据目录与命令记录 | 通用 | 验证 Skill 红线 |
| S-07 | APK 签名指纹始终等于本机 `.local/dev-local.md` 记录的原始 keystore 证书 SHA-256（仓库文档不复写指纹）；新 worktree 不自动生成 keystore，不用 `-AllowGenerateKeystore` 发版 | `apksigner verify --print-certs` 与本机规范比对 | Android/发版 | 规范长期事项 |
| S-08 | Android 构建只用 PowerShell 7（`pwsh`），不用 5.1 | 构建命令记录 | Android/Windows | 规范长期事项 |
| S-09 | 版本号五处一致：`android/version.txt`、`README.md` 顶部、`server/server.js` 的 `appVersion()` 兜底、`web/js/app.js` 两个兜底值 | `node tests/version-consistency-test.mjs` | 发版 | 规范长期事项 |
| S-10 | 局域网同步配对/连接过程界面不卡死 | `node tests/lan-test.mjs`；本机 `lan-ui-test.mjs` | 同步 | 64e2502 |
| S-11 | 管理页返回统一回到「我的」并拦截系统返回 | `node tests/admin-ui-test.mjs`、`plan-b-ui-test.mjs` | 管理/UI | 511a182 |
| S-12 | 单文件上限 200MB（`web/js/app.js` 的 `MAX_FILE_BYTES`），界面提示与拒绝逻辑不回归 | 资料上传改动时用 `drive files` + 超限文件手工核对（暂无自动断言，标 watch） | 资料/UI | 6e36fcd |
| S-13 | 日志查看最新在前；反馈日志脱敏与保留范围不被破坏 | `node tests/feedback-test.mjs`、`feedback-cli-test.mjs` | 反馈/日志 | 7d46eac、ed78f14 |
| S-14 | 反馈工单状态流转、修复记录、历史搜索保持可用；CLI 能 list/show/status/resolve/history/search/pull | `feedback-test.mjs`、`feedback-cli-test.mjs`、`feedback-ui-test.mjs` | 反馈 | 6f5b6e9、bf99fa5 |
| S-15 | 测试副产物不入库：运行 `ui-test-local.mjs` 后 `git restore tests/local-category-manager.png`；`data/`、`dist/`、`android/dist`、`android/.build`、`.local/` 不入库 | `git status` | 通用 | dev-local 规范 |
| S-16 | UI 测试共享 Chrome/固定端口，同一时间只跑 1 个；`verify.mjs` 默认端口 18740/19440，并发 run 必须给不同 `--port`/`--cdp-port`；单条超时 120–180 秒，超时清理残留 Chrome/Node | 运行记录 | 通用 | dev-local 规范 |
| S-17 | `ui-test-local.mjs`、`lan-ui-test.mjs`、`lanzhen-lan.mjs` 依赖本机路径/ADB，不加进 GitHub CI；`verify` 必过检查不可绕过 | 审阅 `.github/workflows/ci.yml` 改动 | CI | 4e275ae |
| S-18 | `cleanup` 后证据目录仍存在（`<feature>.json`/`.txt`/`.png`、`doctor.json`、`cleanup.json`）；失败路径也要 cleanup，且只停本 run 记录的 PID | 看 `cleanup.json` 与 artifacts 目录 | 通用 | 验证 Skill 基线 |
| S-19 | 「重新检查」类按钮必须真的发出新请求（服务器状态看新的 `/api/v1/health`），不能只看弹窗还在 | `drive server` 请求计数断言 + 截图 | 服务器入口 | 84785bf |
| S-20 | 保存类改动必须 reload 后仍可见并核对 `localStorage['qb.local.v1']`，toast 不算证明 | `drive files`/`drive records` 的 `<feature>.json` | 资料/记录 | 验证 Skill 基线 |
| S-21 | 即时编辑器回车换行、连续换行、切换编辑块后仍保持焦点与输入法连接 | `flutter test --no-pub test/editor_focus_test.dart`（检查 `hasFocus`、`testTextInput.isVisible`、日志无 `clearClient/hide`） | Flutter/编辑器 | 2026-12-26 焦点修复 |
| S-22 | 表格增删行列后恰好一个单元格保持焦点且键盘仍显示；删除行/列焦点落到相邻单元格或表头；删除唯一数据行落到表头 | `test/editor_focus_test.dart`、`test/live_markdown_editor_test.dart` | Flutter/表格 | 2026-12-26 焦点修复 |
| S-23 | 点击行号必须选中该行（不能把已由单元格点击选中的行取消），随后删除目标正确 | `test/editor_focus_test.dart` 删除行列用例 | Flutter/表格 | 2026-12-26 焦点修复 |
| S-24 | 表格行列增删时 controller、FocusNode、GlobalKey 一起迁移，内容不串行/串列；活动编辑器重建不丢输入连接 | `test/live_markdown_editor_test.dart`、`test/editor_focus_test.dart` | Flutter/表格 | 2026-12-26 焦点修复 |
| S-25 | 编辑页支持连续输入合并撤销、结构操作独立成步、重做分支截断；删除表格行/列或整表后可撤销恢复 | `test/edit_history_test.dart`、`test/widget_test.dart`、`test/live_markdown_editor_test.dart` | Flutter/编辑器 | 2026-12-26 撤销实现 |
| S-26 | Android 发布默认只构建 arm64-v8a 单架构包，不含其他架构 Flutter 引擎/业务库；模拟器另用 x86_64 | `flutter_app/scripts/verify.ps1 -BuildApk` / `-BuildEmulator` 的 ABI 断言与固定 `dist/` 产物 | Flutter/Android | 2026-12-26 包体积优化 |
| S-27 | 导出/导入/自动备份必须保留 manifest 校验与逐项校验；自动备份 ZIP 写出完整 | `test/backup_verify_test.dart`、`test/data_exporter_test.dart`、`test/legacy_importer_test.dart` | Flutter/备份 | 2026-12-26 备份与校验 |
| S-28 | 渲染页只按 Markdown 样式显示原文：连续空行/空格行逐个保留一行高度（28）不折叠、不删除；只有标记没有正文的块（`# `、`## `、`- `、`1. `、`> `）不显示标记字符、按对应样式留空行高度并保留点击回到编辑；详情预览与编辑页渲染规则一致且模板原文不变 | `flutter test --no-pub test/live_markdown_editor_test.dart test/markdown_blocks_test.dart test/markdown_view_test.dart` | Flutter/编辑器 | 2026-12-27 P0 反馈（空标题 `#` 消失）；2026-12-29 B11 8.5.1 二次修复：逐行保留空格/空行、标记块隐藏字符占样式高度、两页一致 |
| S-29 | 空任务块（`- [ ] `）文字区可点击进入编辑；空段落/空白块也有最小高度可点 | `test/live_markdown_editor_test.dart`（空任务块文字区可点击进入编辑） | Flutter/编辑器 | 2026-12-27 P0 反馈（空勾选框点不进去） |
| S-30 | 编辑页保存保留置顶（及回收站等未改字段）；没有任何改动的保存不写库、不刷新 `updatedAt`、不加编辑历史；详情页重选同一分类/标签不保存 | `test/widget_test.dart`（无改动保存不刷新更新时间与历史，编辑保存保留置顶） | Flutter/数据 | 2026-12-27 P0 反馈（置顶丢失 / 只看没改进概览） |
| S-31 | 详情页任务勾选框可点击并按出现顺序写回正文，多个被段落/空行分开的任务块勾选后再次点击可取消且不会误改其他任务项；`MarkdownView` 不传 `onToggleTask` 时仍是只读图标 | `test/markdown_view_test.dart`、`test/widget_test.dart`（详情页可点击任务勾选框并写回正文、详情页多个分离任务块勾选后可以取消，不会误改其他任务项） | Flutter/渲染 | 2026-12-27 P0 反馈（查看页不能点按钮）；2026-12-29 补充多块取消回归 |
| S-32 | 即时渲染里按 Ctrl+A 交给宿主切原文模式并全选整篇（不是只选当前块） | `test/editor_focus_test.dart`、`test/widget_test.dart`（编辑页即时渲染按 Ctrl+A 切到原文并全选） | Flutter/编辑器 | 2026-12-27 P0 反馈（Ctrl+A 只选一行） |
| S-33 | 日历概览可按分类/标签筛选，本月统计与当天列表同步过滤，「全部」可清空筛选 | `test/widget_test.dart`（日历概览可按分类筛选） | Flutter/日历 | 2026-12-27 P0 反馈（概览可过滤） |
| S-34 | 从详情页进入编辑页按正文块锚点恢复位置（纯文字/图文混排/图片异步加载/代码块表格不偏、不从顶部开始，用户手动滚动后不被拉回，拿不到块锚点时旧比例兜底）；详情页可折叠 Markdown 目录默认收起、无标题不显示、长目录可内部滚动、重复标题定位正确、C# 等语言名保留 #、忽略代码块/引用中的 #、点击跳转并收起；详情页/编辑页更多菜单「复制全文」复制正文原文（保留代码/表格/任务/空白，编辑页取实时内容），空正文或纯空白给提示不写剪贴板；手机编辑页（最短边 `<600`）标题信息胶囊默认收起可切换，输入时隐藏统计栏只留工具栏且工具栏左端有撤销/重做；平板保持原样 | `test/widget_test.dart`（手机编辑页…、从预览滑到中间进入编辑…、详情页可折叠目录…、详情页长目录…、详情页/编辑页更多菜单一键复制…、复杂 Markdown 全文复制…、详情页纯空白正文复制…）、`test/live_markdown_editor_test.dart`（按正文块锚点定位…、按块锚点恢复图文混排…、按块锚点恢复后用户手动滚动…）、`test/markdown_blocks_test.dart`（extractHeadings…) | Flutter/编辑器 | 2026-12-29 B13/B14/B16，追加 B13 块锚点与 B17/B19 |

| S-35 | 详情页右上角与编辑页/模板编辑页顶部「原文/渲染」切换按钮显示当前状态（原文态显示原文+代码图标，渲染态显示渲染+眼睛图标），不显示下一步动作 | `test/widget_test.dart`（顶部原文/渲染切换按钮显示当前状态，而不是下一步动作） | Flutter/编辑器 | 2026-12-29 反馈（顶部按钮显示动作而非当前状态） |
| S-36 | Windows 发布包能启动：`data/app.so` 含 Dart 插件注册（`SharedPreferencesWindows`/`FileSelectorWindows`/`registerWith`）；平台插件不可用时启动降级（内存偏好存储 + `%APPDATA%\com.slipbook\slipbook` 数据目录），不整屏启动失败 | `flutter_app/scripts/check_windows_bundle.ps1` + 实际启动 `Release\slipbook.exe` 冒烟；`flutter test --no-pub test/app_startup_test.dart` | Flutter/Windows/发版 | 2026-12-30 8.7.0 Windows 包 MissingPluginException 启动失败 |
| S-37 | 详情预览页点任务勾选框立即生效，保存未落盘时连续快速勾选多个任务不丢前一次、连续点同一任务可取消，最终正文与勾选状态一致 | `test/widget_test.dart`（详情页快速连续勾选多个任务不会丢掉前一次勾选、详情页连续快速点同一任务可以取消勾选） | Flutter/详情预览 | 2026-12-30 预览页连续点击任务勾选状态丢失 |
| S-38 | 分享页与「插入文档」选择器复用主页同款搜索与筛选：搜索框带清空；筛选条只平铺常用分类（最多 4 个）+ 已选标签 +「更多筛选」，不再把全部分类平铺出来；「更多筛选」面板可按标签筛且不提供新建分类/标签；「全部」清空筛选；详情页/编辑页不再出现「添加资料/关联资料」入口，旧 `linkedFileIds` 保存后原样保留 | `test/widget_test.dart`（#25 编辑页工具栏可筛选…、分享页复用主页同款搜索与筛选…、#21 调整…）、`test/entry_linked_files_test.dart` | Flutter/条目选择与筛选 | 2027-01-01 分享页/插入文档自行复制一套筛选且按钮偏多 |

## 4. 新问题回写规则（验证中发现的问题必须沉淀）

**触发条件**（任一命中就回写，不等用户提醒）：

- 验证中发现了产品 bug，或修完 bug 后需要防止复发；
- 老问题再次出现（某哨兵被触发第二次）；
- 验证路径本身的坑（误报源、环境陷阱、命令过期），导致跑错或白跑。

**回写动作**：

1. **新增/更新哨兵**：在 §3 追加 `S-xx`（只增不删；复发在「历史」补提交号/次数）。修复 bug 的任务，哨兵必须先于或随修复一起进本文件。
2. **能自动化的就加断言**：优先在 `tests/*.mjs` 或 `verify.mjs` 的 `drive` 配方里补一条检查；只改文档不改测试视为未完成回写。
3. **新用户路径补配方**：在 `features/<feature>.md` 按 4 段合同（`Sub-features` / `How to get to it (user POV)` / `Driving it with verify-slipbook`（含 `Preconditions:`）/ `Gotchas`）补文件，并在 `features/README.md` 的 Features 列表加一行；给 `verify.mjs drive` 加同名配方。
4. **同步更新矩阵**：新问题属于某任务类型时，把对应断言/测试写进 §2.2 该类型的必测项，保证下次同类任务自动覆盖。
5. **提交与登记**：提交说明写明新增/更新的哨兵编号（如 `verify: 新增 S-21 …`）；本机同时用 `node 'D:\Code\Project\vibe\slipbook\.local\worklog\worklog.mjs' issue ...` 登记，修复后带验证命令与结果再 `update ... --action fixed`。
6. **禁止**：只在对话里口头记住不回写；把无法复现的一次性偶发当固定哨兵（标 `watch` 并写清观察条件）。

**回写记录**（追加式）：

| 日期 | 哨兵 / 配方 | 来源 | 说明 |
| --- | --- | --- | --- |
| 2026-12-19 | S-01…S-20 初版建立 | 历次提交（8d09c3b、64e2502、511a182、86b13de、f129323、84785bf 等）与 `features/*.md` Gotchas | 把散落在 SKILL/features/规范里的老问题收敛为固定哨兵表 |
| 2026-12-26 | S-21…S-27、§2.2 G、`features/flutter.md` | Flutter 应用表格增删、回车换行焦点丢失复发；测试方法统一整理 | 增加 Flutter 测试矩阵入口 `flutter_app/TESTING.md`、焦点/IME 三层断言、撤销与备份哨兵、arm64 单架构产物校验 |
| 2026-12-30 | S-37、§2.2 G | 预览页连续快速点任务勾选框时前一次勾选被覆盖/取消无效 | 详情页任务勾选改为基于最新正文的乐观更新 + 排队保存，补延迟假仓库 Widget 用例 |
| 2027-01-01 | S-38、§2.2 G | 分享页/插入文档选择器各自复制一套筛选（全部分类平铺、无标签筛选），详情页/编辑页按钮偏多 | 抽出 `entry_filter_bar.dart`（搜索框/筛选条）+ 受控 `FilterSheet` 给主页、分享页、插入文档共用；删除添加资料/关联资料入口；补 Widget 与数据保留测试 |

## 5. 收工汇报模板（按此格式给证据）

```text
任务类型：<A–G，可多选>
已运行：<命令> → <结果>；证据：.local/verify-artifacts/slipbook/<run-id>/artifacts/
哨兵：S-xx 通过（依据）；S-yy 未验证（原因）
未验证：<项>（原因）
回写：S-xx / features/<name>.md（无则写「无」）
```

规则：没有本次实际运行的新鲜输出，不写「已通过」；部分覆盖不写「全部通过」；未驱动到的入口写「未验证」+ 原因。