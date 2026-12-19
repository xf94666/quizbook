# AGENTS.md

本仓库是 **QuizBook（资料与记录）**。开始任何开发、构建、测试、worktree、PR 或发版任务前，按顺序阅读：

1. 用户级通用规范 `dev-change-workflow`（若当前环境提供）
2. 项目规范：`.agents/skills/quizbook-dev/SKILL.md`
3. 本机专用规范：主仓库根目录的 `.local/dev-local.md`（若存在；已被 `.gitignore` 忽略，不提交 Git）

硬性要求：

- 未获得用户明确“合并 / merge”授权，不合并 PR、不直接推送 `main`。
- 一个任务一个分支/worktree，不顺手改无关文件；新分支从最新 `origin/main` 切出。
- 不提交 keystore、私钥、证书、token、密码、数据、日志、截图或构建产物。
- Android 发版必须复用本机原始签名 keystore，禁止在空 worktree 中自动生成新 keystore。
- 本项目默认自动并行：无依赖、修改文件不重叠的子任务自动拆分到独立 worktree/分支执行，无需每次询问；同一文件修改、有依赖步骤、合并与发版必须串行。分工不得重叠，主代理负责汇总、最终校验和提交。
- 用户消息只要出现“并行”两个字，就先读取 `.agents/skills/fast-parallel/SKILL.md`，按“只读尽量多开、写入按功能垂直切片、同轮启动多个子代理、超时止损”的规则执行，不得只开一个子代理就默认串行。
- 用户报 bug、报错、失败、异常、页面错乱或规范冲突时，先读取 `.agents/skills/troubleshoot/SKILL.md`，按固定排查流程定位根因后再修。
- 用户提出新需求、新功能或改造时，先读取 `.agents/skills/feature-delivery/SKILL.md`，按“需求分析→方案设计→验收标准→fast-parallel 并行实现→功能与页面自测→回归交付”推进，进度实时写入进度窗口。