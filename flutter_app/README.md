# SlipBook · Flutter 客户端

SlipBook 的 Flutter 客户端，目标平台 **Android + Windows**。产品功能总览和下载方式见仓库根目录的 [README.md](../README.md)；当前版本见 [pubspec.yaml](./pubspec.yaml)。

## 目录

```
lib/
  main.dart                 启动、运行日志、依赖注入
  app_scope.dart            页面共享 controller / 草稿
  core/logging/             本机运行日志
  core/theme/               颜色与主题
  core/utils/               日期、纯文本摘要
  data/models/              条目、编辑历史、资料元数据
  data/api/                 账号与同步接口封装
  data/db/                  SQLite 建表、按账号分库与升级
  data/repositories/        条目、分类、标签、资料读写
  data/storage/             资料原件目录
  data/backup/              导出 / 导入 ZIP
  data/legacy/              旧版 ZIP 解析与导入
  state/                    Entries、Session、Inbox、设置、更新、草稿
  features/                 列表、编辑、日历、待导入、附近设备、账号、更新等页面
  widgets/                  Markdown 渲染
test/                       单元与 Widget 测试
integration_test/           Windows 启动与账号联调测试
scripts/                    构建、安装与发布脚本
windows/installer/          Inno Setup 安装脚本（slipbook.iss）
```

## 运行与构建

```powershell
# Flutter 3.50.4 / Dart 3.14.4
cd flutter_app
flutter pub get
flutter analyze
flutter test

# Android（只构建主流 64 位手机包）
flutter build apk --release --target-platform android-arm64
# 产物：build/app/outputs/flutter-apk/app-release.apk

# Windows（需要 Visual Studio「使用 C++ 的桌面开发」工作负载）
flutter build windows --release
# 产物：build/windows/x64/runner/Release/slipbook.exe

# Windows 安装器（需要 Inno Setup 6）
pwsh -NoProfile -File scripts/build_windows_installer.ps1
# 产物：dist/8.7.2/SlipBook-8.7.2-Windows-Setup.exe
```

本机 Flutter SDK 放在仓库的 `.local/flutter-sdk`（不提交 Git）；Android 真机安装统一走 `scripts/install_android.ps1`，签名 keystore 与证书指纹见 `.local/dev-local.md`。

### 账号联调

```powershell
# 在仓库根目录启动一个 HTTP 测试服务器
$env:SLIPBOOK_DATA="$PWD/flutter_app/.local-test-data"
$env:SLIPBOOK_PORT="8740"
$env:SLIPBOOK_HOST="127.0.0.1"
$env:SLIPBOOK_INVITE="AUTO"
$env:SLIPBOOK_NO_TLS="1"
node server/server.js

# 另开终端运行登录集成测试（用临时账号，不要把真实密码写进命令历史）
cd flutter_app
flutter test integration_test/login_smoke_test.dart -d windows `
  --dart-define=QB_TEST_SERVER=http://127.0.0.1:8740 `
  --dart-define=QB_TEST_USER=<临时账号> `
  --dart-define=QB_TEST_PASS=<临时密码>
```

测试账号只用于本机临时数据目录，联调完建议删除。HTTPS 自签证书目前没有做证书固定，优先使用受信任证书或局域网 HTTP。

## 测试

完整的测试分层、功能 → 自动化检测矩阵、焦点/键盘（IME）验证规范和一键命令见 [TESTING.md](./TESTING.md)。

- `test/markdown_editing_test.dart`：加粗、列表、编号、代码块、链接插入。
- `test/entry_repository_test.dart`：SQLite 增删改查、分类改名/删除、标签去重、筛选、置顶、垃圾站还原与过期清理。
- `test/legacy_importer_test.dart`：旧版 ZIP 解析、记录/分类/资料原件导入和重复导入跳过。
- `test/session_controller_test.dart`：同步指纹、本机名称保存与长度限制。
- `test/api_client_test.dart`：服务器地址归一化、登录接口、错误文案、同步检查路径与字段。
- `test/inbox_controller_test.dart`：待导入缓存写入、列出和删除。
- `test/lan_controller_test.dart`：局域网连接、接收确认和文件落盘。
- `test/widget_test.dart`：新建条目 → 保存 → 详情页 → 日历页。
- `test/update_controller_test.dart`：版本比较、Release 资产选择和更新检查。
- `test/data_exporter_test.dart`：导出 ZIP 再导入，原件不丢失且不重复生成条目。
- `test/editor_focus_test.dart`：回车换行、切换编辑块、表格增删行列后的焦点与输入法连接回归。
- `integration_test/windows_start_test.dart`：Windows 桌面端启动并显示条目页。
- `integration_test/login_smoke_test.dart`：真实服务器登录联调（需先启动服务器）。

## 包名与数据位置

- Android：`applicationId` 为 `com.slipbook.app`，数据在应用私有目录。
- Windows：可执行文件 `slipbook.exe`，数据目录为 `%APPDATA%\com.slipbook\SlipBook`。
- 与旧版本（8.7.2 及以前）是两个独立应用，不能直接覆盖安装；旧数据通过旧版「导出 ZIP」→ 新版「导入」迁移。
