<p align="center">
  <img src="flutter_app/assets/icon.png" width="96" alt="SlipBook" />
</p>

<h1 align="center">SlipBook</h1>

<p align="center">本地优先的 Markdown 笔记与资料管理应用，支持 Android 和 Windows。</p>

<p align="center">
  <a href="https://github.com/xf94666/slipbook/releases/latest"><img src="https://img.shields.io/github/v/release/xf94666/slipbook" alt="最新版本"></a>
  <img src="https://img.shields.io/badge/平台-Android%20%7C%20Windows-blue" alt="平台">
</p>

SlipBook 把笔记、试卷、记录和 PDF / Word 等资料收进同一条时间轴：用 Markdown 写正文，用分类和标签整理，用日历回看每天的改动。数据默认全部保存在本机，不登录、不联网也能用；想多账号或多设备使用时，可以接上自建服务器。

## 功能

**条目与浏览**

- 笔记和资料统一为「条目」，按更新时间分「今天 / 昨天 / 日期」排列
- 任意条目可置顶，支持多条同时置顶，置顶后单独成组
- 按标题、正文、分类、标签搜索
- 按分类、标签多选筛选，快捷分类按最近改动自动排序
- 日历按月展示每天的改动，用圆形颜色深浅显示热度，点日期查看当天条目

**Markdown 写作**

- 即时渲染与原文两种模式，随时切换，并保留当前阅读位置
- 支持 GFM：标题、列表、任务列表、表格、引用、代码块、链接、图片、分割线
- 保留原文的空格、连续空行与标记，编辑和预览看到的内容一致
- 编辑页和详情页都带目录：手机上是抽屉，宽屏常驻侧栏，点标题直接跳转
- 底部工具栏常驻：撤销、Markdown 快捷输入、渲染 / 原文切换（重做在桌面端可用）
- 任务复选框在详情页可直接勾选，勾选也会记入编辑历史
- 表格可在渲染状态下直接修改 Markdown 源码
- 阅读字号三档（标准 / 大号 / 特大），只缩放正文；支持一键复制全文
- 保留编辑历史；输入停顿约 0.7 秒自动保存草稿，误触返回会先提醒，重开可恢复

**资料与模板**

- 导入文件：Markdown 直接变成条目，PDF / Word / 图片 / 文本保存原件并作为资料条目
- 图片支持逐张选择原图（默认压缩）、批量排序和删除，可在设置里切换默认质量
- 在详情页或编辑页把 Word / PDF 等资料挂到当前条目，点开交由系统应用打开（手机可用 WPS）
- 正文内可插入条目链接、资料链接，或直接嵌入图片
- 常用格式可存为模板，新建时套用；模板支持新建、编辑和删除

**整理、备份与找回**

- 分类和标签可改名、删除，删除只清空归属、不删条目；选择弹层里可直接新建
- 回收站保留 30 天，可随时还原，到期自动清理
- 待导入：从其他应用分享或局域网收到的文件先暂存，选好分类再入库
- 导出为兼容旧版的 ZIP 备份（含模板、资料原件），可重新导入
- 自动备份可选 1 / 3 / 6 / 12 / 24 小时，每次只保留最新 1 份；Android 默认写入公共下载目录，失败时回退到私有目录
- 支持导入旧版 0.7.2 的数据
- 运行日志记录启动、账号操作和报错，最新记录在前，不记录条目正文，可一键清空

**分享与多设备**

- 从浏览器、文件管理器、微信等应用分享文件或文字到SlipBook；也可从剪贴板、外部选中的文字导入
- 分享条目时保留编辑历史与原修改时间
- 附近设备：同一 Wi-Fi 下自动发现、配对后免确认，双方确认后多选发送，接收方确认再入库
- 账号：连接自建服务器登录或注册，多账号各自独立存储
- 同步状态：多设备只比对数据指纹、更新时间与设备名，不搬运正文和文件

**桌面与更新**

- 浅色 / 深色主题
- 手机、平板与 Windows 共用一套界面，宽屏自动使用侧栏布局
- Windows 桌面版：最小窗口 900×600，顶部菜单栏与快捷键（新建 Ctrl+N、查找 Ctrl+F、切换页面 Ctrl+1/2/3），支持拖拽文件导入、用其他应用打开
- 应用内检查更新并下载 GitHub Releases 中的最新版本：Android 交给系统安装器，Windows 下载安装包并静默安装

## 下载

从 [GitHub Releases](https://github.com/xf94666/slipbook/releases/latest) 下载最新版本：

- Android：arm64 安装包
- Windows：安装包（Setup.exe）

## 数据与隐私

- 条目、分类、标签、模板保存在本机数据库，资料原件保存在本机目录，不会主动上传
- 附近设备传输只走同一局域网，需要双方确认或配对码，不经过服务器
- 登录服务器后，服务器也只保存账号和同步指针，不保存正文和资料文件
- 卸载应用或清除应用数据会一并删除本机数据，重要内容请先导出备份

## 开发

- `flutter_app/`：SlipBook Flutter 客户端（Android + Windows），版本号见 `flutter_app/pubspec.yaml`
- `server/`、`auth-center/`：账号、同步指针与账号中心服务（Node.js）
- `tools/`、`deploy/`：辅助脚本与反向代理配置
- `tests/`：服务端回归测试
- `docs/`：需求与验收状态（`requirements.md`）、AI 接手状态（`ai/STATE.md`）、改动记录（`ai/CHANGELOG.md`）、实施计划与决策（`plans/`、`adr/`）、命令排障手册

```powershell
cd flutter_app
flutter pub get
flutter analyze
flutter test
```

Android APK、Windows 安装包的构建方式，以及测试分层与服务器联调步骤见 [flutter_app/README.md](flutter_app/README.md) 和 [flutter_app/TESTING.md](flutter_app/TESTING.md)。
