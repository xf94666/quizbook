---
name: agent-progress-monitor
description: 把任务或子代理进度显示到本机“Agent 实时进度”窗口时使用（用户说“实时汇报进度”“看子代理进度”，或启用 fast-parallel、创建 Organizer 时）。向 tasks/<taskId>.json 写任务、步骤和节点结果，窗口自动读取显示。
---

# Agent 实时进度窗口

## 固定位置与启动
- 工具与数据：`C:\Users\lenovo\AppData\Local\Doubao\agent-monitor`（`monitor.mjs`、`index.html`、`tasks\`、`profile\`）。
- 窗口是 Chrome/Edge `--app` 打开的 `http://127.0.0.1:18741/`，页面每 2 秒读 `/api/state`；服务端每次读取 `tasks\*.json`。写文件即显示，不需要操作窗口。
- 窗口日常常开：先 GET `/api/health` 探活，通则直接写 JSON；不通再后台运行 `monitor.mjs`（或双击 `打开进度窗口.cmd`），已有服务会复用。不写 JSON 就不会显示。

## 何时启用
- 用户说“实时汇报进度 / 打开进度窗口 / 看子代理进度 / 看它在干什么”，或启用 fast-parallel，或创建 Organizer / 任务预计超过 30 秒。
- 纯问答、很短命令不用。

## 写入规则
- 每个任务一个文件 `tasks\<taskId>.json`，taskId 用 `YYYYMMDD-HHmm-短名称`；一个任务只有主代理/Organizer 一个写入者，子代理不得写。
- 顶层字段：`title`、`project`、`conversation`、`status`（`planning | running | waiting | completing | completed | error`）、`summary`、`steps[]`、`history[]`。
- `steps[]`：`id`（稳定唯一）、`title`、`agent`、`status`（`pending | doing | blocked | done`）、`parent`（可选）、`addedAt / startedAt / doneAt`（真实 `HH:mm`）、`note`、`result`。
- 先粗后细：开始只写 3–6 个粗步骤；拆分确定后用新 `id` + `parent` 追加子步骤，旧步骤不改写，最多 2 层。
- 状态按真实流转：`pending → doing`（写 `startedAt` 和一句 `note`）`→ done`（写 `doneAt` 和一句 `result`）；卡住写 `blocked` + `note`；不从 `pending` 直跳 `done`；同时最多 1–2 个 `doing`。
- 标题写用户能看懂的可验证动作，动词开头，一条只写一件事；不写百分比，页面自动算。
- `history` 只记关键事件，最新放最后，保留 5–8 条。
- 时间必须真实（写前先取 `Get-Date -Format 'HH:mm'`）；比文件更新时间超前的时间会被窗口丢弃。
- 只在节点更新：开始、拆分、开始/完成一步、卡住、结束；不每 15–30 秒刷新。
- 不改别人的任务文件；不把本机路径、任务文件或截图提交进业务仓库；记录失败不阻塞开发。

## 并行子代理（与 fast-parallel 配合）
- 派发写入子代理前，把它负责的切片拆成 2–5 条子步骤（`parent` + `agent` + `pending`）写入；纯只读或很短的子代理 1 条即可。
- 子代理开始 / 卡住 / 完成时向 Organizer 汇报，Organizer 立即更新对应子步骤；滚动补位的新切片同样先拆步骤再开工。

## 收尾
- 全部完成：`status` 写 `completed`，步骤全部 `done` 或标明 `blocked` 及原因，然后停止写入；失败写 `error`。
- 没有 `doing` 步骤且 2 分钟未更新的进行中任务，窗口会自动按已收尾显示；之后再写入会恢复。
- 文件小样：`{"title":"…","project":"QuizBook","conversation":"…","status":"running","summary":"…","steps":[{"id":"s1","title":"…","agent":"主代理","status":"doing","startedAt":"16:08","note":"…"}],"history":[{"time":"16:08","text":"…"}]}`