---
name: quizbook-dev
description: QuizBook（资料与记录）项目开发规范。任何修改代码、测试、Android/Windows 构建、worktree、PR 合并或发版任务，开始前必须先读取本 Skill，并读取仓库根目录 AGENTS.md。
---

# QuizBook 开发规范

适用于 `xf94666/quizbook`（QuizBook / 资料与记录）。通用安全红线见用户级 `dev-change-workflow`；本机路径和签名密钥信息见主仓库根目录的 `.local/dev-local.md`（被 `.gitignore` 忽略，不提交 Git）。

## 开始前

1. 阅读仓库根目录 `AGENTS.md`。
2. 涉及构建、签名、worktree 或发版时，必须阅读主仓库根目录的 `.local/dev-local.md`（或用户级 `quizbook-local-dev` 技能；新 worktree 不包含该忽略文件时，从主仓库路径读取）。
3. 确认当前任务、分支和 worktree，`git status` 应干净；不要在用户正在使用的 checkout 上随意开始新任务。
4. 不扩大范围；合并、发版必须得到用户明确授权。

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
- 新建 worktree 的 `android/.build/` 默认是空的；此时直接运行 `build.ps1` 会自动生成新的 keystore，导致已安装旧版无法覆盖升级（`安装失败(-7)`，与已安装应用签名不同）。发版构建前必须确认使用的是原始 keystore，绝不能让构建脚本静默生成新 keystore。
- 构建后核对：版本与 `android/version.txt` 一致；APK 包含 `assets/server-cert.cer`；用 `apksigner verify --print-certs` 核对签名证书 SHA-256 与本机规范一致。
- `android/server-cert.cer` 是内置的服务器 **TLS 公钥证书**（用于 HTTPS 证书固定），不是 APK 签名密钥。新 worktree 缺失时可从主仓库复制到 worktree 的 `android/server-cert.cer`，但不要提交它。

## Windows 构建与打包

- 脚本：`windows/build-install.ps1`；产物：`dist/QuizBook-Windows.zip`。
- 若已安装的 QuizBook 正在运行，`%LOCALAPPDATA%\Programs\QuizBook\app\node.exe` 可能被占用，导致安装脚本覆盖失败；不要擅自结束用户进程，可在隔离目录按脚本逻辑暂存打包，或等用户退出后再安装。
- 发布 zip 应包含 `QuizBook/QuizBook.exe`、`node.exe`、`server-cert.cer` 和反馈 CLI 文件；不要把 `dist/` 或 staging 目录提交。

## 测试与 CI

- 改动后至少运行相关测试；前端/服务端改动先做 `node --check` 语法检查。
- 常用回归：`auth-restore-test.mjs`、`admin-ui-test.mjs`、`feedback-test.mjs`、`feedback-cli-test.mjs`、`feedback-ui-test.mjs`、`account-ui-test.mjs`、`account-switch-ui-test.mjs`、`desktop-remote-test.mjs`、`ui-test-local.mjs`。
- `ui-test-local.mjs` 和 `lan-ui-test.mjs` 依赖本机硬编码路径/ADB，当前不进入 GitHub CI；不要向 CI 加入依赖本机绝对路径的测试。
- 测试若覆盖已跟踪截图（如 `tests/local-category-manager.png`），结束后用 `git restore` 恢复，不要提交测试副产物。
- GitHub Actions 必过检查名为 `verify`；`main` 受规则集保护，必须走 PR，不能直接 push 或本地直接合并。

## 发版

1. 版本号按 SemVer（`MAJOR.MINOR.PATCH`）在发布时统一升级，日常修改不升版本号。发版时按改动类型选择一个新版本：修复/兼容性小改动升 PATCH（如 `0.5.6` → `0.5.7`），新增功能或明显行为变化升 MINOR（如 `0.5.7` → `0.6.0`），不兼容变更升 MAJOR；在 release 分支同步 `android/version.txt`、`README.md` 顶部版本、`web/js/app.js` 版本兜底值。
2. 从最新 `main` 准备 release 分支，测试和 CI 通过后，等待用户明确说“合并 / merge”再合并；PR 仅在用户明确要求时创建或更新。
3. 构建 Android APK 与 Windows zip，核对版本、签名指纹、内置服务器证书和文件大小。
4. 创建 tag `vX.Y.Z` 与 GitHub Release，上传 `quizbook.apk` 和 `QuizBook-Windows.zip`；不要复用旧提交的产物。
5. 发版前检查 `git status`，不提交任何密钥、证书、数据、日志、截图或构建产物。