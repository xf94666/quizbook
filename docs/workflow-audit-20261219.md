# Skill 工作流现状审计（troubleshoot 首个应用案例）

- 日期：2026-12-19
- 范围：仓库 `.agents/skills/**`、`AGENTS.md`、本机 `.local/dev-local.md`、用户级 `.user_skills/**`
- 结论：确认 5 处口径冲突/过期描述，已按「单一权威口径 + 仓库与用户级副本一致」修复，并新增 `troubleshoot`、`feature-delivery` 两个流程 Skill；未推送、未合并。

## 1. 定界

- **现象**：并行 Skill 与进度监控 Skill 对进度 JSON 的 `estimateMin` 要求相反；进度监控 Skill 对页面进度环的描述与当前 `monitor/index.html` 实现不一致；`quizbook-dev` 与 `.local/dev-local.md` 的并行触发词、进度字段仍是旧版。
- **期望**：同一规则只有一个权威口径；仓库 `.agents/skills` 与用户级 `.user_skills` 同名副本逐字节一致。
- **影响范围**：所有读取这些 Skill 的后续开发/排查任务；不会直接影响 QuizBook 运行时功能。
- **复现方式**：只读对比下列文件行号即可稳定复现。

## 2. 取证（修复前）

| 证据（修复前行号） | 事实 | 权威依据 |
| --- | --- | --- |
| `.agents/skills/fast-parallel/SKILL.md:52`（旧） | 要求「每个叶子步骤开工/拆分时必须写 `estimateMin`」 | `.agents/skills/agent-progress-monitor/SKILL.md:37,59`：不要凭感觉写 `estimateMin`，由 `tags` + 规模输入经 `estimate.mjs` 公式生成 |
| `.agents/skills/agent-progress-monitor/SKILL.md:42`（旧） | 「进行中环中心=剩余 ETA，已完成环中心=实际用时」 | `C:\Users\lenovo\AppData\Local\Doubao\agent-monitor\index.html:690-695`：环心固定为「总进度 XX%」，四段进度环（已完成/正在做/阻塞/待做）；`706-707` 环下显示 已完成/共/剩余 分钟 |
| `.agents/skills/agent-progress-monitor/SKILL.md:45`（旧） | 「页面环中心显示剩余 ETA」 | `monitor.mjs:711-717`：`currentEstimateMin = 已用 + 剩余`，`remainingMin` 为剩余关键路径估计；环心展示进度百分比 |
| `.agents/skills/quizbook-dev/SKILL.md:23`（旧） | 触发词只写「全速并行 / 极速模式 / 开满子代理」 | `AGENTS.md:16` 与 `fast-parallel/SKILL.md:9`：用户消息只要出现「并行」两个字就启用 |
| `.local/dev-local.md:12-15`（旧） | 触发词同样只写「全速并行」；第 23 行进度字段写 `agent/percent/details/updatedAt`、`peek_task_progress` | `agent-progress-monitor` 契约：`title/project/conversation/status/summary/steps[]/history[]`，不写时间字段与 `estimateMin` |
| 用户级 `.user_skills/{fast-parallel,agent-progress-monitor}/SKILL.md` | 与仓库修改前一致，未随新规则更新 | 需在修复后同步 |
| worktree `D:\Code\Project\vibe\test-worktrees\verify-skill-v2`（分支 `docs/verify-quizbook-v2`，`e3a4244`） | 已有完整的 `verify-quizbook`（含 `checklists.md`、`scripts/verify.mjs`、`features/`），但当前分支没有该技能 | `feature-delivery` 用「若存在」分支表述，不假设已合并 |

## 3. 根因

1. **缺少单一权威口径**：`fast-parallel`、`agent-progress-monitor`、`quizbook-dev`、`.local/dev-local.md` 在多次迭代中分别更新，估时字段归属、进度环改版文案、触发词扩写都没有回改相邻文件。
2. **副本靠人工同步**：用户级 `.user_skills` 同名副本没有随仓库规则更新。
3. **本机规范滞后**：`.local/dev-local.md` 的进度字段停留在旧版任务 JSON 结构。

## 4. 方案与验收标准

- 新增 `troubleshoot`：固定 定界复现 → 只读取证 → 根因定位 → 方案与验收 → 修复 → 回归验收 → 记录交付；引用 `systematic-debugging`、`verification-before-completion`、`fast-parallel`、`feature-delivery`、`agent-progress-monitor`、`retro`。
- 新增 `feature-delivery`：固定 实时进度 → 需求分析 → 方案设计 → 并行拆解 → 实现 → 功能+页面自测 → 回归交付；强制页面验收与新鲜证据。
- 修复冲突并统一触发词；`AGENTS.md` / `quizbook-dev` 增加两个流程入口。
- 验收标准：
  1. 两个新 Skill frontmatter 合法、name 与目录一致、description 含触发词；
  2. `troubleshoot` 七阶段与完成判据齐全，引用 `systematic-debugging` 铁律与首个案例链接；
  3. `feature-delivery` 覆盖需求/非目标/验收标准、并行拆分、功能验证、页面验证（`verify-quizbook` 若存在）、`verification-before-completion` 收尾门禁、进度 JSON 规则；
  4. 旧口径残留归零，仓库与 `.user_skills` 同名副本逐字节一致；
  5. 只读结构校验脚本全部通过；`git diff` 仅含预期文件；未推送、未合并。

## 5. 修复

| 文件 | 修复后行号 | 修复内容 |
| --- | --- | --- |
| `.agents/skills/fast-parallel/SKILL.md` | 13、53 | 新增流程入口说明；删除手写 `estimateMin` 要求，改为必写 `tags` + 规模输入、不写 `estimateMin` 与时间字段 |
| `.agents/skills/agent-progress-monitor/SKILL.md` | 38、42、45 | 剩余时长估计措辞；环心改为「总进度 XX%」四段进度，剩余分钟在环下说明 |
| `.agents/skills/quizbook-dev/SKILL.md` | 23-24 | 触发词统一为「并行两个字」；新增 troubleshoot / feature-delivery 流程入口 |
| `.local/dev-local.md` | 12-15、24 | 并行触发词与流程入口对齐；进度字段改为 `steps[]/history[]` 契约（不入库） |
| `AGENTS.md` | 17-18 | 新增两个流程的必读指针 |
| `.agents/skills/troubleshoot/SKILL.md` | 全文 140 行 | 新增问题排查固定流程 Skill |
| `.agents/skills/feature-delivery/SKILL.md` | 全文 126 行 | 新增新功能开发固定流程 Skill |
| 用户级 `.user_skills/{fast-parallel,agent-progress-monitor,troubleshoot,feature-delivery}/SKILL.md` | — | 与仓库逐字节同步 |

## 6. 回归与验收

- 结构校验：`node D:\Code\Project\vibe\test\.local\skill-flows-check.mjs` → `SUMMARY: 58/58 passed, 0 failed`（frontmatter、必备条款、副本字节一致、旧口径残留、引用 skill 可解析、进度 JSON 契约）。
- 状态验收：`git diff --stat` 仅预期文档文件；新增两个 Skill 为预期未跟踪文件；未执行 push / merge，未改 `main`。
- 作用域自检：`worklog scope-check` 结果见本次收工记录。

## 7. 风险与遗留

- 用户级 `.user_skills` 副本靠脚本同步，后续修改仓库 Skill 后需要重新同步并跑 `skill-flows-check.mjs`。
- `verify-quizbook` 仍在未合并分支（`docs/verify-quizbook-v2`）；合并前，页面验收按 `feature-delivery` 的「不存在时」分支执行（隔离实例 + Chrome/CDP 点击路径 + 截图核对 + 邻近回归断言）。
- 多个历史分支仍待用户决定是否合并；本次未做任何合并/推送。