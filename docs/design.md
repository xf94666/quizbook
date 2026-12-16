# QuizBook Design

只记录当前已经实现的行为与边界，不写未来方案。使用说明、部署和开发流程见 [README](../README.md)。

## Architecture

- **Frontend**: `web/` 是无框架、无构建步骤的静态页面（`index.html`、`css/app.css`、`js/app.js`、`js/net.js`、`js/sha256.js`）。页面状态、资料元数据、记录和草稿都在浏览器端处理。
- **Server**: `server/server.js` 是单进程 Node 22 服务，零运行时依赖，使用内置 `node:http`/`node:https` 与 `node:sqlite`。它托管 `web/` 静态文件，并提供账号、同步指针、管理员、反馈接口；同时保留旧版题库/练习记录接口以兼容已有数据。`server/lib/` 按认证、SQLite、同步、管理、反馈、迁移拆分。
- **Android**: `android/` 是 WebView 壳，负责原生文件访问、外部应用打开、更新安装和局域网接收端；页面仍由 `web/` 提供。
- **Windows desktop**: `windows/launcher.cs` 启动本机 Node 服务并用 Edge/Chrome `--app` 打开本地页面；数据与浏览器配置分别放在 `%LOCALAPPDATA%\QuizBook\data` 和 `%LOCALAPPDATA%\QuizBook\browser-profile`。
- **CLI / host tools**: `tools/admin.mjs` 直连 SQLite 做管理员后门；`tools/feedback.mjs` 联网登录管理员账号查看反馈；`tools/lan-host.mjs` 在电脑上托管页面和局域网同步服务；`tools/make-cert.ps1` 生成自签证书。

## Data Storage

### Client (browser / WebView)

| Data | Location |
|---|---|
| 未登录资料、记录、分类 | `localStorage["qb.local.v1"]` |
| 登录账号的资料、记录、分类 | 首个账号 `qb.v1`，其他账号 `qb.v1:<userId>` |
| 登录 token 与当前账号 | `localStorage["qb.auth"]` |
| 本机设备标识与名称 | `localStorage["qb.device.v1"]` |
| 同步状态缓存 | `localStorage["qb.sync.v1:<userId>"]` |
| 保存过的多账号列表 | `localStorage["qb.accounts.v1"]` |
| 未保存表单草稿 | `localStorage["qb.drafts.v1"]`（约 1 秒自动保存，7 天过期，单字段上限 100KB） |
| 外观、自动更新开关 | 本机 `localStorage` |
| 资料原件 | 本机 `files/docs/`（Android 为应用私有目录）；元数据只存文件名、大小、修改时间 |
| 垃圾站 | `files/docs/trash/`，删除资料先移入，30 天后清理 |
| 运行日志 | `files/logs/app-YYYY-MM-DD.log`，保留 30 天，不记录资料正文 |

选中但尚未上传的文件对象不能写入草稿，重新打开表单后需要重新选择。资料和记录不会因为登录或切换账号自动迁移。

### Server

- 数据目录由 `QUIZBOOK_DATA` 指定，默认项目根目录 `data/`；主库是 `data/quizbook.db`（SQLite），token 签名密钥在 `data/auth-secret`。
- 表：`meta`、`groups`、`users`、`invites`、`banks`、`bank_questions`、`attempts`、`sync_state`、`sync_devices`、`feedback`。
- `users` 保存账号名、scrypt 密码哈希/PIN 哈希、角色、强制改密标记；`invites` 保存群组邀请码与是否必填。
- `banks`、`bank_questions`、`attempts` 是旧版题库/练习记录兼容表；当前主流程的资料和记录正文仍只保存在客户端。
- `sync_state`、`sync_devices` 只保存每个账号最近一次的数据指纹（SHA-256）、递增序号、时间、设备名/设备摘要，**不保存资料文件或记录正文**。
- `feedback` 保存用户反馈正文、页面、平台、版本、脱敏日志和状态；完整日志包另存 `data/feedback/<id>.json`。
- 启动时会把旧版 JSON/JSONL 数据迁入 SQLite，原文件保留；旧版 `data/invite.txt` 首次启动时迁入数据库。

## Page Structure

顶层只有三个页面，用底部导航（宽屏为侧边）切换：

1. **资料**：资料列表、搜索、分类筛选、右下角新建；点卡片进入整屏查看/编辑页，次要操作在卡片「⋮」菜单。子页面/弹层包括分类管理、内置资料查看器、文件选择与导入。
2. **做题记录**：记录列表、搜索、分类筛选、关联资料选择；点卡片进入整屏编辑页，历史和删除在卡片「⋮」菜单。
3. **我的**：按组展示账号、同步状态、并入本机数据、外观、更新、安装更新权限（Android）、数据、局域网同步、分类管理、存储位置、扫描本地文件、运行日志、管理员入口（仅管理员）、修改账号/密码、切换账号、问题反馈和关于。

### Navigation & copy

- 子页面统一在左上角放返回箭头；返回来源页并保留当前登录状态。顶层页面不显示返回按钮。
- 登录/注册页从哪进回哪（我的或切换账号）；内置查看器返回原资料页。
- 管理页、切换账号、强制改密页是整页，不放在弹窗里；其余工具类面板可作为弹层打开。
- Android 系统返回键优先关闭最上层弹层/查看器，没有弹层再退出。
- 界面不显示本机地址、端口、服务实现细节或重复解释文案，只保留操作必需的状态、结果和风险提示。

## Account & Sync

- 不登录也能使用本机模式；账号是可选的。注册默认需要邀请码，注册结果一律为 `member`，第一个账号也不自动提权。
- 管理员通过 `node tools/admin.mjs role <账号> admin`、`create-admin`，或由现有管理员在「我的 → 管理」中调整。新管理员初始密码首次登录强制改密。
- 登录 token 为 30 天无状态 HMAC；每次请求重新读取 `users.role`，因此角色调整立即生效。普通用户可改密码和账号名（改账号名需当前密码确认）。
- 「切换账号」页面保存本机登录过的多个账号，可免密切换、移除保存的账号；退出登录会移除当前账号在本机的凭据并回到本机模式。切换只切换登录身份，不迁移资料。
- 账号云端同步只比对指针：客户端保存后计算 SHA-256 指纹，调用 `sync/check`、`sync/commit` 与服务器记录比较序号；状态为已同步、本机较新、服务器较新或两端不同。冲突时「以本机为准」只更新服务器指针，不覆盖另一台设备的内容。新设备登录同一账号不会自动获得资料或记录。
- 局域网同步是独立通道：同 Wi-Fi 通过 UDP 8738 发现，或手动输入 `IP:端口`；首次配对使用屏幕上的 6 位配对码或本机人工接受，配对后双方保存 32 位密钥。每次传输前对方设备必须再次确认；记录按 id 合并，资料落盘时重名加来源后缀。单文件上限 8MB。

## Permission Boundaries

- 每个账号的数据在客户端按 userId 分开存储；管理员接口仅 `admin` 角色可用，普通成员返回 403 且看不到入口。
- 管理员不能修改自己的角色，避免把最后一个管理员锁在门外；邀请码 4–32 位字母或数字并统一转大写。
- `must_change_password = 1` 的账号只能访问 `auth/me`、`auth/change-password`、`auth/change-name`，其他业务接口返回 403，直到改密完成。
- 服务器默认只监听 `127.0.0.1:8730`，公开访问需显式设 `QUIZBOOK_HOST=0.0.0.0` 并放在 HTTPS 反向代理（Caddy/Tailscale Serve）后面；局域网同步端口不要暴露到公网。
- 登录失败按 IP 与账号分别限流：账号连续错 10 次锁 10 分钟，IP 窗口 10 分钟内最多 15 次；JSON API 只认 `Authorization` 头，不接受 URL token；不放通配 CORS；响应带 `nosniff`、`X-Frame-Options: DENY`、`Referrer-Policy: no-referrer`、HSTS。
- 局域网同步未配对设备只能看到设备名；配对码不通过公开接口返回；传输接口要求配对后密钥。

## Known Limitations

- 账号同步不搬运内容：服务器只保存同步指针；跨设备迁移资料和记录目前仍靠「局域网同步」（需同一局域网，单文件上限 8MB）。
- 备份与恢复目前只是预留入口，尚未实现。
- 上传压缩只处理图片；PDF、Word 不重新编码；旧 `.doc` 格式不支持。
- 自动更新依赖 GitHub Releases；Android 8+ 更新需要系统「安装未知应用」权限；Windows 桌面版当前没有应用内原生更新桥，更新按钮会提示网页预览不支持。
- 反馈目前只有「已读/已处理/新」三态与列表/详情，不支持用户查看自己提交记录和按工单流转状态（见 `docs/roadmap.md`）。
- 服务端账号体系定位给自己人使用，不是面向公网多租户的 hardened 服务；管理员落地页、token 吊销与账号删除尚未提供。