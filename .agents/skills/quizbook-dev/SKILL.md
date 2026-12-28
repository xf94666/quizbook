---
name: quizbook-dev
description: QuizBook（资料与记录）项目开发规范。任何修改代码、测试、Android/Windows 构建、worktree、PR 合并或发版任务，开始前必须先读取本 Skill，并读取仓库根目录 AGENTS.md。
---

# QuizBook 开发规范

适用于 `xf94666/quizbook`（QuizBook / 资料与记录）。通用安全红线见用户级 `dev-change-workflow`；本机路径、keystore/证书指纹、构建命令与工具注意事项的唯一权威是主仓库根目录的 `.local/dev-local.md`（被 `.gitignore` 忽略，不提交 Git），本 Skill 不重复这些本机细节。

## 开始前

1. 阅读仓库根目录 `AGENTS.md`。
2. 涉及构建、签名、worktree 或发版时，必须阅读主仓库根目录的 `.local/dev-local.md`（用户级 `quizbook-local-dev` 只是指向该文件的入口；新 worktree 不包含该忽略文件时，从主仓库路径读取）。
3. 确认当前任务、分支和 worktree，`git status` 应干净；不要在用户正在使用的 checkout 上随意开始新任务。
4. 不扩大范围；合并、发版必须得到用户明确授权。
5. 当用户只要求“梳理、分析、评估、先出方案/样式”时，先交方案或原型并等待确认，不直接开分支或改代码；用户明确说“开始做/用方案 X”后再实施。
6. **改动范围锁（强制）**：动手前先用 3–5 行写清「改什么 / 明确不改什么 / 验收路径 / 文件边界」。用户描述使用方式、解释流程或提出“为什么”不等于授权改交互；要移动、隐藏、重命名既有入口或改变登录/填写方式时，先用一句话确认，确认前保持现状，默认保留既有入口和操作方式。

## 分支与 worktree

- 新功能/文档改动从最新 `origin/main` 切 `feature/*`、`fix/*` 或 `docs/*`；不基于未合并分支。
- 推荐使用仓库外的同级 worktree 目录（具体本机路径见主仓库 `.local/dev-local.md`）；一个 worktree 只做一个任务，同一时间只由一个代理写入。
- 新建 worktree 不包含被 `.gitignore` 忽略的本机文件。构建前按本机规范补齐证书等文件，但不得把 keystore、私钥、证书、数据、日志、截图或构建产物提交。
- **默认并行策略**：本项目已授权默认自动拆分并行任务，无需每次询问；角色、拆片粒度、递归拆分与监督阈值以 `.agents/skills/fast-parallel/SKILL.md` 的「角色模型」为唯一权威。无依赖、修改文件范围不重叠的子任务拆到独立 worktree（各自独立分支）并行；子代理只修改自己的 worktree 并自测。主代理只做需求分析与最终整理验收；规划者负责方案设计、拆解和协调执行子代理；独立监督者巡检止损；独立测试者负责验收；PR 和合并等待用户明确指示，子代理不得自行合并或升版本。
- **并行触发词**：用户消息只要出现“并行”两个字，就先读取 `.agents/skills/fast-parallel/SKILL.md`，按角色模型、拆片粒度、同轮启动多个子代理与监督止损规则执行，不得只开一个子代理就默认串行。
- **流程入口**：用户报 bug/异常/冲突时先读 `.agents/skills/troubleshoot/SKILL.md`；提出新需求/新功能/改造时先读 `.agents/skills/feature-delivery/SKILL.md`（角色与并行按 fast-parallel，进度与心跳按 agent-progress-monitor）。

## 项目结构

- `web/`：无框架前端（`web/js/app.js` 等）
- `server/`：Node 服务端、SQLite 数据与接口
- `android/`：WebView 壳、`build.ps1`、`version.txt`
- `windows/`：Windows 启动器与安装/打包脚本
- `tools/`：管理、局域网同步、反馈等命令
- `tests/`：回归测试
- `README.md`：主要用户文档与部署说明

## Android 构建与签名（重点）

- 必须使用 **PowerShell 7（`pwsh`）** 执行 `android/build.ps1`，不要用 Windows PowerShell 5.1（UTF-8 无 BOM 中文可能导致解析失败）。
- 构建前按本机规范设置 `JAVA_HOME`、`ANDROID_HOME`。
- **APK 签名 keystore 是发布身份，所有版本必须复用同一份原始 keystore**。本机唯一来源与证书指纹见主仓库 `.local/dev-local.md`。
- 发布构建必须传入 keystore 路径和期望的证书指纹；脚本在缺失 keystore 或缺少期望指纹时会直接拒绝构建，签名后用 `apksigner` 自动校验 APK 签名证书：
  ```powershell
  pwsh -NoProfile -File android\build.ps1 -Keystore '<原始keystore路径>' -ExpectedCertSha256 '<证书SHA-256>'
  ```
  也可用环境变量 `QUIZBOOK_ANDROID_CERT_SHA256` 提供期望指纹。仅本地开发需要生成临时新密钥时，必须显式加 `-AllowGenerateKeystore`；这种 APK 不能覆盖安装旧版，禁止用于发版。
- 构建后仍核对：版本与 `android/version.txt` 一致；APK 包含 `assets/server-cert.cer`；签名证书 SHA-256 与本机规范一致。
- `android/server-cert.cer` 是内置的服务器 **TLS 公钥证书**（用于 HTTPS 证书固定），不是 APK 签名密钥。新 worktree 缺失时可从主仓库复制到 worktree 的 `android/server-cert.cer`，但不要提交它。

## Flutter App（`flutter_app/`）真机安装

- 安装**只用** `pwsh -NoProfile -File flutter_app/scripts/install_android.ps1`（可选 `-Apk`、`-Serial`、`-NoLaunch`、`-KeepConfirm`）。脚本会定位 adb、读并修正 `adb_install_need_confirm`、`adb install -r`、校验 `installerPackageName=null`、启动应用并检查 FATAL EXCEPTION / ANR。
- **不要**用文件管理器点 APK，也**不要**用 `am start -a android.intent.action.VIEW -d ...apk` 触发安装。这两种都会走系统安装页，必须人工点「允许」；小米/HyperOS 上真正控制弹不弹的是 `adb_install_need_confirm`（1 = 每次弹，0 = 静默），不是「USB 调试」或「允许通过 USB 安装应用」开关。机制与实测日志见 `docs/command-failure-playbook.md` §3.4。
- 只连到平板时，平板只能证明平板行为，不能证明手机布局。

## Windows 构建与打包

- 脚本：`windows/build-install.ps1`；产物：`dist/QuizBook-Windows.zip`。
- 若已安装的 QuizBook 正在运行导致安装目录被占用、覆盖失败，不要擅自结束用户进程；本机处理细节见 `.local/dev-local.md` 的 Windows 构建小节。
- 发布 zip 应包含 `QuizBook/QuizBook.exe`、`node.exe`、`server-cert.cer` 和反馈 CLI 文件；不要把 `dist/` 或 staging 目录提交。

## 测试与 CI

- 改动后至少运行相关测试；前端/服务端改动先做 `node --check` 语法检查。
- **自动验证清单（默认生效，无需用户提醒）**：任何代码、构建或发版改动，开工即读 `.agents/skills/verify-quizbook/checklists.md`，按「任务类型 → 必测矩阵」执行该类型的固定命令、收尾回归与「回归哨兵」，收尾按该文件的汇报模板给证据。验证中发现的新问题、复发的老问题或验证路径的坑，必须按该文件「新问题回写规则」写回哨兵表 / 测试 / `features/*.md` 后再提交；只口头记住不算完成。
- **先设计验证再改代码**：动手前从用户需求倒推一张最小验证清单，至少写清「入口 → 用户操作 → 预期结果」、要覆盖的正向路径、保存类功能的刷新持久化、界面提供的错误/空状态，以及 `390x844` 手机布局；改动影响到的既有邻近流程补一条不变性断言。测试不得跟随实现改断言；确需改变既有行为时先取得用户确认，并在提交说明写明。
- **先探测设备再选验证路径**：涉及 UI 或 Android 时，先运行 `node .agents/skills/verify-quizbook/scripts/verify.mjs device`。检测到已授权手机会优先用当前提交打出的正式 APK 做真机验证；只检测到平板时，平板只能证明平板/原生功能，**不能冒充手机布局或手机真机通过**，手机布局用默认 `390x844` 的 Web 验证或 Pixel 类手机 AVD，并在汇报中写清设备类型。
- 验证分层：改动后先跑定向快速检查，提交前跑相关完整回归；用户路径可用 `.agents/skills/verify-quizbook/SKILL.md` 的真实 UI 驱动与证据目录（`drive server|files|records|account`）。没有对应配方时先用 `click`/`eval`/`shot` 驱动，再把该功能补成 `features/*.md` 和 `drive` 配方，不能只测最方便的一个入口。
- 涉及 Android 或发版时，必须用当前提交打出的正式签名 APK 安装到真机，按 `.agents/skills/verify-quizbook/features/android.md` 核对版本、签名并实测原生入口（服务器入口随分支代际不同：main 原生壳在登录页 `#authServer`；multi-server 已移入「我的 → 服务器状态」弹窗 `#serverNewUrl` 及连接/移除动作，另有服务器状态弹窗）；**不得用部署网页、无头 Chrome、或向 `localStorage` 注入 token 代替 APK 真机验证**。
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
4. 创建 tag `vX.Y.Z` 与 GitHub Release，上传 `quizbook.apk` 和 `QuizBook-Windows.zip`；不要复用旧提交的产物。
5. 发版前检查 `git status`，不提交任何密钥、证书、数据、日志、截图或构建产物。