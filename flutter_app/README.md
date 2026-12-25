# 拾笺 8.0.0 · Flutter 版

现有 QuizBook（WebView 版）的 Flutter 重写，目标平台 **Android + Windows**，当前版本 **8.0.0**。
设计参考 `.local/mockups/shijian-v2`：浅蓝为主、白卡片、短按钮文案。

## 已有功能

- 条目时间轴：资料、记录统一成「条目」，按更新时间分组（今天 / 昨天 / 日期）。
- 置顶：任意条目都可以置顶，支持多条同时置顶；置顶后单独成组，取消后回到日期时间轴。
- 搜索：标题、正文、分类、标签。
- 筛选：分类单选/多选、标签多选；条件在列表上方回显。
- 详情页：Markdown 渲染、分类和标签就地修改、编辑历史、删除。
- 编辑页：标题、分类、标签、Markdown 正文；常用工具条 + 「更多」展开全部按钮。
- Markdown：GFM（标题、列表、任务列表、表格、代码块、引用、链接、图片、分割线等）。
- 预览：正文实时渲染，工具条隐藏。
- 草稿：输入停顿约 0.7 秒自动保存；重开恢复，可一键清空；保存/丢弃后清除。
- 分类管理：改名、删除；删除分类只清空条目的分类，不删除条目。
- 回收站：删除先进垃圾站，30 天内可还原；到期在下次加载时自动清理。
- 资料文件：从条目页右上角导入 PDF/Word/图片/文本，作为「资料」条目进入同一条时间轴；
  点开后用系统应用打开原件，不额外拆出「资料」页。
- 旧版导入：「我的 → 导入旧版数据」读取旧版 0.7.2 导出的 ZIP，导入记录、分类、
  资料元数据和原件；导入前备份数据库，导入后显示新增、跳过、失败数量。
- 账号：登录、注册、退出；使用原有 `/api/v1/auth/*` 接口，账号数据按账号 id 分库保存。
- 同步指针：使用原有 `/api/v1/sync/state|check|commit` 接口，只比对数据指纹、时间、设备名，不搬运正文。
- 本机名称：可在「我的」里修改，用于同步时区分设备。
- 运行日志：「我的 → 运行日志」查看启动、账号操作和报错；不记录条目正文。
- 主题：当前固定浅色（深色主题的配色框架在，页面细节尚未适配）。
- 图标：`assets/icon.png`，已生成 Android 各密度和 Windows `.ico`。

## 验证状态

- `flutter analyze`：0 issues。
- `flutter test`：21 个单元/Widget 测试全部通过。
- Windows：`flutter build windows --release` 构建成功；`integration_test/windows_start_test.dart`
  在 Windows 桌面端实际启动并通过。
- 账号联调：`integration_test/login_smoke_test.dart` 连接本机 HTTP 服务器，真实完成登录并显示账号。
  运行前需要先启动服务器（示例见下方），该测试不在默认 `flutter test` 里执行。
- Android：release APK 构建成功；模拟器上实际验证了旧数据库升级、列表、详情、编辑、
  工具条展开、预览、我的、置顶、回收站删除/还原、本机名称弹窗和账号入口。
- Android release manifest 已补 `INTERNET` 权限；局域网 HTTP 服务器可直连。

## 目录

```
lib/
  main.dart                 启动、运行日志、依赖注入
  app_scope.dart            页面共享 controller / 草稿
  core/logging/             本机运行日志
  core/theme/               颜色与主题
  core/utils/               日期、纯文本摘要
  data/models/entry.dart    条目、编辑历史、置顶/垃圾站字段
  data/models/library_file.dart 资料元数据
  data/api/                 原有服务器接口封装
  data/db/                  SQLite 建表、按账号分库与升级
  data/repositories/        条目/分类/标签读写
  data/repositories/file_repository.dart 资料元数据读写
  data/storage/             资料原件目录
  data/legacy/              旧版 ZIP 解析与导入
  state/                    EntriesController、SessionController、设置、草稿
  features/entries/         列表、卡片、详情、筛选
  features/editor/          Markdown 编辑、工具条、插入逻辑
  features/categories/      分类管理
  features/legacy/          旧版数据导入
  features/trash/           垃圾站
  features/account/         登录、注册、账号与同步
  features/logs/            运行日志
  features/me/              我的
  features/shell/           底部导航
  widgets/                  Markdown 渲染
```

## 运行与构建

```powershell
# Flutter 3.50.4 / Dart 3.14.4
cd flutter_app
flutter pub get
flutter test
flutter analyze

# Android
flutter build apk --release
# 产物：build/app/outputs/flutter-apk/app-release.apk

# Windows（需要 Visual Studio「使用 C++ 的桌面开发」工作负载）
flutter build windows --release
# 产物：build/windows/x64/runner/Release/shijian.exe
```

本机 Flutter SDK 放在 `.local/flutter-sdk`（已被 `.gitignore` 忽略）。

### 账号联调

```powershell
# 在仓库根目录启动一个 HTTP 测试服务器
$env:QUIZBOOK_DATA="$PWD/flutter_app/.local-test-data"
$env:QUIZBOOK_PORT="8740"
$env:QUIZBOOK_HOST="127.0.0.1"
$env:QUIZBOOK_INVITE="AUTO"
$env:QUIZBOOK_NO_TLS="1"
node server/server.js

# 另开终端运行登录集成测试（用临时账号，不要把真实密码写进命令历史）
cd flutter_app
flutter test integration_test/login_smoke_test.dart -d windows `
  --dart-define=QB_TEST_SERVER=http://127.0.0.1:8740 `
  --dart-define=QB_TEST_USER=<临时账号> `
  --dart-define=QB_TEST_PASS=<临时密码>
```

测试账号只用于本机临时数据目录，建议联调完就删掉。HTTPS 自签证书目前还没有做证书固定，
优先使用受信任证书或局域网 HTTP。

## 测试

- `test/markdown_editing_test.dart`：加粗、列表、编号、代码块、链接插入。
- `test/entry_repository_test.dart`：SQLite 增删改查、分类改名/删除、标签去重、筛选、置顶、垃圾站还原与过期清理。
- `test/legacy_importer_test.dart`：旧版 ZIP 解析、记录/分类/资料原件导入和重复导入跳过。
- `test/session_controller_test.dart`：同步指纹随置顶/垃圾站变化、本机名称保存与长度限制。
- `test/api_client_test.dart`：服务器地址归一化、登录接口、错误文案、同步检查路径与字段。
- `test/widget_test.dart`：新建条目 → 输入标题/正文 → 保存 → 列表出现。
- `integration_test/windows_start_test.dart`：Windows 桌面端启动并显示条目页。
- `integration_test/login_smoke_test.dart`：真实服务器登录联调（需先启动服务器）。

## 本次未迁完的现有功能

这些是下一阶段要补的，不是已经完成：

- 资料文件的 PDF/Word 内嵌查看器、批注、替换文件和完整关联编辑；目前是列表/条目内打开原件。
- 局域网同步、电脑端同步服务。
- 统一账号中心 PKCE（`/api/v1/auth/exchange`、`quizbook://auth/callback`）。
- 运行日志的按天归档（目前是单文件 512 KB 上限）、问题反馈、管理员反馈面板、反馈 CLI。
- 应用内更新、安装更新权限、版本检查。
- 旧版 0.7.2 之前的 ZIP 格式兼容；当前只识别 0.7.2 的 `data.json + docs/`。
- 深色主题下所有页面的细节配色；当前固定浅色。
- 完整内容同步：服务器仍然只保存同步指针，不保存正文和文件（与旧版一致）。

## 与旧版的关系

旧版 `web/`、`android/`、`windows/`、`server/` 未删除，也未被本次修改。
Flutter 版目前是独立工程，Android 包名 `com.quizbook.shijian`，不会覆盖旧版
`com.quizbook.local`；等核心功能对齐并确认后再决定是否替换包名和发版流程。
