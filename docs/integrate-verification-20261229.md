# 待合并分支集成回归与模拟器验收（2026-12-29）

集成分支：`integrate/pending-20261229`（从 `origin/main` 切出，版本号保持 8.6.0 未改）。

本文件记录“把尚未合并的有效分支合到一起后”的整体回归结果，以及在本机 Android 模拟器上用正式签名 release 包真实点击、留下的截图证据。它补充 [`docs/p1-batch-20261229.md`](p1-batch-20261229.md) 的 Widget 视口验收，后者保留 #23–#26 的分项设计说明。

## 一、本次合入范围

| 来源分支 | 内容 | 合入结果 |
| --- | --- | --- |
| `feat/p1-batch` | #23 三点菜单统一、#24 目录改抽屉/宽屏右栏、#25 工具栏插入本设备文档内部链接、#26 编辑页图标优先 | 无冲突合入，含上一轮 Widget 验收截图与文档 |
| `fix/update-about-entry` | #19 关于页「拾笺」版本行直接进检查更新；「在浏览器查看」在检查中/失败时也常驻；#19–#22 反馈记录 | 合入；`feedback-status.md`、`feedback-details.md` 冲突已按双方内容合并 |
| `fix/b22-desktop-shell` | B22 首版：Windows 最小窗口 900×600、桌面宽屏顶部菜单栏 | 合入；文档冲突已合并 |
| `chore/remove-legacy-web` | 删除旧根 `web/`、`android/`、`windows/` 及旧脚本/测试，`server/server.js` 兜底版本改为 `0.7.2` | 无冲突合入 |

未合入的旧文档分支：`docs/toc-menu-analysis`、`docs/feedback-status-20261229`（对应旧 PR #51）。两者的状态内容已被 `main` 上的状态总表重构和 `feat/p1-batch` 的分析/验收取代，合回去会把旧状态表写回 `main`。

## 二、整体回归结果

| 检查 | 命令 | 结果 |
| --- | --- | --- |
| Flutter 静态分析 | `flutter analyze --no-pub` | `No issues found!`（0 issues） |
| Flutter 全量测试 | `flutter test --no-pub` | `+199 ~5: All tests passed!`（199 通过、5 跳过；含 B22 桌面菜单、#19、#23–#26 测试） |
| Android release 构建 | `flutter build apk --release --target-platform android-x64` | 成功，x86_64 release 签名包，约 25.04 MB |
| 模拟器安装升级 | `flutter_app/scripts/install_android.ps1`（指定模拟器） | `INSTALL OK`；从 8.5.1 覆盖安装保留原有 6 条演示数据，包版本 `8.6.0 (80600)`，启动无 FATAL/ANR |
| 真实点击验收 | 见下方截图 | #19、#23、#24、#25、#26 主路径全部通过 |
| 服务端回归 | 保留的 13 个 `tests/*-test.mjs` | 13/13 退出码 0（含账号、安全、反馈、同步、桌面更新等） |

测试环境：本机 Android 13（API 33）x86_64 模拟器，1080×2400 / density 420（竖屏 411×914dp，横屏宽 914dp 触发宽屏目录栏）。它是模拟器证据，不等同于小米平板/真机验收。

> 构建备注：`flutter build apk --release --no-pub` 不会在 releaseMode 下重生成插件注册文件，若此前 `pub get` 生成的注册文件包含仅 dev 依赖的 `integration_test`，安装后会启动崩溃（`ClassNotFoundException: GeneratedPluginRegistrant`）。release 构建不要带 `--no-pub`，让 Flutter 在 releaseMode 重新生成注册文件即可。本轮已实测并保留此处理方式。

## 三、#23 三个点菜单统一

列表卡片、详情页、编辑页已有条目都使用同一套动作顺序；详情页在产生历史后出现「编辑历史」，编辑页已有条目额外保留「存为模板」。

列表卡片「更多」：置顶、编辑、分享、复制全文、删除。

![列表卡片更多菜单](assets/emulator-20261229/01-list-more-menu.png)

详情页「更多」：置顶、编辑、分享、复制全文、编辑历史、删除（底部可见刚插入的内链）。

![详情页更多菜单](assets/emulator-20261229/02-detail-more-menu.png)

编辑页「更多」：置顶、分享、复制全文、编辑历史、存为模板、删除；不再只有编辑页自己的一套动作。

![编辑页更多菜单](assets/emulator-20261229/16-editor-more-menu.png)

## 四、#24 目录随时可达：手机右侧抽屉 + 宽屏常驻右栏

顶部内联目录卡已移除。正文滚到中后段后顶栏目录图标仍在，打开的是右侧抽屉「目录 · 17」，长目录在抽屉内独立滚动。

![手机详情页右侧目录抽屉](assets/emulator-20261229/03-detail-toc-drawer.png)

点击「章节 10」跳到正文中段；此时顶栏目录按钮仍可见，可再次打开。

![目录跳转到章节 10 后](assets/emulator-20261229/04-detail-toc-jump.png)

在中段重新打开抽屉，仍可继续跳转。

![正文中段重新打开目录抽屉](assets/emulator-20261229/05-detail-toc-reopen-mid.png)

横屏宽 914dp（≥900）时目录固定为右侧常驻栏，不遮挡正文也不消失。

![宽屏右侧常驻目录栏](assets/emulator-20261229/15-wide-toc-rail-landscape.png)

## 五、#25 工具栏插入本设备文档内部链接

编辑页底部工具栏「更多」新增「插入文档」。

![工具栏更多中的插入文档](assets/emulator-20261229/08-toolbar-more.png)

选择页支持搜索（标题/正文/分类/标签）和分类筛选（全部/学习…），自动排除正在编辑的当前条目。

![插入文档选择页](assets/emulator-20261229/09-doc-link-picker.png)

搜索「B19」命中 3 篇。

![搜索 B19 筛选结果](assets/emulator-20261229/10-doc-link-picker-search.png)

选中后在原文光标处插入 `[B19 复杂正文复制演示](shijian-entry://demo-b19-rich)`。

![编辑页插入内部链接后](assets/emulator-20261229/11-editor-link-inserted.png)

保存返回详情页后渲染为可点链接。

![详情页正文中的内部链接](assets/emulator-20261229/12-detail-internal-link.png)

点击链接跳转到目标条目「B19 复杂正文复制演示」，返回可回来。边界仍为增量内部链接：不改数据库、不迁移旧 `linkedFileIds`、不停用「关联资料」、不携带目标条目随分享包发送。

![点击内部链接进入目标条目](assets/emulator-20261229/13-link-target.png)

## 六、#26 编辑页图标优先

编辑页顶栏只保留图标：更多、渲染/原文切换、保存对勾；无可见「原文/渲染」「保存」文字。无障碍 tooltip 分别为「切换到原文 / 切回渲染」「保存」，原文态用浅色选中底标识，保存保留强调色。

渲染态：

![编辑页渲染态图标按钮](assets/emulator-20261229/06-editor-icons-render.png)

原文态（代码图标高亮 + 底部工具栏）：

![编辑页原文态图标按钮](assets/emulator-20261229/07-editor-icons-source.png)

## 七、#19 关于入口与检查更新

「我的 → 关于 → 拾笺 8.6.0」行直接进入标题为「检查更新」的页面，不再有单独的「关于第一项 + 检查更新第二项」。检查更新时「在浏览器查看」按钮常驻右侧；本模拟器无外网，因此截图停在失败提示态，该状态下「重新检查」与「在浏览器查看」仍并排可点。

![检查更新页（无外网失败态）](assets/emulator-20261229/14-update-page.png)

检查进行中按钮常驻由 `test/update_page_test.dart` 的 widget 测试覆盖（无外网环境无法截到真实的检查中状态）。

## 八、B22 与旧代码清理的验证边界

- B22（Windows 最小窗口 + 顶部菜单栏）本轮由 `flutter test --no-pub` 中的桌面菜单 widget 测试覆盖，未在本轮重新打 Windows release 包并启动实点；原 `fix/b22-desktop-shell` 分支记录已有 Windows Release 实机验收。合并后仍需在 Windows 桌面版确认一次菜单栏与 900×600 最小窗口。
- `chore/remove-legacy-web` 删除旧 WebView/旧前端代码后，当前保留的 13 个 `tests/*-test.mjs` 服务端回归脚本全部退出码 0（账号密码、管理后台、auth-center 后端/前端守卫/测试、OAuth、桌面更新、反馈与反馈 CLI、健康检查、安全、shadow-auth、同步），未发现旧代码清理导致的服务端回归。

## 九、本轮观察到但未修的问题

- #19 检查更新失败卡片直接把 `ClientException with SocketException ... uri=...` 原始异常文本展示给用户（见 `14-update-page.png`），属于错误文案友好度问题，不在本次修复范围，建议后续换成简短中文提示并把详细错误留在日志。
- #20 运行日志倒序、#21 非 Markdown 空正文提示、#22 备份位置说明仍为 ⬜ 未开工，见 `feedback-status.md`。
