# 拾笺多设备同步方案调研

日期：2026-12-29  
范围：只做方案调研，不修改代码。  
默认条件：笔记/资料总量约 20MB，大多数单篇小于 1MB；通常在手机和 Windows 电脑之间使用；多数时候不会同时修改同一篇；希望免费或极低成本，优先不依赖自建服务器。

## 一、先说结论

1. **Wi-Fi Direct 在你这个场景里不建议做。** Android 和 Android 之间可以直连，但 Android 与 Windows 之间没有可靠、通用的原生 Wi-Fi Direct 互通，iPhone 又不开放 Wi-Fi Direct。为了跨 Windows 和手机，直接用「同一 Wi-Fi / 手机热点 + 局域网点对点传输」更简单。
2. **你现在 App 里的「附近设备」已经不是 Wi-Fi Direct**，而是同一局域网下的 UDP 广播发现 + 本机 HTTP 传输。它适合一次性把文件投送给另一台设备，但还不是自动同步。
3. **偶尔手动传：直接用 LocalSend。** 免费开源、跨 Windows/Android/iOS/macOS，同一 Wi-Fi 或手机热点都能用，不需要账号和服务器。缺点是要手动发，不是改完自动同步。
4. **不建服务器、跨网络、自动同步：首选坚果云 WebDAV。** 免费版每月 1GB 上传、3GB 下载，你的库只有约 20MB，额度很宽裕；国内访问也相对稳定。最合适的做法是以后在 App 里内置一个 WebDAV 同步，而不是把数据交给某个数据库。
5. **同一个 Wi-Fi 下持续自动同步：可以用 Syncthing 或微力同步。** 但它们同步的是「普通文件夹」，现在 App 的数据在应用私有数据库/目录里，外部同步软件通常拿不到；除非 App 以后增加文件夹导出，或者直接内置同步。
6. **免费云数据库不是首选。** 你的数据量只有 20MB，用不到数据库。真要看免费/低价后端：LeanCloud 国内版开发版有 1GB 存储和每天 3 万次 API 请求；Supabase 免费额度也够但国内访问不稳；腾讯云开发免费体验版不适合长期用；Firebase 在国内基本不可用。

一句话建议：**先把「手机热点 + LocalSend/现有附近设备」当零改动方案；真要 App 内自动同步，做「WebDAV（坚果云/InfiniCLOUD）+ 每篇笔记一个文件 + 按原始修改时间合并」最省事、最可靠。**

## 二、Wi-Fi Direct 到底行不行

| 设备组合 | 原生 Wi-Fi Direct 是否可行 | 说明 |
| --- | --- | --- |
| Android ↔ Android | 可以 | Android 提供 `WifiP2pManager` 等 Wi-Fi P2P API，可以无路由器直连，距离和速度优于蓝牙；但需要 App 自己实现发现、配对、连接和数据传输。 |
| Android ↔ Windows | 不可靠，不建议 | Windows 有 Wi-Fi Direct API，但桌面应用要求设备先经过 Windows 配对界面配对；Windows 的「附近共享」只面向 Windows 电脑，不是通用的 Android Wi-Fi P2P 互通。Google 的 Quick Share Windows 端依赖 Google 服务，国内不适合作为默认方案。 |
| Android ↔ iPhone | 不行 | iOS 不向第三方 App 开放 Wi-Fi Direct；AirDrop 用的是苹果私有的 AWDL。 |
| Windows ↔ Windows | 可以但不通用 | Windows 的附近共享可用，但只解决 Windows 设备之间的问题。 |

所以：**Wi-Fi Direct 适合「只做 Android 对 Android」的工具，不适合拾笺这种要兼顾 Windows 的应用。**

更实际的替代是：两台设备连同一个 Wi-Fi，或者手机开热点让电脑连上，然后走现有局域网点对点通道（UDP 发现 + HTTP 传输）。它跨 Windows/Android，代码和权限都简单得多，也已经在当前「附近设备」里存在。

需要区分两件事：

- **一次性投送文件**：现在就能做。两台设备都打开「附近设备」，在同一 Wi-Fi 或手机热点下发送/接收。
- **自动多设备同步**：还没有。现有局域网投送是临时的文件传输，不是「改一篇、另一台自动更新」的数据库同步。

## 三、不修改代码，现在就能用的方案

### 1. LocalSend：偶尔传文件最省事

- 开源免费，支持 Windows、macOS、Linux、Android、iOS，不需要账号、不需要服务器、不需要联网。
- 两台设备连同一 Wi-Fi，或者手机开热点给电脑连，打开后会自动发现，选择文件发送，接收方确认即可。
- 使用 HTTPS 加密，支持 PIN；文件、文件夹、文本都可以传，没有自带大小限制。
- 适合：换设备时一次性搬 20MB 数据；偶尔在手机和电脑之间传一个导出包；不想折腾账号和云服务时。
- 注意：
  - 它是「手动点发送」，不会自动同步你的修改。
  - 应用商店里出现过同名/仿冒应用，建议从官网 <https://localsend.org/zh-CN> 或官方 GitHub/F-Droid 获取。
  - 如果两台设备互相发现不了，先确认没有连到开启了「AP 隔离」的公共 Wi-Fi；用手机热点通常最稳。

### 2. 手机热点 + 现有「附近设备」

- 没有路由器时，手机开热点，电脑连上热点，两台设备都进入 App 的「附近设备」页，就能在同一局域网里互传。
- 优点：不用装额外软件；仍然不经过互联网和服务器。
- 限制：和 LocalSend 一样，是一次性投送，不会自动把新修改同步过去。

### 3. Syncthing / 微力同步：文件夹持续同步

Syncthing 是开源点对点文件夹同步工具，免费、端到端加密、支持 Windows/Android 等。官方 Android 版在 2024 年底停止维护后，目前由社区分支继续更新（例如 `SzBenedek2006/syncthing-android`，2026-12 仍在更新）；iOS 端通常要付费第三方应用，维护也弱一些。

微力同步是国内的同类产品，支持 Windows/macOS/Android/iOS，采用密钥连接、P2P 直连，不能直连时走加密中继；桌面和 Android 版可免费使用，iOS 版在 App Store 标价 ¥15（以实际为准）。

它们适合同步普通文件夹，但要注意：

- **App 私有目录问题**：如果笔记存在应用的私有数据库/目录里，手机上的 Syncthing、微力同步通常读不到，也无法稳定写入；必须先让 App 把笔记导出成普通文件夹，或者把同步直接做进 App。
- **冲突问题**：两台设备同时改同一个文件时，Syncthing 通常生成 `.sync-conflict-*` 冲突副本，需要自己处理；微力同步也有冲突策略。
- **跨网络**：Syncthing 在国内跨网时可能依赖公共中继/发现，速度不稳定；微力同步有中继服务，但公共中继的速度和可用性也会变化。
- **修改时间**：文件夹同步工具按文件同步，通常保留原文件修改时间；但笔记业务里的「更新时间」仍应使用笔记内部的 `updated_at`，不能只看文件系统时间。

### 4. USB 数据线 / 系统文件传输

- 首次迁移 20MB 数据时，USB 线连接电脑，把导出的备份/文件夹复制过去最快，也不耗流量。
- 缺点是不能自动同步，只适合一次性迁移或离线备份。

### 5. 虚拟局域网（Tailscale / ZeroTier）+ Syncthing

- 可以让不同网络下的设备看起来像在同一局域网，然后 Syncthing 直连同步。
- 但 Tailscale 官方在中国大陆没有中继节点，打洞失败时走海外 DERP 会很慢或不稳定；想稳定通常要自建中继，这又回到「需要服务器」。
- 对当前目标来说配置重、故障点多，不建议作为第一选择。

## 四、不建服务器、跨网络自动同步：WebDAV 是首选

### 为什么是 WebDAV

- 协议成熟，很多网盘原生提供 WebDAV 接口；不需要自己写服务端、买云主机、备案域名。
- 用户可以拿自己的网盘账号授权给 App；开发者不用承担所有用户的存储成本。
- 你的笔记总量约 20MB，绝大多数单篇 <1MB，按文件同步非常轻量，不需要数据库和实时长连接。
- 以后 App 里实现「设置 WebDAV 地址 + 账号 + 应用密码 → 同步」，比接一个 BaaS SDK 更简单，也更容易换服务商。

### 国内可用的 WebDAV 网盘

| 服务 | 免费额度/限制 | 国内访问 | 适合度 |
| --- | --- | --- | --- |
| 坚果云 WebDAV | 免费版每月 1GB 上传、3GB 下载；WebDAV 免费用户每 30 分钟最多 600 次请求，单次请求最多 750 个文件/文件夹，单文件默认上限 500MB；需在网页端生成「第三方应用密码」 | 国内访问较稳定 | **首选**。20MB 库按增量同步完全够用；注意控制请求频率，不要每小时对每个文件轮询。 |
| InfiniCLOUD（原 TeraCloud） | 免费 20GB 空间，支持 WebDAV，官方标称最高 200Mbps；有第三方教程提到免费用户两年不登录会清理数据，需以官网为准 | 日本节点，国内速度因网络而异，通常可用 | 备选。空间大，适合做第二备份或备用同步。 |
| 自建 Nextcloud/OwnCloud | 软件免费，但需要一台常开的服务器/ NAS 和公网访问配置 | 取决于服务器 | 不符合「不建服务器」的默认条件；以后有 NAS 再考虑。 |

坚果云 WebDAV 的 600 次/30 分钟限制对 20MB 笔记库不是问题：一次同步通常只需要「列目录 + 下载/上传有变化的文件」，几十次请求以内。不要做成「每篇笔记单独高频轮询」即可。

### 同步逻辑建议（以后实现时）

不要直接同步整个 SQLite 数据库文件。SQLite 数据库在同步过程中可能处于写入/WAL 状态，整文件覆盖还可能把另一台设备的修改直接冲掉。建议按「笔记/条目」同步：

1. **每条笔记一个文件**：例如 `notes/<id>.json`，里面包含标题、正文、分类、标签、`created_at`、`updated_at`、`history`、`trashed_at` 等；图片等附件放 `assets/<hash>.<ext>`。
2. **保留原始更新时间**：下载/导入别台设备的笔记时，沿用文件内的 `updated_at`，不要用当前时间覆盖；这样才能保留「早上 6:05 修改」这类真实修改时间。
3. **按变化上传**：本地记录上次同步的版本/ETag；只上传有变化的笔记，不重复传整个 20MB 库。
4. **下载时比较**：远端 `updated_at` 比本地新且本地没改过，就拉下来；本地改过且远端没变，就上传；两边都改过，就保留本地并另存一份「冲突副本」，不要静默丢弃。
5. **删除用墓碑**：删除不要只从本地删掉，否则下次同步又被远端拉回来；保留 `deleted_at` 标记，让其他设备知道它是被删除了。
6. **安全**：用 WebDAV 的「应用密码」而不是登录密码；只走 HTTPS；如果介意网盘能读到内容，客户端可选用用户口令做一次加密后再上传（代价是忘记口令无法恢复）。
7. **手动/启动同步优先**：先做「打开 App 时同步 + 手动点同步」，不要一上来做后台实时同步；Android 后台限制和耗电会带来额外复杂度。

按你的规模，**每个笔记一个 JSON/文件 + 附件单独存**，比建数据库表、做用户系统、接实时推送都简单，也足够快。

## 五、免费数据库 / BaaS 能不能用

能用，但对「约 20MB、单用户、多设备偶尔改」的笔记同步来说，属于杀鸡用牛刀。列出来是方便比较，不是建议马上上。

| 服务 | 免费额度（以官网当前为准） | 国内访问 | 评价 |
| --- | --- | --- | --- |
| LeanCloud 国内版 | 开发版：1GB 数据存储、每天 3 万次 API 请求、3 个并发线程；实时通讯/推送共享部分额度 | 国内可用 | 国内少数仍有长期免费开发额度的 BaaS；如果以后要做账号、云端数据库，可优先评估。但免费版有并发和备份限制，不适合当无限网盘。 |
| 腾讯云开发 CloudBase | 免费体验版 ¥0，但只适合体验；个人版刊例价 ¥39.9/月（活动价约 ¥19.9/月） | 国内稳定 | 免费版不能作为长期方案；愿意付费且需要国内稳定后端时可考虑。 |
| Supabase | 免费版：2 个免费项目、每个项目 500MB 数据库、闲置 1 周自动暂停、5GB 带宽；数据库/存储/认证都有 | 海外节点，国内访问较慢、稳定性需实测 | 功能和开发体验好，但国内访问是硬伤；暂停后需要手动恢复，不适合作为唯一同步通道。 |
| Firebase | 免费额度有，但依赖 Google 服务 | 中国大陆基本不可用 | 直接排除。 |
| 七牛云对象存储 | 实名用户免费：标准存储 0–10GB、每月 GET 100 万次、PUT/Delete 10 万次、CDN 回源 10GB | 国内可用 | 只是对象存储，不是同步服务；需要自己做 API、鉴权和元数据。把永久 AK/SK 放客户端不安全，个人项目也偏重。 |
| 腾讯云 COS | 新用户 50GB 标准存储包，但只有 6 个月 | 国内可用 | 不是永久免费，且同样需要自己做同步逻辑。 |

结论：

- **不要为了同步上数据库。** 笔记内容本质是文件，WebDAV 已经能完成「上传、下载、列目录、改时间」。
- 如果以后想要「注册账号、换手机自动拉取、后台管理」，再考虑 LeanCloud 国内版；如果愿意每月付几十块换稳定，再看腾讯云开发。
- 不要把 Supabase/Firebase 当作国内默认方案；网络不可达或变慢时，用户会觉得「同步坏了」。

## 六、推荐路线

### 路线 A：现在不改代码

- 平时偶尔传：**LocalSend**，同一 Wi-Fi 或手机热点直接发。
- 不想装软件：**现有「附近设备」**，同一 Wi-Fi / 热点下投送。
- 首次迁移 20MB：USB 线复制导出包最快。

### 路线 B：以后想在 App 内自动同步（推荐）

**WebDAV 同步，首选坚果云，备选 InfiniCLOUD。**

- 用户填入 WebDAV 地址、账号、应用密码；笔记按条保存为文件，附件单独存放。
- 打开 App/手动触发同步；按 `updated_at` 和上次同步版本判断上传、下载或冲突副本。
- 保留原始修改时间，冲突不丢数据。
- 不建服务器，免费额度足够；国内访问稳定；后续可换任何兼容 WebDAV 的网盘。

### 路线 C：只想在同一 Wi-Fi 下自动同步

- 复用现有「附近设备」的 UDP 发现 + HTTP 通道，扩展成「同步接口」：交换每篇笔记的 id、`updated_at` 和内容哈希，只传有变化的条目。
- 这样 Android ↔ Windows 都能用，手机热点也能用，不需要 Wi-Fi Direct。
- 缺点：跨网络不行；需要两台设备同时打开 App 并在同一局域网。

### 不建议

- 把原生 Wi-Fi Direct 作为跨平台主方案：Windows 不互通，iOS 不支持，Android 各厂商行为也有差异。
- 同步整个 SQLite 文件：容易覆盖另一台设备的修改，且有数据库写入一致性问题。
- 直接把网盘 AK/SK 或登录密码写进客户端：泄露风险大。
- 一开始就做实时后台同步：20MB 规模没必要，先把手动/启动同步做稳。

## 七、需要注意的坑

1. **修改时间要以笔记字段为准**：文件系统 mtime、WebDAV 的 Last-Modified 都可能被复制或上传过程改变；界面显示的「更新时间」应使用笔记里的 `updated_at`，导入/同步时原样保留。
2. **冲突要留副本**：即使通常不冲突，也要处理「两台都改过同一篇」；至少保留一份冲突文件，不能直接覆盖。
3. **免费额度会变**：坚果云、InfiniCLOUD、LeanCloud 等政策都以官网当前页面为准；上线前再核对一次。
4. **WebDAV 请求频率**：坚果云免费版 30 分钟 600 次请求；同步时批量列目录、只传变化文件，不要每篇笔记单独轮询。
5. **应用商店同名软件**：LocalSend、Syncthing 这类开源工具存在仿冒包，认准官网/GitHub/F-Droid。
6. **安全**：网盘账号开启两步验证；给 App 单独生成应用密码；如内容敏感，考虑客户端加密。
7. **iOS 限制**：如果以后要支持 iPhone，Syncthing/微力同步的 iOS 端要么付费要么维护较弱；WebDAV 方案在 iOS 上反而更通用。

## 八、参考来源

- Microsoft Learn：关于 Wi-Fi Direct 功能（Windows 需要先经 Windows 配对界面配对）  
  <https://learn.microsoft.com/zh-cn/windows/win32/nativewifi/about-the-wi-fi-direct-api>
- Android Developers：Wi-Fi Direct（P2P）概述  
  <https://developer.android.com/develop/connectivity/wifi/wifi-direct>
- Wi-Fi Alliance：Wi-Fi CERTIFIED Wi-Fi Direct 核心功能  
  <https://www.wi-fi.org/system/files/Wi-Fi_CERTIFIED_Wi-Fi_Direct_Highlights_202503_Simplified_Chinese.pdf>
- LocalSend 官方中文站  
  <https://localsend.org/zh-CN>
- TechSpot：LocalSend 介绍（支持热点、HTTPS、无大小限制）  
  <https://www.techspot.com/downloads/7814-localsend.html>
- Syncthing Android 社区分支（SzBenedek2006/syncthing-android）  
  <https://github.com/SzBenedek2006/syncthing-android>
- Syncthing 官方论坛：官方 Android 应用停更与社区替代说明  
  <https://forum.syncthing.net/t/any-plans-to-release-apk-outside-of-play-store-for-android/23636>
- 微力同步官方手册：概述、中继与安全  
  <https://www.verysync.com/manual/users/start.html>  
  <https://www.verysync.com/manual/users/relayserver.html>  
  <https://www.verysync.com/manual/faq/>
- 坚果云帮助中心：WebDAV 第三方应用密码与访问限制  
  <https://help.jianguoyun.com/?tag=webdav>
- 坚果云帮助中心：免费版每月 1GB 上传、3GB 下载  
  <https://help.jianguoyun.com/?category_name=faq-synchronization&paged=2>
- InfiniCLOUD 官网（免费 20GB，支持 WebDAV）  
  <https://infini-cloud.net/en/index.html>
- LeanCloud 国内版价格（开发版 1GB 存储、3 万次/天请求）  
  <https://www.leancloud.cn/pricing/>
- 腾讯云开发 CloudBase 定价  
  <https://buy.cloud.tencent.com/price/tcb/overview>
- Supabase 定价  
  <https://supabase.co/pricing>
- Supabase 文档：免费版项目数量与暂停说明  
  <https://supabase.com/docs/guides/platform/org-based-billing>
- 七牛云：免费额度须知  
  <https://developer.qiniu.com/faq/account-finance/bill/1574-free-credit-information>
- 腾讯云 COS：免费额度（新用户 6 个月）  
  <https://cloud.tencent.com/document/product/436/6240>
- Tailscale 国内中继相关实践（无大陆 DERP，失败时走海外中继会慢）  
  <https://tuyafeng.com/article/tailscale-practice/>
- Android Authority：没有 Google 服务的 Android 手机缺少 Quick Share  
  <https://www.androidauthority.com/bada-app-quick-share-interoperable-3670644/>
