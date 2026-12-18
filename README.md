# QuizBook · 资料与记录

一个极简资料工具：**资料**、**做题记录**、**我的** 三个页面。默认全部保存在本机；也可以登录自己的服务器，让多个人各用各的账号，或同一账号在多台设备登录，只比对“谁更新了、是哪台设备”。

工作名 `QuizBook`，包名 `com.quizbook.local`，当前版本 `0.6.0`。

## 页面

### 资料

- **新建资料**：右下角圆形加号新建；填名称、可选分类，再放内容。
- 内容支持两种方式：
  - 上传文件：PDF、Word（`.docx`）、图片、`.txt` / `.md`；
  - 直接粘贴文本，保存成一份文本试卷。
- 资料列表显示名称、分类、日期、大小；支持搜索、分类筛选。**点一下卡片就是整屏编辑页**，查看内容、删除等次要动作收在卡片右侧的「⋮」里。
- **编辑**：资料编辑页里可以改名称、分类、备注；文本资料还能直接改正文，保存后版本号加 1。
- **编辑页**：新建和编辑都在整屏页里写（顶栏左边返回、右边“保存”），不再是一小块居中弹窗；分类和“关联资料”收成顶栏下面那一行小胶囊，点开还是居中小窗，不用滚到正文末尾去找。
- **Markdown 快捷条**：纯文本资料/记录的编辑页底部有一排“时间 / H1 / B / I / 列表”，点一下就在光标处插入对应 Markdown 标记，“时间”插入当前日期时间。
- **键盘不顶页**：输入法弹起时页面按原高度固定，只由键盘盖住下方，正文自己上下滚动；快捷条钉在键盘上沿，不会被挡。
- **分享导入**：在文件管理器、微信、QQ、飞书等 App 里把文件或文本分享到「资料与记录」，确认后复制到本机资料库；原文件不受影响。
- **分类管理**：资料页顶部可进入分类管理，分类栏末尾的“＋ 分类”可直接新建；分类可手动创建、改名、批量合并或删除，改名/删除会同步到资料和记录。

### 做题记录

- 新建记录时可以关联试卷，也可以只填分类和内容。
- 关联试卷的输入框支持按名称搜索，输入关键字后点选即可；也可以直接输入。
- 记录本身带分类，可按分类筛选，也可按内容、试卷名、分类搜索。
- 记录内容为纯文本；**点卡片直接进编辑页**，「历史 / 删除」收在卡片右侧「⋮」里。编辑页实时显示“共 N 字”，分类和关联资料在正文上方一行小胶囊里点选，底部是 Markdown 快捷条。

### 我的

- **账号**：点头像进入「账号设置」整页；未登录时可改名本机名称，或进入「登录或注册」。登录页只有左上角返回和登录/注册表单；Android 和 Windows 桌面版可填服务器地址（Windows 留空则使用本机服务）。登录后显示账号名，每个人私有，同一账号可以在多台设备登录。
- **同步状态**：显示已同步 / 本机较新 / 服务器较新 / 两端不同，以及最近一次更新的时间和设备名；可立即检查、改本机名称、以本机为准。服务器只存指纹和时间，不搬运内容。
- **并入本机数据**：登录后如果这台设备还有未登录时保存的记录/资料，会出现这一行；点开可复制到当前账号（只复制，不删除本机模式的数据）。
- **外观**：默认浅色，可切换深色；选择会保存在本机。
- **更新**：显示当前版本，手动检查更新；发现新版本后自动下载并拉起安装器。
- **安装更新权限**：Android 8 及以上需要在系统设置里允许「资料与记录」安装未知应用；没开时这里会提示并可直接跳转。
- **数据**：查看资料/记录数量；备份与恢复为预留功能。
- **局域网同步**：同一 Wi-Fi 下和另一台设备（另一台手机，或电脑上的同步服务）配对后互传记录和资料；配对、每次同步都要双方各自确认。
- **分类管理**：同一套分类的入口，可新建、改名、批量合并或删除。
- **存储位置**：只读显示资料原件和垃圾站所在的本机文件夹，以及文件数、占用大小。
- **扫描本地文件**：文件还在、库里没登记的那种（比如手动拷进来的），能扫出来重新登记成资料。
- **运行日志**：保留最近 30 天的运行记录（启动、页面切换、登录、导入、外部打开、同步、接口失败、脚本报错等），只记步骤和报错、不记资料正文；单日文件最多 1 MB，超过 1 MB 只留最新 512 KB，30 天前的自动删除，也可以一键清空。

### 关于

- 显示当前版本。
- **检查更新**：从 GitHub Releases 读取最新版本；安卓包启动时也会自动检查。
- **GitHub 下载**：直接用系统浏览器打开 `https://github.com/xf94666/test/releases/latest`。

## 数据存在哪里

- 资料原件：`Android/data/com.quizbook.local/files/docs/` 下的真文件（文件名形如 `id_资料名.pdf`），应用内预览和「用其他应用打开」都直接读它。
- 垃圾站：`Android/data/com.quizbook.local/files/docs/trash/`，删除资料时把文件挪进去，30 天后真删。
- 运行日志：应用私有目录 `files/logs/`，按天一个文件（`app-2026-12-14.log`）。
- 资料元数据、做题记录：WebView 的 `localStorage`。未登录用键 `qb.local.v1`；登录后按账号分开存，`u1` 用 `qb.v1`，其他账号用 `qb.v1:<账号ID>`；Windows 桌面版填写远端服务器时改用 `qb.v1@<编码后的服务器>:<账号ID>`，不同服务器的账号数据互相隔离。只存文件名、大小、修改时间，不存文件内容。
- 登录与同步指针：`localStorage` 里的 `qb.auth`（登录 token 和账号）、`qb.device.v1`（本机设备 ID/名称）、`qb.sync.v1:<账号ID>`（上次看到的同步状态缓存；Windows 远端模式下同样带 `@<编码后的服务器>` 前缀）。
- 服务器端：`data/quizbook.db`（SQLite：账号、密码哈希、角色、邀请码、题库、练习记录、同步指针）、`data/auth-secret`（token 签名密钥）；不含记录正文或资料文件。旧版 JSON/JSONL 数据会在启动时自动迁入，原文件保留可回滚（旧版 `data/invite.txt` 只在首次启动时搬进数据库）。
- 没保存的表单草稿：另一处 `localStorage`（键 `qb.drafts.v1`），和正式数据分开存。
- 卸载 App 或在系统设置里清除应用数据，会把资料、记录、日志一起删掉。重要资料请另存一份原文件。

## 草稿保护

新建/编辑资料、新建/编辑记录时，输入停约 1 秒就会把当前内容写成草稿；切到后台或页面被系统回收前会再补存一次。

- 有没保存的内容时点返回箭头或按安卓返回键，会先弹「还没保存」：要么「丢弃修改」（清掉草稿并退出），要么「保存修改」（直接走保存）。
- 再次打开同一个表单，会自动填回上次的内容，顶上有一条“已恢复上次没保存的内容”，点“清空”就丢弃。
- 保存成功后草稿自动删除；草稿超过 7 天会过期丢弃，单个字段最多保留 100KB 文字。
- 例外：选定但还没上传的文件对象没法存进草稿，重开时需要重新选一次文件。

## 账号与同步指针（服务器）

不登录也能用，全部留在本机。想让多个人各用各的，或同一账号在多台设备登录，就在自己的电脑/服务器上跑：

```powershell
node server/server.js        # 默认 8730，只监听 127.0.0.1
```

默认只监听本机，适合前面挂 Caddy / Nginx 反向代理（见下方「用 Caddy 统一入口」）。想让局域网里的手机直接连，显式放开：

```powershell
$env:QUIZBOOK_HOST='0.0.0.0'; node server/server.js
```

打开 `http://127.0.0.1:8730/`（或反代后的地址）默认就是本机模式，不会强制注册；要同步时在「我的 → 头像 → 账号设置 → 登录或注册」里先填服务器地址（IP:端口），点「注册」创建账号（账号 3–20 位、字母开头，密码至少 8 位并同时含字母和数字）。**注册默认要邀请码，第一个账号也一样**，邀请码在服务器控制台启动时打印。打开这个页面不会自动连服务器，点了登录/注册才连。

### 没有域名：Tailscale Serve 给一个受信任 HTTPS

不需要买域名、不需要公网 IP、不用开路由器端口，Tailscale 的 Serve 会用 `*.ts.net` 给你发一张受信任证书。Tailscale 只装在操作系统上，**不用往每个 App 里塞 SDK**。

1. 服务器电脑和手机/平板都装 Tailscale，登录同一个 tailnet。
2. 管理后台 → DNS：开启 **MagicDNS** 和 **HTTPS Certificates**（个人免费计划够用；机器名会出现在 Certificate Transparency 公开日志，别用敏感名字）。
3. 服务器上只让 Node 监听回环，再交给 Serve：

```powershell
$env:QUIZBOOK_HOST = "127.0.0.1"
node server/server.js

# 另开管理员终端
tailscale serve --bg 8730
tailscale serve status
```

4. 用输出里的 `https://<机器名>.<tailnet>.ts.net` 打开；App 里在「我的 → 账号与云同步」的服务器地址填同一个地址（443，不带 `:8730`），或在打包时把地址写进 `android/assets/server.txt`。
5. **Funnel 保持关闭**，Serve 只在 tailnet 内；`tailscale serve reset` 可取消。

网络要求：需要能出站访问 Tailscale（优先 UDP 41641，封了会走 TCP 443 的 DERP 中继，慢一些）；完全断外网的局域网不可靠，这时改用私有 CA 或 HTTP + 应用层加密。Tailscale 数据面本身是 WireGuard 端到端加密，Serve 额外提供浏览器信任的 TLS 和正常 Web API 环境。

### 有公网 IP：自签证书 + App 内置证书固定

不用域名、也不用 CA。生成一张自签证书，**App 只信任这一张**（证书固定），传输同样走标准 TLS；手机浏览器直接打开会提示“不安全”，但 App 内正常。

```powershell
# 换成你的公网 IP；默认有效期 10 年
pwsh -NoProfile -File tools\make-cert.ps1 -Ip 203.0.113.10
```

产物：
- `server/certs/server-cert.pem` 和 `server-key.pem`：Node 启动时自动识别并改走 https（私钥不要提交，已在 `.gitignore` 里）。
- `android/server-cert.cer`：打包时进 `assets/`，App 里只信这张证书；Windows 桌面版构建时也会复制到安装目录 `server-cert.cer`，连接使用该自签证书的远端服务器时同样固定这张证书（校验失败会拒绝连接）。

然后在路由器把 8730 端口映射到这台机器，并用 `$env:QUIZBOOK_HOST='0.0.0.0'` 启动（或交给 Caddy 反代），App 的服务器地址填 `https://<公网IP>:8730`。

注意：
- 证书固定会跳过主机名校验，公网 IP 变了只需改 App 里的地址，不用重签证书。
- 只有本 App 认这张证书；想让浏览器也认，得装一次根证书，或直接用上面的 Tailscale。
- 私钥泄露等于证书作废：删掉 `server/certs/` 重新生成并重打包 APK。
- 密码至少 8 位并同时含字母和数字（服务端强制）；登录限流（10 次锁 10 分钟）继续生效。

### 用 Caddy 统一入口（可选）

同一台机器上还有别的服务时，只对外暴露 443，用路径区分：

```powershell
# 1) 启动 QuizBook（默认就只监听 127.0.0.1）
node server/server.js

# 2) 另开一个窗口启动 Caddy（单文件 exe，无需安装）
caddy run --config deploy/Caddyfile --adapter caddyfile
```

[deploy/Caddyfile](deploy/Caddyfile) 已经写好：`/quizbook/*` 去掉前缀转发到 `127.0.0.1:8730`，证书复用 `server/certs/` 里的自签证书。App 的服务器地址改成 `https://<公网IP>/quizbook` 即可；要并行跑别的服务，照注释里的 `handle /other/*` 再加一段。

- 每个账号私有一份：账号 A 的记录、分类、资料不会出现在账号 B 里。
- 同一账号可以在多台设备登录；每台设备第一次登录后自动生成一个设备 ID，可在「我的 → 本机名称」里改成“客厅平板”这种好认的名字。
- 服务器只存“这个账号当前的数据指纹（SHA-256）、版本号、时间、设备名”，**不存记录正文，也不存资料文件**；对应 `data/quizbook.db` 里的 `sync_state` 与 `sync_devices` 两张表。
- “我的 → 同步状态”显示：已同步 / 本机较新 / 服务器较新 / 两端不同，并给出最近一次更新的设备和时间。
- 保存后会自动比对；如果只有这台设备改过，会自动把指纹和时间记到服务器。另一台设备打开时会看到“服务器较新”，并提示是哪台设备、什么时候。
- 如果两台设备都改过，显示“两端不同”；点“以本机为准”只改服务器上的指针，**不会覆盖、删除或搬运另一台设备的记录**。
- 登录后可以把升级前未登录的本机数据复制到当前账号；只复制，不删除本机模式里的原数据。

安全边界：这套账号只适合自己人使用；只在局域网或 HTTPS 后面暴露。公网暴露前请加 HTTPS，并限制访问来源。

HTTP 侧已做的收紧：登录失败按 IP + 账号各自限流，连续错 10 次锁 10 分钟；JSON 接口只认 `Authorization` 头；不再放通配 CORS；响应带 `nosniff`、`X-Frame-Options: DENY`、`Referrer-Policy: no-referrer` 和 HSTS。服务默认只监听 `127.0.0.1`，只服务 Tailscale/Caddy 这类本机反向代理，局域网直连也进不来（要直连时显式设 `QUIZBOOK_HOST=0.0.0.0`）。

### 管理员与邀请码开关

`users.role` 有两种：`admin` 和 `member`。**注册一律是普通成员，第一个账号也一样，没有任何自动提权**。新装或升级上来的库在还没有管理员时，先用命令行设一个（服务器启动时也会打印这句提示）：

```powershell
node tools/admin.mjs role 你的账号 admin           # 设完刷新网页，「我的」里就有「管理」了
node tools/admin.mjs create-admin admin 12345678  # 或直接建一个管理员（初始密码，首次登录强制改密）
```

初始密码账号（`users.must_change_password = 1`）登录后只能访问 `/auth/me`、`/auth/change-password`、`/auth/change-name`，其余接口返回 403 `code: must_change_password`；网页会上一个改完才能进的强制改密页。

所有登录用户都可以改自己的密码和账号名：

- `POST /api/v1/auth/change-password` `{ oldPassword, newPassword }`（新密码 8–64 位，必须同时含字母和数字）
- `POST /api/v1/auth/change-name` `{ name, password }`（要输当前密码确认；改名后旧账号名立刻不能登录）

网页入口在「我的 → 修改账号 / 修改密码」。

「我的 → 头像 → 账号设置 → 切换账号」会打开独立整页：本机登录过的账号都会自动保存登录态，点一下即可免密切换；「添加或注册新账号」进入登录/注册页，页面右侧「管理」可以移除保存的账号。点击「退出登录」会移除当前账号在这台设备上保存的凭据并回到本机模式，下次需要重新输入密码。切换只改变登录账号，不迁移资料。

有了管理员之后就在网页上操作：打开「我的 → 管理」，会切到一页独立的整页管理页（不是弹窗，顶部或底部点“返回我的”回来），里面能看到所有账号、改角色、看和换群组邀请码、开关“注册要不要填邀请码”。改完立刻生效，不用重启服务，被提权的人刷新页面就多出这个入口。

几条边界：

- 普通成员调管理接口一律 403，入口也看不到。
- 不能改自己的角色，免得最后一个管理员把自己关在门外；真要救回来用命令行。
- 邀请码只能 4–32 位字母或数字，存的时候统一转大写。

命令行是同样的事的**后门**（管理面板进不去时用，直连 SQLite）：

```powershell
node tools/admin.mjs status                  # 看账号、角色、邀请码状态
node tools/admin.mjs role 你的账号 admin           # 设成管理员
node tools/admin.mjs create-admin admin 12345678  # 新建初始密码管理员（首次登录必须改密）
node tools/admin.mjs invite-required off     # 关掉邀请码，之后注册不用填
node tools/admin.mjs invite-code ABC123      # 换一个邀请码
```

要连别的数据目录时加 `--data <目录>`，或设 `QUIZBOOK_DATA`。

## 局域网同步

两台设备连同一个 Wi-Fi（同一局域网），不经过互联网，直接点对点传记录和资料。

1. 两边都打开「我的 → 局域网同步」。这一页只有两块：**本机**（允许被发现开关、配对码、本机地址、对外名称）和 **附近设备**。进页面会自动打开「允许被发现」，本机地址会显示成 `192.168.1.10:8787` 这样。
2. 在「附近设备」点右上「搜索」，同一 Wi-Fi 下开着这台设备的手机/电脑会列出来（UDP 8738 广播，应答里只有名字、账户名和端口，不带配对码）。搜不到就点最下面「手动输入地址」，抄对方的本机地址进去。
3. 点某台设备，进入「连接到「设备名」」面板：
   - 选发送方式：「从它接收」（把对方的数据拿到本机）或「发送给它」（把这台的数据送过去）；
   - 没配过对的，再选用哪种连接方式：**用配对码**（填对方屏幕上的 6 位数字）或 **不用码，对方确认**（对方在自己设备上点「接受」才连得上）。
4. 点「下一步」：没配对就先配对（等对方点「接受」），配好直接进内容页：
   - 选方向：「从对方拉取」或「推给对方」；
   - 选内容：做题记录、分类、资料文件（文件可以只勾其中几份）；
   - 底部有预览：共多少条记录、多少份资料，以及前 3 条的大致内容；
   - 点「开始同步」后，**对方设备上会出现“等待你确认的同步”卡片**（同样显示条数和内容摘要），它点「接受」才开始真正传输；点拒绝则本次作废，发起方会收到“对方拒绝了”。
5. 传完会显示“已从 X 拉取 N 条记录、M 份资料”（或“已向 X 推送…”）。记录按 id 合并（同一条以新内容覆盖），资料落进本机资料库，重名会加“（来自 X）”。
6. 搜索、连接和传输都在后台进行；对方无响应会超时并显示原因，不会卡住页面。离开当前页或重新选设备会立即取消还在等待的配对/同步。

安全与边界：

- 配对码只用于第一次配对；配对成功后双方各存一把 32 位密钥，之后的请求都要带这把密钥。
- 配对码只显示在本机屏幕上，`/qb/info` 这类对外接口不再返回它，同一局域网里的设备问不出配对码。
- 没配对的设备连上来只能看到设备名；想配对要么输对屏幕上的码，要么本机的人亲手点「接受」，本机没人点就配不上，也拿不到任何内容。
- 单文件上限 8MB；超过的不在局域网同步范围内（会提示）。同网段可以自动发现（UDP 8738，只回名字/账户名/端口），也可以手填 IP。局域网配对/同步的失败原因会写入运行日志，随问题反馈一并上传（不含资料内容）。
- 明文 HTTP 仅限局域网内使用，不要在公网暴露端口。

### 电脑端（当另一台设备用）

```powershell
node tools/lan-host.mjs          # 默认 8787，可传端口号
```

- 浏览器打开 `http://127.0.0.1:8787/` 就是电脑上的 QuizBook 页面，用法和平板一样；
- 记录、分类、上传的资料会镜像到 `%USERPROFILE%\.quizbook-sync\`，平板来拉时从这里取；
- 平板推过来的记录/资料写进同一目录，电脑页面会提示“电脑端收到了新数据”，点「载入到这个页面」即可看到；
- 关掉这个进程就等于关掉电脑端的同步服务。
- 端口被占用时会报错，换端口：`node tools/lan-host.mjs 8790`。

## 目录

```
web/               无框架前端：index.html / css / js
android/           WebView 壳：MainActivity、LanServer、Manifest、build.ps1、version.txt、dist/quizbook.apk
tools/             lan-host.mjs：电脑端局域网同步服务（顺带托管 web/ 页面）；admin.mjs：改角色、开关邀请码；preview-mobile.mjs：本机手机预览
tests/             ui-test-local.mjs（本机回归）、sync-test.mjs（账号/指针/私有资料）、sync-ui-test.mjs（双浏览器同账号）、admin-test.mjs / admin-ui-test.mjs（管理员权限、角色、邀请码与面板）、security-test.mjs（回环、安全头、URL token、账号锁定）、lan-test.mjs / lan-ui-test.mjs（局域网）
server/            账号、同步指针与文件接口；node server/server.js
data/              服务端运行数据（SQLite 数据库、密钥、邀请码、旧版 JSON），已被 .gitignore 排除
```

## 本机手机预览

改网页界面或弹窗时，不必每次都装 APK 到手机。直接在本机打开手机视口：

```powershell
node tools/preview-mobile.mjs
```

- 自动启动本机服务（默认端口 `8731`，被占用自动往后找）并打开 Chrome/Edge 独立窗口，视口 `390×844`、DPR 3、启用触控；关闭预览窗口或按 `Ctrl+C` 即停止服务。
- 预览数据在 `.local/preview-data`，浏览器配置在 `.local/preview-browser-profile`，不会读写正式 `data/`；首次注册邀请码默认 `PREVIEW`（可用环境变量 `QUIZBOOK_INVITE` 覆盖）。
- 常用参数：`--width 390 --height 844 --scale 3`、`--port 8731`、`--data <目录>`、`--fresh`（临时干净状态，退出后清理）、`--browser <Chrome/Edge 路径>`、`--no-open`（只启动服务并打印地址）。
- 自检：`node tools/preview-mobile.mjs --check`（无窗口，检查本机服务、页面加载、手机视口、触控和界面切换）。

局限：浏览器预览覆盖网页界面与弹窗交互，不包含 `window.Native` 原生桥接（版本号、原生服务器配置、文件选择/保存、APK 安装更新等）；这些仍用 Android 模拟器 `qb33`（`$env:ANDROID_HOME\emulator\emulator.exe -avd qb33`，`adb install -r android\dist\quizbook.apk`）或真机验证。

## 本机手机预览

改网页界面或弹窗时，不必每次都装 APK 到手机。直接在本机打开手机视口：

```powershell
node tools/preview-mobile.mjs
```

- 自动启动本机服务（默认端口 `8731`，被占用自动往后找）并打开 Chrome/Edge 独立窗口，视口 `390×844`、DPR 3、启用触控；关闭预览窗口或按 `Ctrl+C` 即停止服务。
- 预览数据在 `.local/preview-data`，浏览器配置在 `.local/preview-browser-profile`，不会读写正式 `data/`；首次注册邀请码默认 `PREVIEW`（可用环境变量 `QUIZBOOK_INVITE` 覆盖）。
- 常用参数：`--width 390 --height 844 --scale 3`、`--port 8731`、`--data <目录>`、`--fresh`（临时干净状态，退出后清理）、`--browser <Chrome/Edge 路径>`、`--no-open`（只启动服务并打印地址）。
- 自检：`node tools/preview-mobile.mjs --check`（无窗口，检查本机服务、页面加载、手机视口、触控和界面切换）。

局限：浏览器预览覆盖网页界面与弹窗交互，不包含 `window.Native` 原生桥接（版本号、原生服务器配置、文件选择/保存、APK 安装更新等）；这些仍用 Android 模拟器 `qb33`（`$env:ANDROID_HOME\emulator\emulator.exe -avd qb33`，`adb install -r android\dist\quizbook.apk`）或真机验证。

## 安卓打包

```powershell
$env:JAVA_HOME='D:\Download\jdk\jdk17'
$env:ANDROID_HOME='D:\Code\Develop\AndroidSdk'
android\build.ps1
# 或构建后直接安装
android\build.ps1 -Install -Serial 6b12428
```

产物：`android\dist\quizbook.apk`。

## 更新

App 读 `https://api.github.com/repos/xf94666/test/releases/latest`，取 tag 作为版本号，下载 release 里的 `.apk`。发版时：

1. 修改 `android\version.txt`（例如 `0.2.6`）；
2. 构建 APK；
3. 在 GitHub 建一个 release，tag 用 `v0.2.6`，上传 APK 作为 asset。

没有 release 或没有 `.apk` asset 时，检查更新只会提示“还没有发布版本”。

Android 8 及以上，第一次更新前需要在「我的 → 安装更新权限」里允许安装未知应用，否则系统会拦下安装器。小米/红米在安装时还可能依次提示「未查询到 ICP 备案」和「未经安全检测」，按提示点继续并勾选“已了解”即可，这是系统侧载确认，App 不能跳过。

Windows 桌面版也走 GitHub Releases 做应用内更新：启动后自动检查（可在「我的 → 版本与更新」手动检查），读取最新 release 的 tag，并选择名称含 Windows 的 `.zip` 资产（优先 `QuizBook-Windows.zip`，现有 `QuizBook-0.5.4-Windows.zip` 也兼容）。点击「立即更新」后由本地服务下载到 `%LOCALAPPDATA%\QuizBook\updates`，校验文件大小和 GitHub 提供的 SHA-256 digest，再调用 `tools/apply-update.ps1` 关闭旧本地服务与专用浏览器窗口、解压覆盖安装目录并重新启动。更新不会动 `%LOCALAPPDATA%\QuizBook\data` 和 `browser-profile`，资料与登录配置都会保留。桌面更新接口只在 `QUIZBOOK_DESKTOP=1` 的本机回环服务中启用，不需要登录。

## 分支与提交

- 功能改动从 `main` 切 `feature/*` 或 `fix/*` 短分支，不基于未合并分支；一次只做一个目标，不碰无关文件。
- 功能分支不升版本号；版本号只在正式发版时统一修改，并同步更新 `android/version.txt`、APK、tag 和 GitHub Release。
- 不直接 push `main`；只有明确说“合并 / merge”并指向具体 PR 时才合并，不自动合并或强改已共享历史。
- 提交前检查暂存文件，不提交密钥 / 证书 / keystore、`.env`、token / 密码 / Cookie、真实公网或内网 IP、生产数据 / 日志 / 截图 / 构建产物。

## 已知限制

- 资料和记录默认只在本机；同一账号多设备只同步“指纹/时间/设备名”，不搬运内容。要搬内容仍用「我的 → 局域网同步」，两台设备必须同网段。
- 服务器只保存账号和同步指针；换一台新设备登录同一账号，看到的是空资料库，不是另一台设备的记录。
- 上传压缩只处理图片；PDF / Word 不重新编码。
- `.doc` 旧格式不支持，请先另存为 `.docx` 或 PDF。
- 自动更新依赖 GitHub Releases；国内网络打不开 GitHub 时需要自备网络条件。

## 问题反馈、反馈 CLI 与 Windows 版

- 普通用户在「我的 → 问题反馈」提交问题后，可查看自己的提交记录、处理状态（待受理 / 处理中 / 已完成）、管理员记录的修改项以及处理总结（原因分析 / 修改内容 / 验证情况 / 修复版本）；提交时自动附带最近 7 天运行日志（最多 512 KB）、当前页面和环境信息（日志会隐藏 token/密码，不含资料正文）。服务端存在 SQLite `feedback`、`feedback_updates` 表，同时把每条反馈的日志包写到数据目录 `feedback/<id>.json`。
- 管理员在「我的 → 管理」的「用户反馈」里查看列表、详情和运行日志，可开始处理、记录修改项、按原因分析/修改内容/验证情况/修复版本填写处理总结并标记完成；可按状态筛选或按关键词搜索历史工单。接口：`POST/GET /api/v1/feedback`、`GET /api/v1/feedback/:id`、`GET /api/v1/admin/feedback`（支持 `status`、`q`、`category` 查询参数）、`GET /api/v1/admin/feedback/history`（默认只返回已完成工单，支持 `q` 检索原因/修改内容等）、`GET /api/v1/admin/feedback/:id`、`POST /api/v1/admin/feedback/:id/status`（完成时需带原因和修改内容）、`POST /api/v1/admin/feedback/:id/updates`（成员只能看自己的记录，管理接口非管理员返回 403）。
- 反馈 CLI 在 `tools/feedback.mjs`，必须联网访问服务器，不读取本机数据库。登录 token 独立保存在 `%APPDATA%\QuizBook\cli.json`（Windows）或 `~/.config/quizbook/cli.json`。装好后命令是 `quizbook-feedback`：

```text
quizbook-feedback login <管理员账号> [密码] --server https://你的地址/quizbook
quizbook-feedback list [--json]
quizbook-feedback show <反馈ID>
quizbook-feedback status <反馈ID> new|processing|done
quizbook-feedback resolve <反馈ID> --root-cause <原因> --fix <修改内容> [--verification <验证>] [--version <版本>]
quizbook-feedback history [关键词]
quizbook-feedback search <关键词>
quizbook-feedback pull --out feedback-inbox
quizbook-feedback logout
```

- Windows 桌面版用系统 Edge/Chrome 的 `--app` 模式打开，内置 Node 22 启动本地服务（端口 18733，数据目录 `%LOCALAPPDATA%\QuizBook\data`），独立浏览器配置目录 `%LOCALAPPDATA%\QuizBook\browser-profile`，登录态与 CLI 分开保存。构建安装脚本：`pwsh -File windows/build-install.ps1`，安装到 `%LOCALAPPDATA%\Programs\QuizBook`，压缩包输出 `dist/QuizBook-Windows.zip`。构建时会写入 `version.txt` 并打包 `tools/apply-update.ps1`，支持应用内从 GitHub Releases 检查、下载并覆盖更新；发版时将 Windows zip 上传到对应 Release 即可（CLI 不发布）。
- Windows 桌面版「账号设置 → 登录或注册」可填远端服务器地址：本机服务只监听 `127.0.0.1`，把 `/api/v1/*` 转发到保存的远端地址并持久化到数据目录 `desktop-server.json`；留空则使用本机服务。远端为 HTTPS 自签证书时必须内置 `server-cert.cer` 才会信任，普通公网证书正常校验。桌面端远程账号数据按服务器隔离存储；界面测试：`node tests/desktop-remote-test.mjs`。
- 测试：`node tests/desktop-update-test.mjs`、`node tests/feedback-test.mjs`、`node tests/feedback-cli-test.mjs`、`node tests/feedback-ui-test.mjs`。
