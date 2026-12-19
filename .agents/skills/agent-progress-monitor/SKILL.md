---
name: agent-progress-monitor
description: 把任务或子代理进度显示到本机“Agent 实时进度”窗口时使用（用户说“实时汇报进度”“看子代理进度”，或启用 fast-parallel、创建 Organizer 时）。向 tasks/<taskId>.json 写任务、步骤和节点结果，子代理通过 runs/ 心跳供监督者巡检。
---

# Agent 实时进度窗口

## 固定位置与启动
- 工具与数据：`D:\Code\Project\vibe\agent-monitor`（`monitor.mjs`、`index.html`、`tasks\`、`runs\`、`profile\`）。
- 窗口是 Chrome/Edge `--app` 打开的 `http://127.0.0.1:18741/`，页面每 2 秒读 `/api/state`；服务端每次读取 `tasks\*.json`。写文件即显示，不需要操作窗口。
- 窗口日常常开：先 GET `/api/health` 探活，通则直接写 JSON；不通则用守护脚本 `powershell -NoProfile -ExecutionPolicy Bypass -File D:\Code\Project\vibe\test\.local\monitor-guard.ps1`（不健康自动后台拉起；加 `-EnsureWindow` 在无窗口心跳时重新弹窗）。强制重启用 `.local\restart-monitor-window.ps1`（主代理统一执行）。不写 JSON 就不会显示。

## 可靠性（防掉线）
- 服务独立于窗口：关掉窗口 / 浏览器退出不会停服务，服务生命周期与窗口分离。窗口关了之后双击 `打开进度窗口.cmd`（带 `--open`）会按被动心跳判断无窗口时重新打开，不重复弹窗。
- 被动心跳：`/api/health` 返回 `pid/port/uptimeMs/lastStateAt/stateRequests/msSinceLastState`；`/api/state` 的 `server` 字段携带心跳；数据目录下 `heartbeat.json` 每 5 秒刷新。页面每 2 秒请求 `/api/state` 即被动心跳。
- 页面断线自动提示“连接断开…自动重连”，恢复后提示“连接已恢复”，无需手动刷新；回到页面或网络恢复时会即时刷新。
- 守护脚本：`monitor-guard.ps1` 探活并在不健康时后台拉起；`restart-monitor-window.ps1` 为强制重启（停旧进程再拉起并轮询探活）。
- 测试隔离：用 `QB_AGENT_MONITOR_DIR` + `QB_MONITOR_PORT` 指向临时目录/端口，验收脚本 `.local\test-monitor-reliability.mjs` 跑全部用例，不碰 18741 与真实 tasks。
- 页面断线重连端到端实测：`.local\test-monitor-reconnect-browser.mjs` 用无头 Chrome 在隔离端口验证 实时连接 → 连接断开 → 自动重连 → 连接已恢复。

## 桌面快捷方式（窗口绑定模式）
- 桌面 `Agent 实时进度.lnk` → `wscript.exe launch-monitor.vbs` → 无控制台运行 `node monitor.mjs --tie-window --open`。再次双击先 `POST /api/focus-window` 把已有窗口带到前台（后台/最小化/隐藏都会 ShowWindow 恢复并前置），找不到可聚焦窗口才新开窗口。
- 关闭窗口后服务自动退出：页面 `pagehide` 发 `sendBeacon('/api/window-closed')`，宽限 2 秒无新心跳即 `shutdown('window-closed')`；无通知时 7 秒无 `/api/state` 心跳按 `heartbeat-timeout` 退出；冷启动 45 秒无心跳按 `no-window` 退出。退出时清理本工具专属 profile 的 Chrome/Edge 进程并写 `heartbeat.json` 的 `stoppedAt`/`reason`。
- 绝不把拉起的 chrome 子进程退出当作关窗信号：Chrome 单实例复用同 profile 时新 `chrome.exe` 会立即转交并退出，据此判断会误杀服务。
- `launchBrowser` 不能传 `windowsHide:true`（会把 Chrome 窗口以 SW_HIDE 启动导致窗口隐藏）。`focus-monitor.ps1` 按窗口标题 “Agent 实时进度” 枚举窗口并 `ShowWindow` + `SetForegroundWindow`；`POST /api/tie-window` 可把已运行的后台常驻服务切换为窗口绑定。
- 测试：`.local\test-monitor-tie-window.mjs`（临时目录 + 端口 19262 + 假浏览器）。

## 何时启用
- 用户说“实时汇报进度 / 打开进度窗口 / 看子代理进度 / 看它在干什么”，或启用 fast-parallel，或创建 Organizer / 任务预计超过 30 秒。
- 纯问答、很短命令不用。

## 写入规则
- 每个任务一个文件 `tasks\<taskId>.json`，taskId 用 `YYYYMMDD-HHmm-短名称`；同一时刻只能有一个任务台账写入者（当前 Owner）：主代理开工写任务与粗步骤 → 交给规划者后由规划者作为执行阶段唯一写入者 → 规划者交付后主代理做最终整理验收与收尾；每次交接在 `history` 记一条。执行子代理、监督者、测试者不得写 `tasks/*.json`，执行子代理写自己的 `runs/` 心跳、监督者写告警/通知、测试者写测试报告，由当前 Owner 汇总进任务台账。
- 顶层字段：`title`、`project`、`conversation`、`status`（`planning | running | waiting | completing | completed | error`）、`summary`、`steps[]`、`history[]`。
- `steps[]`：`id`（稳定唯一）、`title`、`agent`、`status`（`pending | doing | blocked | done`）、`parent`（可选）、`tags`（必须带：如 `backend` / `frontend` / `android` / `test` / `ui-test` / `browser` / `device` / `docs` / `report` / `ops` / `deploy` / `ssh` / `cleanup` / `readonly` / `disk`）、规模输入（`files`、`lines` 数字，或 `scope`: `tiny|small|medium|large|xlarge`、`complexity`: 0.5–3）、`note`、`result`。
- **不要写时间字段**：不写 `startedAt` / `doneAt` / `addedAt` / 任何 `HH:mm`，也不用先取 `Get-Date`。时间完全由 monitor 服务端观察：轮询发现任务或步骤从未完成→doing→done/blocked 的状态变化时，用服务端当前时间写入台账 `observations.json`（按 taskId+stepId 保存 `firstSeenAt/doingAt/doneAt/blockedAt` 与 `statusHistory`，重启后从台账恢复）；任务创建/首次看到时间取文件 birthtime/服务端首次看到时间。旧任务里遗留的模型 HH:mm 只作兼容回退，优先级低于服务端观察时间。**旧步骤/旧任务没有任何时间依据时不要编造，也不要补写时间**：服务端算不出实际用时的步骤在页面明确显示“实际未知”。
- **不要凭感觉写 `estimateMin`**：monitor 会按步骤 `tags` + 规模输入用 `estimate.mjs` 公式自动算（类别实际用时基准 × 规模系数，并做历史层级收缩）；只有步骤完全没有 tags 时，手填 `estimateMin` 才作为兜底并标 `低置信`，不进入可靠校准。旧任务/旧步骤缺 tags 与规模时，服务端会从步骤 tags、任务 tags、标题关键词推断并按公式补估，页面标 `补估` + `低置信`（`estimateBackfill=true`）；无步骤且无估时的历史任务页面显示 `暂无预估（历史任务未记录）`，不是数据丢失。
- 先粗后细：开始只写 3–6 个粗步骤；开发/改造任务按 fast-parallel 的工程阶段写粗步骤，至少体现「需求分析 / 方案设计 / 并行实现与监督 / 独立测试 / 最终验收」；拆分确定后用新 `id` + `parent` 追加子步骤，旧步骤不改写，**父子最多 2 层**（如 `s1` → `s1.a` / `s1.b` / `s1.c`）。`agent` 必须写清角色：`主代理`、`规划者`、`执行子代理X`、`监督者`、`测试者`；执行子代理、监督者、测试者各自使用独立名称。新增步骤同样要带 `tags`（和规模输入），否则页面/剩余时长估计会按通用类默认规模给出低置信估计。
- 状态按真实流转：`pending → doing`（写一句 `note`）`→ done`（写一句 `result`）；卡住写 `blocked` + `note`（写清具体原因、已试方案、需谁处理）；不从 `pending` 直跳 `done`。监督者判定阻塞后通知当前 Owner 立即改为 `blocked` 并记录；不允许用 `doing` 长期掩盖阻塞。
- **单代理同时只做一条（硬规则）**：同一个 `agent` 在同一时刻只能有 **1 条叶子步骤**为 `doing`（多个代理并行时总 `doing` 随代理数增加，但每个代理仍只有 1 条）。拆分子步骤必须写 `parent` 指向父步骤 id；**有子步骤的父步骤不要再标 `doing`/不要和子步骤同时 doing**——父子都标 doing 会显示成“同一代理多条进行中”。父步骤状态到位时可直接随最后一个子步骤标 `done`（或在子步骤全部 done 后再标 done）。
- 渲染层保护（monitor/UI 自动做，但不要依赖它兜底）：有子步骤的父步骤不进入“正在做/待做/已完成”列表；同一 `agent` 若因数据仍有多条 `doing`，页面只显示最近开始的一条并标 `数据异常`。看到 `数据异常` 应回到 JSON 修状态（把多余的改回 `pending` 或补 `done`）。
- 页面卡片不重复显示时间：每张卡只保留 开始 / 当前或完成时间 / 已用或实际用时 / 预估总时长 文字事实；总进度环只承担一个核心信息——按叶子步骤预估时间加权的四段进度（已完成绿 / 正在做蓝 / 阻塞红 / 待做黄），环心固定显示“总进度 XX%”，环下显示“已完成 / 共 / 剩余”分钟与图例；实际用时为空显示“实际未知”，低置信/补估/暂无预估/实际未知都是正常标注，不要改成 0 或留空。
- 标题写用户能看懂的可验证动作，动词开头，一条只写一件事；不写百分比，页面自动算。
- `history` 只记关键事件（写 `text` 即可，`time` 可省略），最新放最后，保留 5–8 条。任务顶层 `tags` 可省略：服务端会从步骤 tags 自动汇总推断（tasks[].tagsInferred=true），写了更好。
- 估时/剩余口径（服务端计算，页面展示）：5 类 `dev 开发实现 / verify 测试验收 / docs 文档整理 / ops 运维执行 / investigate 排查清理`（+ `general` 兜底），每类参数是“实际用时基准 × 规模”的公式同口径估计，历史样本少时向先验收缩并标注 `estimateConfidence=low`；`initialEstimateMin` 是首次看到任务时的总估（不再改变，用于追溯拆步骤造成的跳动），`currentEstimateMin` = 已用 + 剩余，`remainingMin` = 未完成叶子步骤的校准估计关键路径 + 协调余量（不再用“总估 − 已用”）。页面环心显示“总进度 XX%”（按叶子步骤预估加权四段），剩余分钟显示在环下说明；低置信会标 `低置信`——不要对用户宣称估时很准。需要单独估一个步骤/任务时可调用 `node "D:\Code\Project\vibe\agent-monitor\estimate.mjs" --scope step --lines 80 --files 1 --tags browser`（或 `GET /api/estimate?...`）。
- 节点必写（硬要求）：开工、拆分、开始/完成一步、卡住、收尾、无法继续时都必须立即写盘；不能只写初始计划后长期不更新，也不能等最后凭记忆补。
- 不改别人的任务文件；不把本机路径、任务文件或截图提交进业务仓库；记录失败不阻塞开发。

## 角色、运行心跳与监督（与 fast-parallel 配合）
- 角色职责、拆片粒度与监督阈值以 `fast-parallel` 的「角色模型」「监督者巡检与止损」为唯一权威；本 Skill 只定义进度/心跳文件怎么落盘。
- **执行子代理心跳文件**：每个执行子代理写自己的 `D:\Code\Project\vibe\agent-monitor\runs\<taskId>\<runId>.json`（`runId` 如 `s1.a` 或 `s1-a`，不得与别人重名），不得写 `tasks/*.json`。字段：`taskId`、`runId`、`stepId`、`agent`、`role`（`executor` / `supervisor` / `tester`）、`phase`（当前动作，动词短语）、`progress`（字符串或对象，如 `{"moved":444,"total":444}`）、`status`（`running | done | blocked`）、`lastError`、`errorCount`。**不写时间字段**，监督者按文件 mtime 判断心跳新鲜度。
- 刷新时机：开工写第一版；阶段切换/关键进展/遇阻/同一错误累计/完成时立即刷新；长动作至少每 10–15 秒刷新一次；完成写 `status=done`，卡住写 `status=blocked` + `lastError` + `errorCount`。
- **监督者**：独立角色，不写 `tasks/*.json` 和业务代码；它写自己的 `runs/<taskId>/supervisor.json`（`role=supervisor`，记录本轮巡检结论与已发起动作）并读取 `tasks/<taskId>.json` 与所有 `runs/<taskId>/*.json`，按 `fast-parallel` 阈值判定并上报。发现异常后通知当前任务 Owner 更新对应步骤为 `blocked` 并写原因；Owner 失联时直接上报主代理/用户。
- **测试者**：独立角色，不改实现代码、不写 `tasks/*.json`；写自己的 `runs/<taskId>/tester.json` 或 `.local/verify-artifacts/` 下的测试报告（含命令、退出码、截图路径、通过/失败清单），并同时回报规划者与主代理；失败退回修复后必须重新测试再回报。
- 派发写入子代理前，规划者把它负责的切片拆成 2–5 条子步骤（`parent` + 独立 `agent` + `pending`）写入任务台账；浏览器/设备/远端验收等耗时较长的任务也要拆阶段步骤。
- 有子步骤的父步骤等所有子步骤完成后再标 `done`（时间由服务端观察自动记录，不用手写）；父步骤不要和子步骤同时标 `doing`，子步骤必须写 `parent`；同一个 `agent` 同时只保留 1 条叶子 `doing`。

## 收尾（必须在最终回复前完成）
- 全部完成：所有步骤都写 `done`，顶层 `status` 写 `completed`；不要把仍有 `pending` / `doing` / `blocked` 的任务标成 `completed`。
- 部分失败/卡住/无法继续：保留未完成步骤和原因，顶层写 `waiting` 或 `error`；若对话即将结束，也必须在最终回复前把最新状态、未完成项和 `history` 写入，不能停在旧的 `doing`。
- 收工前读回自己的 JSON 自检：`status` 与步骤状态一致、所有节点更新已落盘；写盘失败要重试并在回复里说明，不能静默忽略。
- 所有步骤都为 `done` 且 2 分钟未更新，窗口才自动按已收尾显示；仍有 `pending` / `blocked` / `doing` 时不会误判完成，但超过 30 分钟无更新会显示为“已中断”，之后再有写入会自动恢复为进行中。**这 30 分钟只是面板兜底，不能替代监督者**：运行中的任务须靠 `runs/` 心跳与监督者巡检更早发现失联、无进展和重复错误。
- 独立测试未通过、监督者有未处理阻塞时，任何步骤不得标 `done`；主代理最终收尾前必须读回测试者报告与监督者记录。
- 文件小样：`{"title":"…","project":"QuizBook","conversation":"…","status":"running","summary":"…","steps":[{"id":"s1","title":"…","agent":"主代理","status":"doing","tags":["browser"],"files":1,"lines":80,"note":"…"}],"history":[{"text":"开始处理"}]}`（不写任何时间字段与 estimateMin；时间由 monitor 台账记录，估时由 tags+规模自动公式生成）