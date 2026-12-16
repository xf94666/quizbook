# HANDOFF · QuizBook

## 现在的状态

版本 `0.5.3`。账号改为可选：启动直接进本机模式，不再强制注册/登录；网页端/安卓 WebView 仍支持“服务器账号登录”，并保留同账号多设备的同步指针：

- 每个账号私有；同一账号可在多台设备登录。
- 服务器只存每账号的 SHA-256 数据指纹、递增 seq、时间、设备名，以及每台设备上次同步到的指纹；不存记录/资料正文。
- 「我的」显示：已同步 / 本机较新 / 服务器较新 / 两端不同，并给出最近更新的时间和设备名；可立即检查、改本机名称、以本机为准。
- 登录后可将未登录时留在 `qb.local.v1` 的记录/文件元数据“复制”进当前账号；不删除本机模式数据。
- 资料默认 `private`，分类接口按账号过滤；账号 B 看不到账号 A 的资料和分类名。

管理员这套刚做成真的权限（0.5.3 之后的工作区改动，未发版）：注册一律是 `member`，**不对第一个账号特殊处理**，也没有任何自动提权。新库或老库里还没有管理员时，先用 `node tools/admin.mjs role <账号> admin` 提升一个（启动日志会提示）；也可以 `node tools/admin.mjs create-admin <账号> <初始密码>` 建一个初始密码管理员（`must_change_password=1`，首次登录只能访问 `/auth/me`、`/auth/change-password`、`/auth/change-name`，网页停在强制改密页）。工作区 `data/quizbook.db` 里已建好 `admin`（初始密码 `12345678`，待改密）。所有登录用户都能在「我的 → 修改账号 / 修改密码」改自己的账号名（需当前密码确认）和密码。之后管理员在「我的 → 管理」进入管理整页（不是弹窗，顶部和底部都有“返回我的”，底部标签仍停在「我的」），里面看账号列表、改角色、看/换群组邀请码、开关“注册要不要填邀请码”。成员看不到入口，直接调 `/api/v1/admin/*` 一律 403。改动立即生效（每次请求都现查 `users.role`，不用重新登录）。不能改自己的角色，至少留一个管理员；`tools/admin.mjs` 保留为直连数据库的后门。

HTTP 侧已加固：登录失败按 IP + 账号各限流、账号连错 10 次锁 10 分钟；JSON API 不再接受 `?token=`（只有 raw/marked 文件流可以）；去通配 CORS；响应带 nosniff / DENY / no-referrer / HSTS；可用 `QUIZBOOK_HOST` 只绑回环。

不登录也能用：启动直接进 `qb.local.v1` 本机模式，不再弹注册/登录；账号是「我的 → 账号与云同步」里的可选入口，登录页也能随时退回本机。

## 跑起来

```powershell
$env:QUIZBOOK_HOST = "127.0.0.1"   # 只给本机反向代理/Tailscale 用；局域网直连填 0.0.0.0
node server/server.js              # 默认端口 8730
```

首个账号直接创建（账号 + 密码；账号 3–20 位、字母开头，密码至少 8 位且同时含字母和数字）；之后加入需要控制台打印的邀请码（`data/invite.txt`）。旧版 6 位 PIN 账号仍可登录。

没有域名就用 Tailscale Serve 发受信任 HTTPS：`tailscale serve --bg 8730`，得到 `https://<机器名>.<tailnet>.ts.net`。Tailscale 只装操作系统，不嵌入 App；手机等客户端要在线同一 tailnet。Serve 只在 tailnet 内，Funnel 保持关闭。

## 远端测试实例

- 已用用户提供的部署密钥装到一台阿里云 Linux 3 测试机；项目在 `/opt/quizbook-test`，systemd 服务 `quizbook-test`，非 root 用户 `quizbook`。
- **只监听 `127.0.0.1:18730`**，不占公网端口，也不碰现有 8899/8788 的 Node 服务；数据 `/opt/quizbook-test/data`。
- 从本机访问需 SSH 隧道：`ssh -i <本地部署密钥> -N -L 18730:127.0.0.1:18730 root@<测试机>`，然后开 `http://127.0.0.1:18730/`。
- 测试数据已清空，打开是“创建第一个账号”。远端 Node 复用 `/opt/daily-plan/runtime/node/bin/node`（v22.11）；换生产机建议装独立 Node。
- 具体主机/IP、密钥路径不写进仓库；只在用户现场资料里。

## 代码位置

- `server/server.js`：账号/同步/题库/记录路由；`HOST` 回环开关、账号锁定、安全头。
- `server/lib/db.js`：SQLite 打开、建表与事务（`data/quizbook.db`，Node 内置 `node:sqlite`）。
- `server/lib/migrate.js`：启动时把旧版 JSON/JSONL 一次性迁进 SQLite，旧文件保留可回滚。
- `server/lib/sync.js`：指针读写、check/commit CAS、设备表（SQLite：`sync_state` / `sync_devices`）。
- `server/lib/auth.js`：账号密码规则、scrypt 哈希、HMAC token；旧 6 位 PIN 账号仍可登录。第一个账号注册时写 `role='admin'`。
- `server/lib/admin.js`：管理员视图与写操作（账号列表、改角色、邀请码）；入口 `GET /api/v1/admin/state`、`POST /api/v1/admin/role`、`POST /api/v1/admin/invite`，非 admin 全部 403。
- `tools/admin.mjs`：同样的操作用 CLI 直连 SQLite（后门，网页进不去时用）。
- `web/js/sha256.js`：纯 JS SHA-256（桌面 `http://局域网IP` 不是安全上下文；安卓 `https://app.local/` 预计可用 WebCrypto）。
- `web/js/app.js`：`isLoggedIn`、`getDevice`、`syncFingerprint`、`checkSync/commitSync`、`enterUser/enterLocal`、`syncCardHtml`、`openSyncPanel`、`importLegacyData`；管理面板是 `isAdminUser`、`adminEntryHtml`、`renderAdminPanel`、`openAdminPanel`、`refreshAdminPanel`、`adminSetRole`、`adminSetInviteRequired`、`adminNewInviteCode`、`adminCopyInvite`，动作名以 `admin-` 开头。
- `web/js/net.js`：HTTP 错误保留 `err.body/data`，commit 409 才能拿到 stale 的最新指针。

## 验证过的

- `node tests/security-test.mjs`：8/8（回环、安全头、URL token 限制、账号锁定）
- `node tests/sync-test.mjs`：25/25
- `node tests/sync-ui-test.mjs`：24/24（双浏览器、登录、刷新保持、并旧数据、以本机为准、390px）
- `node tests/admin-test.mjs`：44/44（注册一律 member、未提升前 403、CLI 提升后可用、成员 403、提权/降级即时生效、不能改自己、邀请码开关与格式、CLI 后门）
- `node tests/admin-ui-test.mjs`：26/26（注册是成员、CLI 提升后管理员看到入口、成员看不到、管理整页而非弹窗、返回我的、整页改角色与邀请码、降级后入口消失、390px 与深色）
- `node tests/account-password-test.mjs`：28/28（create-admin、初始密码登录必须改密、改密前业务接口 403、改密码/改账号名与各种拒绝分支）
- `node tests/account-ui-test.mjs`：15/15（强制改密页、改密后进入、我的页修改密码与修改账号）
- `node tests/ui-test-local.mjs`：118/118（无账号接口时落回本机）
- 远端冒烟：注册/me/check/commit 通过，页面 200；截图 `tests/remote-login.png`。

管理员面板截图：`tests/admin-panel.png`（桌面）、`tests/admin-panel-mobile.png`（390px）、`tests/admin-panel-dark.png`（深色）、`tests/admin-panel-member.png`（成员提权后看到的同一面板）。

## 下一阶段 / 坑

- **只比对，不搬运内容**。新设备登录同账号看到的是空库；要真正拉取记录，得做服务端加密快照（设计见 `docs/端到端加密设计.md`，未实现）。
- 远端 Tailscale 未装；本机 Tailscale 处于 logged out / 控制面超时，Serve 尚未启用。要手机直连，先解决 Tailscale 登录，再在测试机装 Tailscale 并 `serve --bg 18730`。
- token 仍是无状态 HMAC、30 天，没有单设备注销；账号锁定只存在内存，重启服务会清空。
- 管理员只有“能改角色和邀请码”这一层权限：还不能删账号、重置密码、看别人的题库/记录，也没有操作日志。管理员被降级后旧 token 仍然有效，只是下一次请求就会按 member 处理（权限是现查数据库的）。
- 安卓 APK 未重新打包；打包脚本会把 `web/` 拷进 assets，`server.txt` 决定默认地址。
- 同一设备多账号时文件原件仍在共享 `files/docs/`，登录账号后“扫描本地文件”已关闭。
- 问题反馈已上线并部署到远端：schema v4 新增 `feedback` 表；数据目录每条反馈另存 `feedback/<id>.json`；管理员整页「用户反馈」可看详情并标记已读/已处理；`tools/feedback.mjs`（命令 `quizbook-feedback`）已安装到 `%LOCALAPPDATA%\Programs\QuizBook\bin` 并加入用户 PATH，登录状态独立保存于 `%APPDATA%\QuizBook\cli.json`；Windows 桌面版安装到 `%LOCALAPPDATA%\Programs\QuizBook\app`，包为 `dist/QuizBook-Windows.zip`。
- 新增测试：`tests/feedback-test.mjs`（15/15）、`tests/feedback-cli-test.mjs`（10/10）、`tests/feedback-ui-test.mjs`（13/13）；`tests/ui-test-local.mjs` 120/120、`tests/admin-ui-test.mjs` 26/26。
- 0.5.4 发布准备：版本号已升到 `0.5.4`（`android/version.txt`、`web/js/app.js`），`android/server.txt` 改为占位 `http://127.0.0.1:8730`，不在仓库/APK 内置公网地址；回归测试通过（feedback 15/15、cli 10/10、ui 13/13、admin 44/44、admin-ui 26/26、account 28/28、account-ui 15/15、security 8/8、ui-local 120/120）；安卓 APK 已在真机安装并成功登录远端 `admin` 账号（手动填服务器地址）；Windows 安装包已重新构建，且打包脚本已排除 `server/certs`。
