---
name: slipbook-dev
description: SlipBook 项目开发规范。任何修改代码、测试、Android/Windows 构建、worktree、PR 合并或发版任务，开始前必须先读取本 Skill，并读取仓库根目录 AGENTS.md。
---

# SlipBook 开发规范

适用于 `xf94666/slipbook`（SlipBook）。通用安全红线见用户级 `dev-change-workflow`；本机路径、keystore/证书指纹、构建命令与工具注意事项的唯一权威是主仓库根目录的 `.local/dev-local.md`（被 `.gitignore` 忽略，不提交 Git），本 Skill 不重复这些本机细节。

## 开始前

1. 阅读仓库根目录 `AGENTS.md`。
2. 涉及构建、签名、worktree 或发版时，必须阅读主仓库根目录的 `.local/dev-local.md`（用户级 `slipbook-local-dev` 只是指向该文件的入口；新 worktree 不包含该忽略文件时，从主仓库路径读取）。
3. 确认当前任务、分支和 worktree，`git status` 应干净；不要在用户正在使用的 checkout 上随意开始新任务。
4. 不扩大范围；合并、发版必须得到用户明确授权。
5. 当用户只要求“梳理、分析、评估、先出方案/样式”时，先交方案或原型并等待确认，不直接开分支或改代码；用户明确说“开始做/用方案 X”后再实施。
6. **改动范围锁（强制）**：动手前先用 3–5 行写清「改什么 / 明确不改什么 / 验收路径 / 文件边界」。用户描述使用方式、解释流程或提出“为什么”不等于授权改交互；要移动、隐藏、重命名既有入口或改变登录/填写方式时，先用一句话确认，确认前保持现状，默认保留既有入口和操作方式。

## 分支与 worktree

- 新功能/文档改动从最新 `origin/main` 切 `feature/*`、`fix/*` 或 `docs/*`；不基于未合并分支。
- 推荐使用仓库外的同级 worktree 目录（具体本机路径见主仓库 `.local/dev-local.md`）；一个 worktree 只做一个任务，同一时间只由一个代理写入。
- 新建 worktree 不包含被 `.gitignore` 忽略的本机文件。构建前按本机规范补齐证书等文件，但不得把 keystore、私钥、证书、数据、日志、截图或构建产物提交。
- **并行策略**：小改动/单模块任务默认单代理直接完成并验证。只有跨模块无依赖任务或用户消息出现“并行”时，才按「独立 worktree/分支 + 修改文件不重叠」拆分子任务；角色模型、拆片粒度与巡检阈值见 `.agents/skills/fast-parallel/SKILL.md`。同一文件修改、有依赖步骤、合并与发版必须串行；PR 和合并等待用户明确指示，子代理不得自行合并或升版本。
- **流程入口**：用户报 bug/异常/冲突时先读 `.agents/skills/troubleshoot/SKILL.md`；复杂新需求/大改造时先读 `.agents/skills/feature-delivery/SKILL.md`（进度与心跳按 `agent-progress-monitor`）。

## 项目结构

- `flutter_app/`：SlipBook Flutter 客户端（Android + Windows）。版本见 `flutter_app/pubspec.yaml`；构建脚本在 `flutter_app/scripts/`；测试与验收见 `flutter_app/TESTING.md`。
- `server/`：账号、同步指针与桌面更新接口的 Node.js 服务（`server/server.js`）。
- `auth-center/`：账号中心服务（OAuth 与应用授权，`auth-center/server.mjs`）。
- `tests/`：服务端与回归测试（`tests/*-test.mjs`、`tests/doctester/`）。
- `tools/`：管理、反馈、文档自检（`check-docs.mjs`）等命令。
- `docs/`：需求与验收状态（`requirements.md`）、AI 接手状态（`ai/STATE.md`）、改动记录（`ai/CHANGELOG.md`）、实施计划（`plans/`）、重要决策（`adr/`）、命令排障手册（`command-failure-playbook.md`）。
- `deploy/`：反向代理与部署配置。
- `README.md`：对外功能总览与下载说明。

## Android 构建与安装（`flutter_app/`）

- 构建与签名：`flutter_app/android/app/build.gradle.kts` 读取 `flutter_app/android/key.properties`（不提交 Git）里的 keystore；**发版必须复用本机原始签名 keystore**，路径、别名和证书指纹见 `.local/dev-local.md`，不得自动生成新 keystore。
- 构建：在 `flutter_app` 下执行 `flutter build apk --release --target-platform android-arm64`，或直接 `pwsh -NoProfile -File scripts/verify.ps1 -BuildApk`（同时做架构校验）；产物在 `flutter_app/build/app/outputs/flutter-apk/app-release.apk`。
- 签名核对：用 `apksigner verify --print-certs` 比对证书 SHA-256 与本机规范一致；包名应为 `com.slipbook.app`。
- 真机安装只用 `pwsh -NoProfile -File scripts/install_android.ps1`（见下节），不要用文件管理器或 `am start` 触发安装页。

## Flutter App（`flutter_app/`）真机安装

- 安装**只用** `pwsh -NoProfile -File flutter_app/scripts/install_android.ps1`（可选 `-Apk`、`-Serial`、`-NoLaunch`、`-KeepConfirm`）。脚本会定位 adb、读并修正 `adb_install_need_confirm`、`adb install -r`、校验 `installerPackageName=null`、启动应用并检查 FATAL EXCEPTION / ANR。
- **不要**用文件管理器点 APK，也**不要**用 `am start -a android.intent.action.VIEW -d ...apk` 触发安装。这两种都会走系统安装页，必须人工点「允许」；小米/HyperOS 上真正控制弹不弹的是 `adb_install_need_confirm`（1 = 每次弹，0 = 静默），不是「USB 调试」或「允许通过 USB 安装应用」开关。机制与实测日志见 `docs/command-failure-playbook.md` §3.4。
- 只连到平板时，平板只能证明平板行为，不能证明手机布局。

## Windows 构建与打包

- 构建：在 `flutter_app` 下执行 `pwsh -NoProfile -File scripts/build_windows_installer.ps1`（内部先 `flutter build windows --release`，再用 Inno Setup 编译 `windows/installer/slipbook.iss`）；产物为 `flutter_app/dist/<版本>/SlipBook-<版本>-Windows-Setup.exe`。
- 安装器常量在 `slipbook.iss`：独立 AppId、默认目录 `%LOCALAPPDATA%\Programs\SlipBook`、可执行文件 `slipbook.exe`；应用数据目录为 `%APPDATA%\com.slipbook\SlipBook`。
- 若已安装的 SlipBook 正在运行导致安装目录被占用、覆盖失败，不要擅自结束用户进程；本机处理细节见 `.local/dev-local.md`。
- 不要把 `dist/`、`build/` 或 staging 目录提交。

## 测试与 CI

- 改动后至少运行相关测试；前端/服务端改动先做 `node --check` 语法检查。
- **自动验证清单（默认生效，无需用户提醒）**：任何代码、构建或发版改动，开工即读 `.agents/skills/verify-slipbook/checklists.md`，按「任务类型 → 必测矩阵」执行该类型的固定命令、收尾回归与「回归哨兵」，收尾按该文件的汇报模板给证据。验证中发现的新问题、复发的老问题或验证路径的坑，必须按该文件「新问题回写规则」写回哨兵表 / 测试 / `features/*.md` 后再提交；只口头记住不算完成。
- **先设计验证再改代码**：动手前从用户需求倒推一张最小验证清单，至少写清「入口 → 用户操作 → 预期结果」、要覆盖的正向路径、保存类功能的刷新持久化、界面提供的错误/空状态，以及 `390x844` 手机布局；改动影响到的既有邻近流程补一条不变性断言。测试不得跟随实现改断言；确需改变既有行为时先取得用户确认，并在提交说明写明。
- **先探测设备再选验证路径**：涉及 UI 或 Android 时，先运行 `node .agents/skills/verify-slipbook/scripts/verify.mjs device`。检测到已授权手机会优先用当前提交打出的正式 APK 做真机验证；只检测到平板时，平板只能证明平板/原生功能，**不能冒充手机布局或手机真机通过**，手机布局用默认 `390x844` 的 Web 验证或 Pixel 类手机 AVD，并在汇报中写清设备类型。
- 验证分层：改动后先跑定向快速检查，提交前跑相关完整回归；用户路径可用 `.agents/skills/verify-slipbook/SKILL.md` 的真实 UI 驱动与证据目录（`drive server|files|records|account`）。没有对应配方时先用 `click`/`eval`/`shot` 驱动，再把该功能补成 `features/*.md` 和 `drive` 配方，不能只测最方便的一个入口。
- 涉及 Android 或发版时，必须用当前提交打出的正式签名 APK 安装到真机，按 `.agents/skills/verify-slipbook/features/android.md` 核对版本、签名并实测原生入口（服务器入口随分支代际不同：main 原生壳在登录页 `#authServer`；multi-server 已移入「我的 → 服务器状态」弹窗 `#serverNewUrl` 及连接/移除动作，另有服务器状态弹窗）；**不得用部署网页、无头 Chrome、或向 `localStorage` 注入 token 代替 APK 真机验证**。
- 收工前按 `verification-before-completion` 的证据标准自检：没有本次实际运行的新鲜输出，不宣称「已修复/已测试/全部通过」；汇报按「需求 → 实际验证方式/结果 → 未验证项及原因」列出证据，不把部分验证说成全部通过。
- 常用回归：`auth-restore-test.mjs`、`admin-ui-test.mjs`、`feedback-test.mjs`、`feedback-cli-test.mjs`、`feedback-ui-test.mjs`、`account-ui-test.mjs`、`account-switch-ui-test.mjs`、`desktop-remote-test.mjs`、`health-test.mjs`、`plan-b-ui-test.mjs`、`version-consistency-test.mjs`、`preview-mobile-test.mjs`；它们已接入 `.github/workflows/ci.yml`（`ui-test-local.mjs`、`lan-ui-test.mjs` 除外）。
- `ui-test-local.mjs` 和 `lan-ui-test.mjs` 依赖本机硬编码路径/ADB，当前不进入 GitHub CI（本机依赖见 `.local/dev-local.md`）；不要向 CI 加入依赖本机绝对路径的测试。
- 本机手机预览：改网页界面或弹窗后运行 `node tools/preview-mobile.mjs`（本机服务 + Chrome/Edge 手机视口与触控，关闭窗口自动停服务），自检用 `node tests/preview-mobile-test.mjs`；它不包含 `window.Native` 原生桥接，原生能力仍需 Android 模拟器 `qb33` 或真机验证。
- CI 的语法检查自动覆盖 `web/`（排除 `vendor/`）、`server/`、`tools/`、`tests/` 下的 JS/MJS；测试步骤自动发现 `tests/*-test.mjs`，只排除本机依赖测试（`ui-test-local.mjs`、`lan-ui-test.mjs`、`lanzhen-lan.mjs`、`sync-ui-test.mjs`）。新增可移植测试无需再手工加入清单。
- 测试若覆盖已跟踪截图（如 `tests/local-category-manager.png`），结束后用 `git restore` 恢复，不要提交测试副产物。
- GitHub Actions 必过检查名为 `verify`；`main` 受规则集保护，必须走 PR，不能直接 push 或本地直接合并。

## 发版

1. 版本号按 SemVer（`MAJOR.MINOR.PATCH`）在发布时统一升级，日常修改不升版本号。发版时按改动类型选择一个新版本：修复/兼容性小改动升 PATCH（如 `0.6.0` → `0.6.1`），新增功能或明显行为变化升 MINOR（如 `0.6.0` → `0.7.0`），不兼容变更升 MAJOR；在 release 分支同步 `android/version.txt`、`README.md` 顶部版本、`server/server.js` 的 `appVersion()` 兜底值、`web/js/app.js` 的两个兜底值，并运行 `node tests/version-consistency-test.mjs` 验证一致。
2. 从最新 `main` 准备 release 分支，测试和 CI 通过后，等待用户明确说“合并 / merge”再合并；PR 仅在用户明确要求时创建或更新。
3. 构建 Android APK 与 Windows zip，核对版本、签名指纹、内置服务器证书和文件大小。
4. 创建 tag `vX.Y.Z` 与 GitHub Release，上传 `slipbook.apk` 和 `SlipBook-Windows.zip`；不要复用旧提交的产物。
5. 发版前检查 `git status`，不提交任何密钥、证书、数据、日志、截图或构建产物。