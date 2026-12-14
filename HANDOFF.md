# HANDOFF · QuizBook

## 现在的状态

版本 `0.5.0`。网页端/安卓 WebView 已恢复“服务器账号登录”，并新增同账号多设备的同步指针：

- 每个账号私有；同一账号可在多台设备登录。
- 服务器只存每账号的 SHA-256 数据指纹、递增 seq、时间、设备名，以及每台设备上次同步到的指纹；不存记录/资料正文。
- 「我的」显示：已同步 / 本机较新 / 服务器较新 / 两端不同，并给出最近记录的时间和设备名；可立即检查、改本机名称、以本机为准。
- 登录后可将未登录时留在 `qb.local.v1` 的记录/文件元数据“复制”进当前账号；不删除本机模式数据。
- 资料默认 `private`，分类接口按账号过滤；账号 B 看不到账号 A 的资料和分类名。

不登录仍能用：启动时探测 `/auth/status`，连不上或接口不可用就落回 `qb.local.v1` 本机模式。

## 跑起来

```powershell
node server/server.js          # 8730，监听 0.0.0.0
# 打开 http://127.0.0.1:8730/
```

第一个账号直接创建（名字 + 6 位 PIN）；之后加入需要控制台打印的邀请码（`data/invite.txt`）。

## 代码位置

- `server/lib/sync.js`：指针读写、check/commit CAS、设备表（`data/sync/<uid>.json`）。
- `server/server.js`：`/api/v1/sync/state|check|commit`；`/categories` 传 user。
- `server/lib/files.js`：上传默认 `private`；`categories(dataDir, user)` 按可读权限过滤。
- `web/js/sha256.js`：纯 JS SHA-256（安卓 http 局域网不是安全上下文，不能用 `crypto.subtle`）。
- `web/js/app.js`：`isLoggedIn`、`getDevice`、`syncFingerprint`、`checkSync/commitSync`、`enterUser/enterLocal`、`syncCardHtml`、`openSyncPanel`、`importLegacyData`。
- `web/js/net.js`：HTTP 错误保留 `err.body/data`，commit 409 才能拿到 stale 的最新指针。
- `tests/sync-test.mjs`：22 条服务端断言。
- `tests/sync-ui-test.mjs`：20 条双浏览器断言，含登录、刷新保持、并入旧数据、B 设备改名/以本机为准、A 看到服务器较新、390px 无溢出。
- `tests/ui-test-local.mjs`：改为纯静态服务，专测“没有账号接口时落回本机模式”，113 条。

## 验证过的

`node tests/sync-test.mjs`、`node tests/sync-ui-test.mjs`、`node tests/ui-test-local.mjs` 全绿；截图在 `tests/sync-*.png`（已被 .gitignore 排除）。

## 还没做 / 坑

- **只比对，不搬运内容**。新设备登录同账号看到的是空库；要真正拉取记录，得另做方案 B（服务端存每账号加密快照），这次故意没做。
- 指纹覆盖 records、categories、files/trash 元数据、fileEdits/fileMarks/notes/wrong；不含 attempts、banks 和设置。
- 保存后 2.5 秒防抖检查；`syncBusy` 期间手动“立即检查”会直接返回，不会排队。
- token 是无状态 HMAC、30 天，没有单设备注销；退出登录只清本机。
- 账号数据按 `qb.v1` / `qb.v1:<uid>` 分开；安卓文件原件仍在共享的 `files/docs/`，同一设备多账号时文件本体不按账号分目录。为此登录账号后“扫描本地文件”入口已关闭，避免把别的账号的文件登记进来。
- 安卓 APK 未重新打包；打包脚本会把 `web/` 整体拷进 assets，`server.txt` 决定默认服务器地址。
- 没做邀请码页面/账号管理；邀请码只能看服务器控制台或 `data/invite.txt`。
