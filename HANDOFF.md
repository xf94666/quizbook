# HANDOFF · QuizBook

## 现在的状态

版本 `0.5.2`。账号改为可选：启动直接进本机模式，不再强制注册/登录；网页端/安卓 WebView 仍支持“服务器账号登录”，并保留同账号多设备的同步指针：

- 每个账号私有；同一账号可在多台设备登录。
- 服务器只存每账号的 SHA-256 数据指纹、递增 seq、时间、设备名，以及每台设备上次同步到的指纹；不存记录/资料正文。
- 「我的」显示：已同步 / 本机较新 / 服务器较新 / 两端不同，并给出最近更新的时间和设备名；可立即检查、改本机名称、以本机为准。
- 登录后可将未登录时留在 `qb.local.v1` 的记录/文件元数据“复制”进当前账号；不删除本机模式数据。
- 资料默认 `private`，分类接口按账号过滤；账号 B 看不到账号 A 的资料和分类名。

HTTP 侧已加固：登录失败按 IP + 账号各限流、账号连错 10 次锁 10 分钟；JSON API 不再接受 `?token=`（只有 raw/marked 文件流可以）；去通配 CORS；响应带 nosniff / DENY / no-referrer / HSTS；可用 `QUIZBOOK_HOST` 只绑回环。

不登录也能用：启动直接进 `qb.local.v1` 本机模式，不再弹注册/登录；账号是「我的 → 账号与云同步」里的可选入口，登录页也能随时退回本机。

## 跑起来

```powershell
$env:QUIZBOOK_HOST = "127.0.0.1"   # 只给本机反向代理/Tailscale 用；局域网直连填 0.0.0.0
node server/server.js              # 默认端口 8730
```

首个账号直接创建（名字 + 6 位 PIN）；之后加入需要控制台打印的邀请码（`data/invite.txt`）。

没有域名就用 Tailscale Serve 发受信任 HTTPS：`tailscale serve --bg 8730`，得到 `https://<机器名>.<tailnet>.ts.net`。Tailscale 只装操作系统，不嵌入 App；手机等客户端要在线同一 tailnet。Serve 只在 tailnet 内，Funnel 保持关闭。

## 远端测试实例

- 已用用户提供的部署密钥装到一台阿里云 Linux 3 测试机；项目在 `/opt/quizbook-test`，systemd 服务 `quizbook-test`，非 root 用户 `quizbook`。
- **只监听 `127.0.0.1:18730`**，不占公网端口，也不碰现有 8899/8788 的 Node 服务；数据 `/opt/quizbook-test/data`。
- 从本机访问需 SSH 隧道：`ssh -i <本地部署密钥> -N -L 18730:127.0.0.1:18730 root@<测试机>`，然后开 `http://127.0.0.1:18730/`。
- 测试数据已清空，打开是“创建第一个账号”。远端 Node 复用 `/opt/daily-plan/runtime/node/bin/node`（v22.11）；换生产机建议装独立 Node。
- 具体主机/IP、密钥路径不写进仓库；只在用户现场资料里。

## 代码位置

- `server/server.js`：账号/同步/文件路由；`HOST` 回环开关、账号锁定、URL token 限制、安全头。
- `server/lib/sync.js`：指针读写、check/commit CAS、设备表（`data/sync/<uid>.json`）。
- `server/lib/files.js`：上传默认 `private`；`categories(dataDir, user)` 按可读权限过滤。
- `web/js/sha256.js`：纯 JS SHA-256（桌面 `http://局域网IP` 不是安全上下文；安卓 `https://app.local/` 预计可用 WebCrypto）。
- `web/js/app.js`：`isLoggedIn`、`getDevice`、`syncFingerprint`、`checkSync/commitSync`、`enterUser/enterLocal`、`syncCardHtml`、`openSyncPanel`、`importLegacyData`。
- `web/js/net.js`：HTTP 错误保留 `err.body/data`，commit 409 才能拿到 stale 的最新指针。

## 验证过的

- `node tests/security-test.mjs`：11/11（回环、安全头、URL token 限制、账号锁定）
- `node tests/sync-test.mjs`：22/22
- `node tests/sync-ui-test.mjs`：20/20（双浏览器、登录、刷新保持、并旧数据、以本机为准、390px）
- `node tests/ui-test-local.mjs`：113/113（无账号接口时落回本机）
- 远端冒烟：注册/me/check/commit 通过，页面 200；截图 `tests/remote-login.png`。

## 下一阶段 / 坑

- **只比对，不搬运内容**。新设备登录同账号看到的是空库；要真正拉取记录，得做服务端加密快照（设计见 `docs/端到端加密设计.md`，未实现）。
- 远端 Tailscale 未装；本机 Tailscale 处于 logged out / 控制面超时，Serve 尚未启用。要手机直连，先解决 Tailscale 登录，再在测试机装 Tailscale 并 `serve --bg 18730`。
- token 仍是无状态 HMAC、30 天，没有单设备注销；账号锁定只存在内存，重启服务会清空。
- 安卓 APK 未重新打包；打包脚本会把 `web/` 拷进 assets，`server.txt` 决定默认地址。
- 同一设备多账号时文件原件仍在共享 `files/docs/`，登录账号后“扫描本地文件”已关闭。
