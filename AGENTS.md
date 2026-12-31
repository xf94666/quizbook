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
- 本项目默认自动并行：无依赖、修改文件不重叠的子任务自动拆分到独立 worktree/分支执行，无需每次询问；同一文件修改、有依赖步骤、合并与发版必须串行。角色分工以 `.agents/skills/fast-parallel/SKILL.md` 的「角色模型」为唯一权威：主代理只做需求分析与最终整理验收；规划者负责方案设计与拆解协调；执行子代理只改自己边界；独立监督者巡检状态并处理卡死/超时/重复失败；独立测试者负责功能、页面与回归验收并回报证据。
- 用户消息只要出现“并行”两个字，就先读取 `.agents/skills/fast-parallel/SKILL.md`，按角色模型、拆片粒度、递归拆分、同轮启动多个执行子代理、监督者巡检止损的规则执行，不得只开一个子代理就默认串行。
- 用户报 bug、报错、失败、异常、页面错乱或规范冲突时，先读取 `.agents/skills/troubleshoot/SKILL.md`，按固定排查流程定位根因后再由规划者安排修复与独立测试。
- 用户提出新需求、新功能或改造时，先读取 `.agents/skills/feature-delivery/SKILL.md`，按“主代理需求分析→规划者方案设计与拆解→执行子代理实现+监督者巡检→独立测试者验收→主代理最终整理验收”推进，进度实时写入进度窗口。
- 验证默认生效：任何改动开工即按 `.agents/skills/verify-quizbook/checklists.md` 的「任务类型 → 必测矩阵」与「回归哨兵」执行固定验证，无需用户手动调用 `verify-quizbook`；新发现问题或复发的老问题必须按该文件的「新问题回写规则」回写哨兵/测试/配方后再提交。
- 反馈/需求状态与历史归档统一维护在 `docs/feedback-status.md`（唯一总览）：改动涉及 `#n`、`Bn`、`§4`、`模板` 时，必须在同一分支/提交中同步更新对应行（状态、落点/PR/版本、验证结果），纯分析任务只更新该文件对应状态行与方案摘要、不得把待做标成完成；不再新建分散的反馈分析/详情/批次验收文档，发现冲突以 `origin/main` 代码、PR 和最新验证为准并当场修正总览。
- 执行 shell 命令、构建、测试、ADB 或 Git 操作前先阅读 `docs/command-failure-playbook.md`，按「执行前检查清单」和「高频错误速查表」规避常见失败；遇到新错误时把现象、根因和处理补回该文档。
- Android 真机安装统一走 `pwsh -NoProfile -File flutter_app/scripts/install_android.ps1`：它定位 adb、把小米/HyperOS 的 `adb_install_need_confirm` 置 0、`adb install -r`、校验 `installerPackageName=null`、启动并查崩溃。不要用文件管理器点 APK，也不要用 `am start` 触发安装页——那两种方式一定弹「允许安装」并卡住等人工点击，事后还会被误当成「USB 调试没生效」。
