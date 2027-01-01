# Flutter 应用行为检查

`flutter_app` 是SlipBook的 Flutter 重写版（Android + Windows，包名 `com.slipbook.app`）。这份配方用可重复的 `flutter test` 与统一脚本证明页面和编辑器行为；它不替代下面的 WebView 旧版 Web 配方。

## Sub-features

- `flutter-editor-focus` 即时编辑器点击进入编辑、回车换行、连续换行、切换编辑块后保持焦点与输入法连接。
- `flutter-table-edit` 表格任意行列选择/插入/删除、删最后一列移除整表、对齐、横向滚动，结构操作后焦点落在正确单元格且键盘保持。
- `flutter-undo-redo` 连续输入合并撤销、结构操作独立成步、删除表格行列/整表后可撤销与重做。
- `flutter-markdown` Markdown 编辑命令、分块解析、全部常用语法渲染、单换行保留和窄屏表格不溢出。
- `flutter-data` 导出/导入 manifest 校验、旧版 ZIP 导入、自动备份 ZIP 校验、数据库升级兼容。
- `flutter-update-page` 「我的 → 关于」的SlipBook行直接进检查更新页；检查中/无结果时「在浏览器查看」常驻并回退 `releases/latest`。
- `flutter-android-build` Android 发布只产出 arm64-v8a 单架构包，模拟器单独产出 x86_64 包。

## How to get to it (user POV)

- 启动应用进入「条目」时间轴；点条目进入详情，点编辑按钮进入编辑页。
- 编辑页点正文块进入即时编辑；在表格块上点单元格、行号「1/2…」或顶部「列 1/列 2…」选择行列，再点「添加行/添加列/删除行/删除列/左对齐/居中/右对齐/撤销/重做」。
- 编辑页字数行和工具条也有撤销/重做；Android 安装包在「我的 → 导入与导出」里导出/导入及查看自动备份记录。
- 交付产物：手机包 `flutter_app/dist/8.3.2/SlipBook-8.3.2-Android-arm64.apk`，模拟器包 `...-Android-x86_64.apk`，Windows 安装器 `...-Windows-Setup.exe`。

## Driving it with flutter test and verify.ps1

Preconditions:

- 在 `flutter_app` 目录执行；本机 SDK 为 `../.local/flutter-sdk`（脚本会自动定位 `flutter.bat`）。
- 测试不依赖真实账号、真实数据库或用户目录；Widget 测试使用假仓库，文件测试使用临时目录。
- 需要验证 Android 产物时，必须使用本仓库原始签名配置构建；不要把构建产物提交进 Git。

- **一键门禁。** 运行 `pwsh -NoProfile -File scripts/verify.ps1`，观察输出 `Core verification passed.` 与 `VERIFY OK`；它依次执行 `flutter analyze --no-pub` 和 `flutter test --no-pub`。
- **焦点与键盘定向回归。** 运行 `flutter test --no-pub test/editor_focus_test.dart test/live_markdown_editor_test.dart test/markdown_blocks_test.dart test/edit_history_test.dart test/widget_test.dart`，全部通过；测试中断言恰好一个 focused `EditableText`、`tester.testTextInput.isVisible` 为真，换行/连续输入/切换块后测试输入日志不含 `TextInput.clearClient` 或 `TextInput.hide`。
- **表格操作。** 在 `test/editor_focus_test.dart` 用例中先点单元格再点行号「1」再点「删除行」，确认删除的是第 1 行而不是最后一行；点顶部「列 2」再点「删除列」，确认焦点落到相邻列表头且键盘仍显示。
- **更新页定向回归。** 运行 `flutter test --no-pub test/update_page_test.dart test/update_controller_test.dart`：关于页不再出现单独「检查更新」行，点「SlipBook」进入 `UpdatePage`；`checking=true` 且无 `latest` 时仍显示可点的「在浏览器查看」，地址回退 `UpdateController.fallbackReleasePageUrl`。
- **撤销/重做。** `test/widget_test.dart` 的编辑页用例删除表格行、删除整表后点「撤销」，确认表格在编辑区恢复；`test/edit_history_test.dart` 覆盖连续输入合并与重做分支截断。
- **ARM64 发布包。** 运行 `pwsh -NoProfile -File scripts/verify.ps1 -BuildApk`，最后输出 `APK OK: arm64-v8a, <大小> MB, sha256=...`。需要模拟器包时运行 `pwsh -NoProfile -File scripts/verify.ps1 -BuildEmulator`，输出 `APK OK: x86_64, ...`。
- **Windows 构建。** 运行 `pwsh -NoProfile -File scripts/verify.ps1 -BuildWindows`，输出 `Built build\windows\x64\runner\Debug\slipbook.exe` 与 `VERIFY OK`。

## Gotchas

- `FocusNode.hasFocus == true` 不代表键盘连接存在：EditableText 被重建时可能已经清掉输入客户端，必须同时检查 `tester.testTextInput.isVisible`。
- 表格单元格依赖 `tester.testTextInput` 保持客户端；点单元格后要 `showKeyboard` 再发 `updateEditingValue`，不能用模拟器截图代替输入连接断言。
- 单元格的定位 key 是外层 `ValueKey('cell:r:行:列')` / `ValueKey('cell:h:列')`，测试取内部 `TextField` 要用 descendant；不要把 key 改回会随行列变化导致重建的写法。
- `flutter build apk` 不指定目标会产出包含三套 CPU 架构的通用包；本项目默认命令是 `--target-platform android-arm64`，模拟器另走 `android-x64`，并且后者会覆盖 `build/app/outputs/flutter-apk/app-release.apk`。
- `verify.mjs` 驱动的是旧版 WebView `web/` 页面，不能当作 Flutter 页面通过；Flutter 页面以 `flutter_app` 下的 `test/` 与 `scripts/verify.ps1` 为准。
- 安卓公共「下载/SlipBook备份」写入、卸载保留、系统分享 Intent 只能靠模拟器/真机运行验证；宿主测试通过只表示 Kotlin 已编译和桥接逻辑存在，不要写成真机已验证。
