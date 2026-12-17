# AGENTS.md

本仓库是 **QuizBook（资料与记录）**。开始任何开发、构建、测试、worktree、PR 或发版任务前，按顺序阅读：

1. 用户级通用规范 `dev-change-workflow`（若当前环境提供）
2. 项目规范：`.agents/skills/quizbook-dev/SKILL.md`
3. 本机专用规范：`%USERPROFILE%\.quizbook\dev-local.md`（若存在；不在 Git 内）

硬性要求：

- 未获得用户明确“合并 / merge”授权，不合并 PR、不直接推送 `main`。
- 一个任务一个分支/worktree，不顺手改无关文件；新分支从最新 `origin/main` 切出。
- 不提交 keystore、私钥、证书、token、密码、数据、日志、截图或构建产物。
- Android 发版必须复用本机原始签名 keystore，禁止在空 worktree 中自动生成新 keystore。
- 需要开启多个子代理前先询问用户；分工不得重叠，不能同时修改同一个 worktree。