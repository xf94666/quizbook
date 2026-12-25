# 旧版数据导出与临时版发布

用于把旧 WebView 版（`com.quizbook.local`）的数据，交给新的 Flutter 版
（`com.quizbook.shijian`）导入。新版不能直接读旧版私有目录，所以中间用一次性 ZIP 过渡。

## 导出 ZIP 的结构

旧版「我的 → 导出全部数据」调用原生桥，在当前账号的 `docs/` 旁生成：

```
QuizBook-export-YYYYMMDD-HHmmss.zip
  data.json          当前账号的 localStorage 数据
  docs/              资料原件（包含 docs/trash/ 里的垃圾站原件）
```

`data.json` 只含当前账号的 `records`、`filesCache`、`trashCache`、`categories`、
`fileEdits`、`fileMarks` 等字段，不含登录 token。新版导入时按旧 id 去重，
不要把 token 或旧账号密码写进 ZIP。

Android 10 及以上写到公共 `下载/QuizBook/`，不需要存储权限；更老的系统写到
应用自己的外部下载目录，避免申请公共存储写权限。

## 构建临时版

前提：旧版包名保持 `com.quizbook.local`，签名密钥必须和手机上已安装版本一致。
换包名或换签名会导致不能覆盖安装；卸载重装会丢旧数据。

1. 同步版本号（至少这四处）：
   - `android/version.txt`
   - `README.md`
   - `server/server.js`
   - `web/js/app.js` 的 `appVersion()` 回退值
2. 用原始 keystore 构建，并校验证书指纹：

```powershell
pwsh -NoProfile -File android/build.ps1 `
  -Keystore '<原始 keystore 路径>' `
  -ExpectedCertSha256 '<安装包签名证书 SHA-256>'
```

产物：`android/dist/quizbook.apk`。`versionCode` 由 `android/build.ps1` 按
`major*10000 + minor*100 + patch` 生成，例如 `0.7.2` → `702`。

3. 验证：

```powershell
# versionName / versionCode / 包名
& "$env:ANDROID_HOME\build-tools\<版本>\aapt.exe" dump badging android/dist/quizbook.apk

# 覆盖安装（同签名、更高 versionCode）
adb install -r android/dist/quizbook.apk

# 旧版内点「我的 → 导出全部数据」，再检查 ZIP
adb shell ls -l /sdcard/Download/QuizBook
adb pull /sdcard/Download/QuizBook/<文件名>.zip
```

ZIP 必须能被普通解压工具打开，且 `data.json` 可解析；`docs/` 中的原件大小要和
旧库 `filesCache[].size` 对得上。

## GitHub Release 与旧版应用内更新

旧版 `Updater.java` 固定读取：

```
https://api.github.com/repos/xf94666/quizbook/releases/latest
```

它取最新 release 的 `tag_name`，把 tag 转成 versionCode，找 assets 里第一个
`.apk`，所以发布时必须满足：

- tag 形如 `v0.7.2`，且 `versionCode` 大于手机当前版本
- release 是正式发布，不能是 draft 或 prerelease
- 有名为 `quizbook.apk` 的 asset；文件名必须以 `.apk` 结尾
- 设为 latest（`make_latest=true`）

上传资产使用 GitHub Releases API；token 只从本机凭据读取，不写进命令输出或仓库。
可以直接复用 `.local/release-<版本>/create-release.mjs` 的模式：查重、创建 release、
删除同名旧 asset、上传新 asset，再用匿名 `GET /releases/latest` 验证。

发布后验证：

```bash
curl -s https://api.github.com/repos/xf94666/quizbook/releases/latest
```

确认 `tag_name`、`draft=false`、`prerelease=false`、资产大小和 `digest`。旧版
0.7.1 打开「我的 → 版本与更新 → 检查」应看到新版本，并走原有下载/安装流程；
覆盖安装后旧数据仍在，只是多了「导出全部数据」入口。

## 注意

- 临时发布只放 Android APK，不附带 Windows zip；旧 Windows 端不要跟着点更新。
- 不要把 `data.json` 里的账号 token 打进反馈、日志或发布说明。
- 发布前不要卸载旧 App；先导出并确认 ZIP 可读，再安装新版。
- 如果找不到原始签名密钥，无法覆盖安装旧版，只能走设备备份/手动提取，成本高得多。
