# 命令失败复盘与执行前检查手册

- 日期：2026-12-26（持续追加）
- 适用范围：本仓库开发、构建、测试、ADB 调试、Git/Release、脚本执行
- **日常快速入口**：执行前看 §1「检查清单」；报错直接查 §2「高频错误速查表」；真机安装弹「允许安装」看 §3.4；Release 缺 `IntegrationTestPlugin` 看 §3.8.1；真机点击偏移看 §3.8.2。§0 / §3 其余统计为 2026-12-25–26 会话历史记录，平时不必通读。

## 0. 先说结论

本次会话共有 **984 次 bash 调用，其中 125 次被标记为失败（12.7%）**；另有 64 次其他工具调用失败（主要是 `apply_patch`）。

这 125 次 bash 失败里：

- **32 次（25.6%）不是真正的故障**：`grep` 没匹配、`ls/find` 探测不存在、管道最后一段非零、`tail` 提前关闭导致 `yes` 收到 SIGPIPE 等。这类只是“命令返回非零”，不代表环境坏了。
- **20 次是测试失败、14 次是静态检查未过**：多数是在开发过程中发现并修掉的真实代码/测试问题，属于有效反馈，不是环境坑。
- 真正最容易重复踩、最值得提前预防的是：**Windows/Git Bash 路径与引号、ADB 设备状态与安装签名、Flutter/Android 构建环境、测试挂起、Git 忽略规则与凭证超时**。

### 125 次 bash 失败分类

| 类别 | 次数 | 占比 | 典型现象 |
|---|---:|---:|---|
| 探针/无匹配/管道/非零退出（非真实故障） | 32 | 25.6% | `grep` 无结果、`ls/find` 探测不存在、管道末段退出 1/2、`yes \| ... \| tail` 返回 141 |
| Flutter 测试失败 | 20 | 16.0% | 断言不符、Hero tag 重复、控制器已 dispose、测试挂起、网络测试受测试绑定拦截 |
| ADB/设备/签名/安装 | 16 | 12.8% | 设备 offline/not found、多设备未指定 serial、端口不对、安装被拒、签名不一致、`adb` 不在 PATH |
| 超时/挂起/取消 | 15 | 12.0% | 全量测试 600s、组件测试不结束、`git push`/凭证助手卡住、启动 GUI 阻塞、`du`/`rm` 大目录超时 |
| Flutter analyze/静态检查未过 | 14 | 11.2% | API 版本不匹配、缺失导入、未使用导入/参数、废弃 API、依赖未解析 |
| Shell/引号/编码/路径转换/命令缺失 | 11 | 8.8% | 反斜杠被吞、Python/Node heredoc 转义、`wmic` 不存在、PowerShell 引号、`/sdcard` 被 MSYS 改写、`xargs` 崩溃 |
| Git/凭证/网络/API | 5 | 4.0% | `.gitignore` 误忽略源码目录、分支无 upstream、`origin/main` 尚未 fetch、GitHub API 403 限流、凭证输出解析失败 |
| Flutter/Android 构建环境 | 4 | 3.2% | Windows 未开 Developer Mode 导致插件符号链接失败、Kotlin 增量缓存关闭失败 |
| Windows C++ 编译 | 4 | 3.2% | `window_y` 未初始化、`C4819` 编码警告被当成错误 `C2220` |
| 脚本/数据/校验杂项 | 4 | 3.2% | 工具参数超过上限、图片裁剪越界、校验文件路径不对、Windows 不支持 `flutter screenshot` |

> 另外：`apply_patch` 266 次调用中失败 50 次；`todo_write` 失败 5 次；`call_tool` 因过期 `tool_ref` 失败 3 次。见第 5 节。

---

## 1. 每次执行命令前的检查清单

### 1.1 路径与 Shell

- [ ] 先确认当前目录和路径存在：`pwd`、`Test-Path`（PowerShell）或 `test -e` / `ls`，不要对不存在的路径直接 `grep -R`。
- [ ] 需要 PowerShell 语义（进程、服务、注册表、Windows 路径）时用 `pwsh -NoLogo -NoProfile -File script.ps1`，不要把复杂 PowerShell 塞进 `-Command '...'` 的多层引号里。
- [ ] 已确认 `wmic` 在新 Windows 上不可用，改用 `Get-CimInstance Win32_Process` 或 `Get-Process`。
- [ ] Git Bash 下访问 Android 设备路径时，给命令加 `MSYS_NO_PATHCONV=1`，例如：
  ```bash
  MSYS_NO_PATHCONV=1 adb -s "$SERIAL" shell uiautomator dump /sdcard/window.xml
  adb -s "$SERIAL" exec-out cat /sdcard/window.xml > ui.xml
  ```
  不要让 `/sdcard/window.xml` 被自动改写成 `C:/.../PortableGit/sdcard/window.xml`。
- [ ] `adb` 不在 PATH 时显式设置路径（`$ANDROID_HOME/platform-tools/adb.exe`），不要直接写 `adb` 赌环境。
- [ ] 大目录（`build/`、`.local/`、依赖缓存）不要用 Git Bash 的 `du -sh *` 或 `rm -rf` 全量扫；用 PowerShell 精确路径操作，或 `flutter clean`。

### 1.2 引号、反斜杠与脚本写法

- [ ] 复杂 Python / Node 逻辑写成临时脚本文件再执行，不用 `python - <<'PY'` / `node - <<'JS'` 塞多行代码。
- [ ] Windows 路径在 JS/Python 中优先用正斜杠或 `pathlib.Path(...).as_posix()`，不要手写 `replace('\\','/')` 这类容易在 heredoc 中被吞反斜杠的写法。
- [ ] Node 启动 Chrome 等 Windows 程序时，路径用 `C:/Program Files/...` 或 `String.raw`，避免 `\P`、`\G` 被当转义。
- [ ] 不要用 `grep -rl ... | xargs sed -i ...` 批量改大量文件；Git Bash 的 `xargs` 在本机出现过 `bc_ctl.arg_max >= LINE_MAX` 断言崩溃。改用 `rg -l` 配合 `while read` 或小批量文件，或直接用 `apply_patch`/脚本处理。
- [ ] 凭据相关脚本不要从 stdin 内联拼接 `git credential fill`；单独写脚本、设置超时，并确认退出码和输出后再解析；**任何情况下不打印 token/密码**。

### 1.3 探针与退出码

- [ ] 如果命令只是“查一下有没有”，用 `if` / `test` 包起来，别让 `grep`、`find`、`ls` 直接成为整条命令的最后一步：
  ```bash
  if grep -q "pattern" file; then echo found; else echo not-found; fi
  ```
- [ ] 不要用 `yes | sdkmanager ... | tail` 自动确认 SDK 许可；`tail` 关闭管道会让上游收到 SIGPIPE（退出 141），看起来像失败但安装实际已完成。
- [ ] 管道里多个检查时，明确哪个退出码才代表失败；不要把 `grep` 的“无匹配”与“路径不存在”混为一谈（前者通常 1，后者通常 2）。
- [ ] 重要命令加 `set -o pipefail`，但探针命令不要因为“未匹配”就让整条脚本失败。

### 1.4 超时与重试

- [ ] 所有可能等待的命令都加超时：`timeout 120 ...`、`curl --max-time`、`GIT_TERMINAL_PROMPT=0`。
- [ ] 不要在没有超时的情况下运行 `adb wait-for-device`、`git push`、`git credential fill`、`start "" exe`（Git Bash 下启动 GUI 可能阻塞）。
- [ ] 长任务放后台并读取输出，不要在前台死等；不要用固定 `sleep` 猜完成时间。
- [ ] **同一命令/同一方案最多尝试 3 次**；每次重试必须改变一个变量（清理缓存、换路径、换工具、加超时），超过 3 次就换方案或跳过并记录原因。

### 1.5 Flutter / Android / Windows 构建

- [ ] Windows 必须开启 **Developer Mode**，否则 Flutter 插件构建会报 `Building with plugins requires symlink support`。
- [ ] 先 `flutter pub get`，再 `flutter analyze`；`analysis_options.yaml` 的 `flutter_lints` 解析失败通常就是依赖未解析。
- [ ] 构建失败时不要只看 `| tail -3`；把完整日志写入文件再搜索 `error`、`FAILURE`、`C2737`、`C4819`、`C2220`、`Could not close incremental caches`。
- [ ] Windows C++ 文件（如 `win32_window.cpp`）统一用 UTF-8 保存；出现 `C4819` 时先处理文件编码（UTF-8 BOM 或 `/utf-8` 编译选项），否则中文注释可能触发 `C2220`（警告视为错误）。
- [ ] Android Gradle/Kotlin 报 `Could not close incremental caches` 时：
  1. 关闭其他正在跑的 Flutter/Gradle/IDE 构建；
  2. `flutter clean`；
  3. 用 PowerShell 删除 `flutter_app/build` 下相关缓存或整个 `build`；
  4. 停掉 Gradle daemon（`android/gradlew.bat --stop`）；
  5. 重新只跑一个构建。仍失败再考虑临时关闭 Kotlin 增量编译。
- [ ] 不要同时启动 Windows 与 Android 构建；串行执行，避免 Gradle/文件锁互相干扰。

### 1.6 测试

- [ ] 先跑单文件定向测试，通过后再跑全量：`flutter test test/xxx_test.dart --reporter expanded`。
- [ ] 组件测试不要无条件 `pumpAndSettle()`：页面有无限动画、持续进度条或未结束 Timer 时它会一直等。用有限次 `pump(Duration)` 或先关闭动画。
- [ ] 网络测试在 `TestWidgetsFlutterBinding` 下不会真正联网（默认返回 400）；用 mock client / 覆盖 `HttpOverrides`，不要依赖真实服务器。
- [ ] 多个 `FloatingActionButton` 同屏时给每个 `heroTag` 唯一值，否则测试会报 `multiple heroes share the same tag`。
- [ ] 控制器在弹窗/动画关闭后再 `dispose`，避免 `used after being disposed`。
- [ ] 测试挂起时先定位是哪一个测试文件/哪一个 `await`，不要反复重跑全量；两次仍挂起就缩小范围或跳过并记录。

### 1.7 Git、GitHub 与凭证

- [ ] `git add` 前先 `git status --short`；被 `.gitignore` 拦截时用 `git check-ignore -v <path>` 查是哪条规则，不要直接 `git add -f` 整个目录。
- [ ] 本仓库根 `.gitignore` 的 `data/` 会匹配到 `flutter_app/lib/data/`；需要跟踪该目录的新源码时，在 `flutter_app/.gitignore` 加否定规则（如 `!lib/data/` 及子路径），或只对明确的新文件使用 `git add -f`。
- [ ] 新分支没有 upstream 时先 `git branch --set-upstream-to=origin/main main`，或直接 `git pull origin main --ff-only`。
- [ ] 比较 `origin/main` 前先 `git fetch origin main`；本地还没有 `origin/main` 引用时，`git rev-parse main origin/main` 会直接报 `Needed a single revision`。
- [ ] GitHub API 未认证访问会 403 rate limit；发版/校验脚本优先复用已缓存的 release JSON，认证请求要用受控方式读取凭证，绝不把 token 写进命令、日志或文档。
- [ ] `git credential fill` 可能弹窗或卡住：用脚本 + 超时执行，解析前检查 `status` 和输出行；输出为空时直接停下并让用户重新登录，不重试同一方式。

### 1.8 ADB 与真机/模拟器

- [ ] 每次先 `adb devices -l` 确认真实 serial；多设备时**必须** `-s <serial>`，不能省略。
- [ ] MuMu 模拟器端口不一定是 `5555`（本次实际出现 `127.0.0.1:7555`、`127.0.0.1:16384`）；从 `adb devices -l` 读取，不要猜。
- [ ] 设备 `offline` 时先 `adb reconnect` 或重启模拟器；不要在 `offline` 状态反复 `adb install`。
- [ ] `INSTALL_FAILED_USER_RESTRICTED`：在手机上允许 USB 安装/确认弹窗，或改用模拟器。
- [ ] `INSTALL_FAILED_UPDATE_INCOMPATIBLE`：已安装包与当前 APK 签名不一致。**不要为了装上就静默卸载用户数据**；应使用原始 keystore 重新构建，或先备份并与用户确认后再卸载。
- [ ] 模拟器内 `ping` 不通不代表服务不可达；测试本机服务优先用 `adb reverse tcp:<port> tcp:<port>` 后访问 `127.0.0.1:<port>`。
- [ ] 小米/HyperOS 上 `adb install` 弹「允许安装」时，先查 `adb shell settings get global adb_install_need_confirm`（1=每次弹，0=静默），**不要先去怀疑 USB 调试开关**；机制与实测见 3.4。

---

## 2. 高频错误速查表

| 报错/现象 | 最可能原因 | 立即处理 |
|---|---|---|
| `Building with plugins requires symlink support` | Windows 未开 Developer Mode | 设置 → 开发者选项 → 开启开发人员模式，重开终端 |
| `Could not close incremental caches ... kotlin` | Gradle/Kotlin 增量缓存被占用或损坏 | 停其他构建 → `flutter clean` → PowerShell 删除 `build` → `gradlew --stop` → 重跑一次 |
| `error C2737: window_y 必须初始化 const 对象` | C++ 变量未初始化 | 初始化变量后重编；先看完整编译日志，不要只看 `tail -3` |
| `warning C4819` / `error C2220` | 源文件编码不是 UTF-8，警告被视为错误 | 保存为 UTF-8（必要时 BOM）或加 `/utf-8`；清理中文注释后重编 |
| `adb: device offline` / `device not found` | 模拟器未启动/端口不对/ADB server 状态异常 | `adb devices -l` → `adb reconnect` → 重启模拟器；MuMu 用实际端口（常见 7555） |
| `adb: more than one device/emulator` | 同时连接了真机和模拟器 | 所有命令加 `-s <serial>` |
| `INSTALL_FAILED_UPDATE_INCOMPATIBLE` | APK 签名与已安装版本不一致 | 用原始签名 keystore 重打；不要静默卸载用户数据 |
| `INSTALL_FAILED_USER_RESTRICTED` | 手机禁止 USB 安装/未确认 | 手机上允许安装，或改用模拟器 |
| `adb install` 弹出「允许安装」，但已开 USB 调试 +「通过 USB 安装应用」 | 小米/HyperOS 的 `adb_install_need_confirm=1`；这两个开关只放行权限，不控制确认页 | 查 `adb shell settings get global adb_install_need_confirm` 并置 0，见 3.4 |
| `INSTALL_FAILED_USER_RESTRICTED: Install canceled by user`（开关已是 0、包签名也对） | 流式安装（`install -r` / `install -t -r`）被小米安全中心判定成用户取消 | 改 `adb install --no-streaming -r`（先 push 再 `pm install`），实测 1.4s 成功；`flutter test/drive` 内部走流式安装，同样会卡在这里 |
| `cat: .../PortableGit/sdcard/window.xml` | Git Bash 把设备路径当成 Windows 路径 | 加 `MSYS_NO_PATHCONV=1`；用 `adb exec-out cat /sdcard/...` 或 `adb pull` |
| `adb: command not found` | PATH 没有 platform-tools | 用 `$ANDROID_HOME/platform-tools/adb.exe` 或显式加入 PATH |
| `Building with plugins ...` 后接 `Developer Mode` | 同 symlink 问题 | 开 Developer Mode 后重跑 |
| `The following paths are ignored by one of your .gitignore files` | `.gitignore` 规则误伤源码目录（如 `data/`） | `git check-ignore -v <path>`；加否定规则或精确 `git add -f` |
| `If you wish to set tracking information ...` | 当前分支无 upstream | `git branch --set-upstream-to=origin/main main` |
| `fatal: Needed a single revision` | `origin/main` 尚未 fetch 到本地 | 先 `git fetch origin main` 再比较 |
| `HTTP Error 403: rate limit exceeded` | GitHub API 匿名限流 | 等限流窗口或使用受控认证；复用缓存结果 |
| `git credential fill` 卡住/输出无 `password=` | 凭证助手弹窗或输入不完整 | 设置超时、用脚本文件调用、检查 status；失败就停止并让用户登录，不重试同一方式 |
| `Flutter test` 卡住 / `did not complete` | 测试里有无限动画、未完成 Timer、`pumpAndSettle` 等不到稳定 | 先单文件运行，改有限 `pump(Duration)`；两次仍挂起则跳过并记录 |
| `Multiple heroes ... default FloatingActionButton tag` | 同屏多个 FAB 使用默认 heroTag | 每个 FAB 指定唯一 `heroTag` |
| `A ... was used after being disposed` | 弹窗/动画尚未结束就 dispose 控制器 | 等路由/动画结束再 dispose，或延迟到下一帧 |
| `TestWidgetsFlutterBinding ... HTTP requests will return status code 400` | 测试环境默认拦截网络 | 注入 mock HTTP client，不要依赖真实网络 |
| `FilePicker.platform` / `allowMultiple` / `PlatformFile.size` undefined | 依赖包 API 与当前版本不一致 | 读实际安装版本源码/文档后再改，不要凭旧版 API 写 |
| `package:flutter/material.dart is deprecated` | Flutter 3.50 使用 `material_ui` | 改为 `package:material_ui/material_ui.dart` |
| `Failed to resolve package URI "package:flutter_lints/flutter.yaml"` | 依赖未解析或 `.dart_tool` 过期 | 先 `flutter pub get`，再 `flutter analyze` |
| `Error: INVALID_TOOL_ARGUMENTS: ... timeout must be <= 1200` | 工具参数超过上限 | 按 schema 把超时降到上限内，长任务放后台 |
| `Error: INVALID_PATCH ... Include a change and at least one original line` | patch hunk 只有上下文，没有 `-`/`+` 行 | 每个 hunk 至少包含一行增删；新文件改用 `write_file` |
| `Error: AMBIGUOUS_MATCH` | 待替换文本在文件中多处出现 | 增加唯一上下文行，或先读文件再精确匹配 |
| `Error: NO_MATCH` | 文件内容已变，仍按旧上下文打补丁 | 先 `read_file` 当前内容再重新生成 patch |
| `Unknown or expired tool_ref` | 工具引用过期 | 重新 `tool_search` 获取新 `tool_ref` 后在同一轮调用 |
| `MissingPluginException(No implementation found for method getAll on channel plugins.flutter.io/shared_preferences)`（Windows 启动失败页） | Windows 发布包 `app.so` 缺 Dart 插件注册，或平台插件不可用时启动未降级 | 跑 `flutter_app\scripts\check_windows_bundle.ps1`；清理 `.dart_tool\flutter_build` 与 `build\windows` 重新 `flutter pub get` + `flutter build windows --release`；启动 exe 冒烟，见 3.8.3 |
| `Screenshot not supported for Windows` | Flutter 桌面端不支持该命令 | 用集成测试或 Windows 截图方案，不要依赖 `flutter screenshot -d windows` |

---

## 3. 各类失败的根因与预防细则

### 3.1 探针/无匹配/管道/非零退出（32 次）

典型命令：`grep ... | head`、`ls ... 2>/dev/null`、`ps | grep slipbook`、`sed -n ...` 读取不存在的路径、`yes | sdkmanager ... | tail`。

**根因**：把“探测”写成了最后一条命令，Git Bash 的退出码代表最后一段；`grep` 无匹配返回 1、路径不存在返回 2、`tail` 提前退出导致上游 SIGPIPE 返回 141。这些被历史面板标记为失败，但实际没有故障。

**处理**：

- 先看输出内容是否已经满足目标，不要只看红色叉号。
- 把探针包在 `if` 中，或显式接收并判断退出码。
- SDK 许可/下载不要用 `yes | ... | tail`，改用 `sdkmanager --licenses` 或 `printf 'y\n'` 且避免 `tail` 截断。
- 大目录探测用 `Test-Path` / `test -e`，不要用 `grep -R` 扫不存在的目录。

### 3.2 Flutter 测试失败（20 次）

典型问题：

- 断言与实现不一致：API 错误文案、ZIP 导入数量、垃圾站标签筛选、Markdown 单换行。
- 组件异常：多个 FAB 共用默认 Hero tag、弹窗关闭后 controller 已 dispose、RawGestureDetector 构建异常。
- 网络测试：Flutter 测试绑定把所有 HTTP 请求变成 400，局域网测试出现 `FormatException: Unexpected end of input`。
- 挂起：组件测试 `did not complete`、全量测试超时；`template_flow_test.dart` 两次超时后按约定移除。

**处理**：

1. 先看第一个异常（不是最后一段汇总），按 `file:line` 定位。
2. 单文件、单测试运行，必要时 `--reporter expanded`。
3. 对网络、时间、随机数使用可注入依赖或 fake。
4. 测试挂起时检查未完成 Timer/动画；用 `pump(Duration)` 替代无限 `pumpAndSettle`。
5. 测试暴露的是真实 bug 就修代码；只是断言随需求变化才改测试，并在提交说明写清。

### 3.3 Flutter analyze/静态检查（14 次）

典型错误：依赖包 API 变化（`FilePicker.platform`、`allowMultiple`、`PlatformFile.size`）、旧 `flutter/material.dart` 导入、未使用导入/参数、`linkedFile`/`files` 未定义、`await` 用在非 async 函数、废弃 `onReorder`、`flutter_lints` 未解析。

**处理**：

- 改第三方 API 前先读 `pubspec.lock` 对应版本的实际源码，不凭记忆写。
- 先跑目标文件 `dart analyze lib/features/...`，再跑全量 `flutter analyze`。
- `flutter analyze` 对 `info/warning` 也可能返回退出码 1；要么全部清掉，要么明确忽略规则，不能把“有 warning”当成通过。
- 依赖解析失败先 `flutter pub get`。

### 3.4 ADB/设备/签名（16 次）

典型问题：

- `adb` 不在 PATH（127）。
- 多设备未指定 `-s`。
- `emulator-5554 offline`、`device not found`、MuMu 端口猜错（实际 7555/16384，不是 5555）。
- 真机安装被拒（`INSTALL_FAILED_USER_RESTRICTED`）。
- 签名不一致（`INSTALL_FAILED_UPDATE_INCOMPATIBLE`）。
- Git Bash 改写 `/sdcard` 路径。
- 模拟器内网络不可达。

**处理**：见 1.8 与速查表。尤其注意：**签名不一致时不要静默卸载旧包**，这会清掉用户数据；必须用原 keystore 重打或先备份并得到用户确认。

**adb install 弹「允许安装」的真实机制（2026-12-27 实测：小米平板 23043RP34C / Android 14）**

用户已开「USB 调试」和「允许通过 USB 安装应用」仍然弹窗，是因为这两个开关只负责**允许 adb 把安装请求递给系统**，管不到后面会不会再弹确认页。

- 小米/HyperOS 上决定弹不弹的是 `adb_install_need_confirm`：
  ```powershell
  & "$env:ANDROID_HOME\platform-tools\adb.exe" shell settings get global adb_install_need_confirm   # 1 = 每次弹，0 = 静默
  ```
- 不管是 1 还是 0，`pm` 都会在安装流程里走 `PackageManagerServiceImpl.verifyInstallFromShell` → `PmInjector.installVerify`，拉起 `com.miui.securitycenter/com.miui.permcenter.install.AdbInstallActivity`：
  - 为 **1**：这个 Activity 真正显示，停在「允许/拒绝」等你点，装不上就是等在这。
  - 为 **0**：Activity 照样被拉起，但立刻自行结束，屏幕上看不到，`adb install` 直接返回 `Success`。
- 实测证据（`adb_install_need_confirm=0`，一次 `adb install -r` 耗时 1.74s）：
  ```
  ActivityTaskManager: START ... cmp=com.miui.securitycenter/com.miui.permcenter.install.AdbInstallActivity ... callingPackage pm
  D PackageInstallerSession: Marking session 2139224769 as applied
  ```
  同一时间段 `dumpsys window` 的前台焦点没有变化，说明确认页确实没有显示出来。
- 另外两个相关开关是安装校验：`verifier_verify_adb_installs`、`package_verifier_enable`。三者都为 0 才是完整静默。
- 用户点一次「允许」只放行当次，**不会把开关改成永久**；要长期静默得改 `adb_install_need_confirm`（adb shell 有写权限），或者干脆别用文件管理器点 APK。
- 判断这次到底是 adb 装还是文件管理器装：
  ```powershell
  & "$env:ANDROID_HOME\platform-tools\adb.exe" shell dumpsys package com.slipbook.app | Select-String installerPackageName
  ```
  `null` = adb/shell 直接安装；带包名（如 `com.miui.packageinstaller`、`com.android.documentsui`）= 从文件管理器或商店点开的，那一定会走系统安装页。

### 3.5 超时/挂起（15 次）

典型：全量测试 600s、组件测试 120s 超时、`git push` 180s、`git credential fill` 60/120s、`start "" exe` 60s、`du -sh *` 120s、`rm -rf build` 60s、`template_flow_test` 300s。

**处理**：

- 把大操作拆小：单测试文件、精确路径清理、只构建一个平台。
- 所有等待类命令加超时，GUI 启动改用 PowerShell `Start-Process` 或集成测试，不在 Git Bash 里直接 `start`。
- Git 设置 `GIT_TERMINAL_PROMPT=0`，网络脚本加 `--max-time`；凭证助手卡住就停止，换受控方式或让用户重新认证。
- 同一方式连续失败 2 次就应怀疑方案，不要继续盲目重试；累计 3 次必须换方案或跳过并说明。

### 3.6 Shell/引号/编码（11 次）

典型：

- JS 中 `C:\Program Files\...` 的反斜杠丢失，变成 `C:Program FilesGoogle...`。
- Python heredoc 中 `'\'` 触发 `SyntaxError: unterminated string literal`。
- `reg query` 在 Git Bash 下报“无效语法”。
- `wmic` 在 Windows 不存在（127）。
- `pwsh -Command '...'` 内用 `\"`，参数解析成 `emulator.exe\"`。
- Git Bash 把 `/sdcard/...` 改写成本地路径。
- `xargs` 在 Git Bash 下触发 `bc_ctl.arg_max >= LINE_MAX` 断言并 core dump。
- Node 解析 `git credential fill` 输出时 `find` 返回 undefined，读取 `.slice` 崩溃。

**处理**：复杂脚本落文件；Windows 路径用 `/` 或 raw string；PowerShell 用脚本文件；Git Bash 设备路径加 `MSYS_NO_PATHCONV=1`；不要用 `xargs` 处理大量文件；解析外部输出前先检查退出码和空值。

### 3.7 Git/凭证/网络（5 次非超时）

- `.gitignore` 的 `data/` 规则误伤 `flutter_app/lib/data/`，`git add` 被拒。
- `main` 分支没有 upstream，`pull --ff-only` 失败。
- `origin/main` 尚未 fetch，`git rev-parse` 失败。
- GitHub API 匿名访问 403 rate limit。
- 凭证助手输出解析失败（后续还发生超时，归入超时类）。

**处理**：见 1.7。提交前先 `git status`、`git check-ignore -v`；不要用 `-f` 绕过整目录忽略；发布脚本中 API 调用加缓存和错误处理。

### 3.8 构建环境与 Windows C++（8 次）

- `Building with plugins requires symlink support` → 开 Developer Mode。
- Kotlin `Could not close incremental caches` → 清缓存、停 Gradle daemon、串行构建。
- `window_y` 未初始化 → C2737。
- `win32_window.cpp` 编码 → C4819，随后 C2220 把警告当错误。

**处理**：构建日志完整落盘再检索；不要用 `| tail -3` 隐藏第一条根因；Windows C++ 文件统一 UTF-8。

### 3.8.1 Release 构建报找不到 `IntegrationTestPlugin`（2026-12-28）

- 现象：`flutter build apk --release` 在 `:app:compileReleaseJavaWithJavac` 失败，`GeneratedPluginRegistrant.java:24` 找不到 `dev.flutter.plugins.integration_test.IntegrationTestPlugin`。
- 根因：`flutter_app/android/app/src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java` 是 `.gitignore` 的生成文件；跑过 `flutter test integration_test` 后它被写成含 `integration_test` 的 debug 版本，而 Flutter 3.50 在 release 构建时发现文件存在就不再重建。
- 处理：把该文件改写成只注册 release 依赖（filepicker / jni / jni_flutter / open_filex / package_info_plus / shared_preferences / sqflite / url_launcher），**不要直接删掉了事**——文件缺失时 Flutter 3.50 不会自动重建，打出来的 APK 没有插件注册，启动即闪退（崩溃栈 `libdartjni.so FindClassUnchecked`）。
- 判断方法：`adb logcat -b crash -d` 出现 `FindClassUnchecked` / 启动后前台立刻回到桌面，基本就是缺注册文件。

### 3.8.2 真机 `adb shell input tap` 点了没反应（2026-12-28）

- 现象：按 `adb exec-out screencap` 截图换算坐标点「我的 → 主题」，连点两次页面毫无变化，也没报错。
- 根因：截图是等比预览（2880×1800 显示成 1200×750，系数 2.4），目测换算有 10~20px 误差；该行实际 bounds 是 `[540,995][2340,1113]`，换算后 y=1111 距下沿只剩 2px，误差一偏就落到行外。列表滚动后同一行整体平移，旧坐标全部失效。
- 处理：交互前先取真实坐标，不要目测——
  - `adb shell uiautomator dump /sdcard/ui.xml` → `adb pull /sdcard/ui.xml`
  - Flutter 的文字在 `content-desc` 里（`text` 常为空），换行是 `&#10;`；取 `bounds="[x1,y1][x2,y2]"` 的中心点再做 tap。
- 判断方法：点完 dump 一次，若节点树没出现弹窗/新页面节点，就是没点中，别重复盲点同一个坐标。

### 3.8.3 Windows 发布包启动即「SlipBook启动失败 / MissingPluginException(shared_preferences)」（2026-12-30）

- 现象：更新到 8.7.0 Windows 版后启动只显示「SlipBook启动失败」，
  `MissingPluginException(No implementation found for method getAll on channel plugins.flutter.io/shared_preferences)`；8.6.0 及更早版本正常。
- 根因：8.7.0 的 Windows 发布包里 `data/app.so` 缺少 Dart 插件注册（生成的 `dart_plugin_registrant.dart` 没有编进 AOT 产物），`shared_preferences_windows` 等 Dart-only 插件未调用 `registerWith()`；在干净 worktree 重新 `flutter pub get` + `flutter build windows --release` 产物正常（`app.so` 可检索到 `SharedPreferencesWindows` / `FileSelectorWindows` / `registerWith`）。另外 `lib/main.dart` 原本把 `SharedPreferences.getInstance()` 的异常直接抛给整屏启动失败页，没有降级。
- 处理：
  1. 发布 Windows 包前跑 `flutter_app/scripts/check_windows_bundle.ps1`（`build_windows_installer.ps1` 已自动调用）：校验必需文件与 `app.so` 中 Dart 插件注册符号，缺失直接失败；不要复用旧 `build/` 或 `.dart_tool/flutter_build` 产物。
  2. 构建后必须真正启动一次 `build\windows\x64\runner\Release\slipbook.exe` 冒烟，确认进入主界面而不是启动失败页（仅「构建成功」不代表能启动）。
  3. 启动阶段单个插件/组件失败要降级：`main.dart` 的 `loadAppPreferences()` 在平台存储不可用时改用内存存储继续启动；数据目录走 `core/app_paths.dart` 的 `appSupportDirectory()`，`path_provider` 不可用时在 Windows 退回 `%APPDATA%\com.slipbook\slipbook`。
- 判断方法：`[System.Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes('data\app.so')).Contains('SharedPreferencesWindows')` 为 False 即缺注册；正常发布包为 True。

### 3.9 脚本/数据/校验杂项（4 次）

- 工具超时参数超过 1200 被拒绝。
- 图片裁剪区域超出实际高度，numpy 报 zero-size array。
- `sha256sum -c` 在错误工作目录执行，找不到 zip 文件。
- `flutter screenshot -d windows` 不支持 Windows。

**处理**：先检查图片尺寸/文件存在/工作目录；工具参数遵守 schema；平台不支持的命令直接换验证方式。

---

## 4. 推荐的安全命令模板

```bash
# 1) 只读探针，不让“无匹配”变成失败
if grep -q "pattern" file; then
  echo "found"
else
  echo "not-found"
fi

# 2) Git Bash 调用 adb 操作设备文件
export MSYS_NO_PATHCONV=1
SERIAL="$(adb devices -l | awk 'NR==2 {print $1}')"
[ -n "$SERIAL" ] || { echo "no device"; exit 1; }
adb -s "$SERIAL" shell uiautomator dump /sdcard/window.xml
adb -s "$SERIAL" exec-out cat /sdcard/window.xml > ui.xml

# 3) 查为什么路径被 git 忽略
git check-ignore -v flutter_app/lib/data/foo.dart

# 4) 分支跟踪与同步
git fetch origin main
git branch --set-upstream-to=origin/main main
git pull --ff-only

# 5) 定向测试（先单文件，再全量）
cd flutter_app
../.local/flutter-sdk/bin/flutter.bat test test/widget_test.dart --reporter expanded
```

```powershell
# 6) PowerShell 7 查进程（替代 wmic）
Get-CimInstance Win32_Process -Filter "Name='emulator.exe'" |
  Select-Object ProcessId, CommandLine
```

> 注意：模板中的 `$SERIAL` 要按实际 `adb devices -l` 结果选择；MuMu 常见端口是 7555 或 16384，不要写死 5555。

---

## 5. 非 bash 工具调用失败

### 5.1 `apply_patch`（50 次失败）

| 原因 | 次数 | 预防 |
|---|---:|---|
| hunk 只有上下文，缺少 `-`/`+` 变更行 | 27 | 每个 hunk 至少包含一行删除或新增；修改已有文件时保留上下文行 |
| 匹配到多处（`AMBIGUOUS_MATCH`） | 11 | 增加唯一上下文，或先 `read_file` 再生成 patch |
| 参数名/结构错误（传 `input` 而非 `patch` 等） | 7 | 调用前按 schema 使用 `patch` 字段 |
| 原文行已变化（`NO_MATCH`） | 4 | 改文件前先重读；失败后重新读当前内容 |
| 用 `apply_patch` 新建文件 | 1 | 新文件用 `write_file`，`apply_patch` 只更新已有文件 |

### 5.2 其他

- `todo_write` 5 次：`create` 不能带 `id`，且必须带 `task` 和 `status`；`update` 必须用 `todo_read` 里已有的 `id`。
- `call_tool` 3 次：`tool_ref` 过期，重新 `tool_search` 后在同一轮调用新引用。
- `report_execution_result` 1 次：`completed` 必须带 `criteria_evaluations`。
- `bash_output` 1 次：不要传 schema 不支持的 `timeout` 参数。
- `read_file` / `inspect_images` 文件不存在：先确认路径，再调用。

---

## 6. 失败后的固定处理流程

1. **先分类**：是探针无匹配、环境问题、代码/测试问题、网络/凭证问题，还是工具参数问题？
2. **探针无匹配**：确认输出已满足目标就直接继续，不重试。
3. **环境问题**：修环境（Developer Mode、ADB 设备/端口、Gradle 缓存、UTF-8 编码）后再跑；不要重复同一命令。
4. **代码/测试问题**：先看第一个异常和完整日志，修根因；单文件验证后再全量。
5. **网络/凭证问题**：加超时和非交互标志；失败 2 次后停止重试，换受控方式或请用户重新认证。
6. **同一方案最多 3 次**：每次重试必须改变一个变量；第 3 次仍失败就换方案或跳过，并在最终说明中写明。
7. **新增高频错误**：把“现象 → 根因 → 处理”补到本手册第 2 节速查表，避免下次重复。

---

## 7. 本次复盘未改动生产代码

本文件仅记录本次会话历史命令失败原因与预防措施；不包含任何 token、密码或用户数据。
