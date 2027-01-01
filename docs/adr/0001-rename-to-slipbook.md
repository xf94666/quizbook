# ADR 0001：全面更名为 SlipBook 并保留原 Android 签名身份

- 状态：Accepted
- 日期：2027-01-01
- 提交：`64a464b`

## 背景

项目原名 QuizBook / 拾笺，需要统一成更好记的英文名 SlipBook，并同步修改应用名称、包名、安装目录与安装器标识。改名不能破坏已有 Android 安装的覆盖升级能力。

## 决定

- 项目名与应用显示名改为 **SlipBook**。
- Android applicationId：`com.slipbook.app`。
- Windows 安装目录：`%LOCALAPPDATA%\Programs\SlipBook`；应用数据目录：`%APPDATA%\com.slipbook\SlipBook`。
- Windows 安装器使用新 AppId：`{BA4AB293-6248-4A0F-ADD0-863B9344A137}`。
- Android 发版继续使用本机原始签名 keystore；证书 DN 保留 `CN=QuizBook`，不因改名重建签名密钥。
- keystore 路径、别名与证书指纹只记录在 `.local/dev-local.md`，不写进仓库文档。

## 考虑过的替代方案

- 只改显示名，保留旧包名：用户可见名称与项目名不一致，长期混乱。
- 重新生成签名 keystore：会导致已安装用户无法覆盖升级，不采用。

## 后果

- Android 签名身份保持连续，已有用户可覆盖升级。
- 旧版 8.7.2 的本地数据需要先通过旧版「我的 → 导出全部数据」生成 ZIP，再在新版登录后导入；旧 id 去重导入，不携带 token。
- 后续维护者不要因为看到 DN 仍是 `CN=QuizBook` 就误以为改名未完成，也不要擅自重建 keystore。
