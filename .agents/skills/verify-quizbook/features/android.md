# Android APK release check

The Android app is a packaged WebView (`com.quizbook.local`) that loads bundled web assets through a native bridge. This recipe proves the exact APK artifact built from the target commit, including native-only UI that the browser build cannot show.

## Sub-features

- `apk-artifact-match` confirms the built APK version, signature certificate, and built-in server certificate match the target release.
- `apk-install` installs the APK over the existing app without losing user data, or reports the signing mismatch instead of silently reinstalling.
- `apk-launch` launches `com.quizbook.local/.MainActivity` and reaches the main tabs (`资料`/`记录`/`我的`).
- `apk-server-entry` opens 我的 → 账号设置 → 登录或注册 and checks the native server-address entry against the branch the APK was built from: main builds render the `服务器地址` field (`#authServer`) alongside `账号`/`密码`; multi-server builds have no address field on the login page and expose server add/switch in the 我的 → 服务器状态 modal (`#serverNewUrl`, 保存并连接, 连接/移除).
- `apk-server-status` opens 我的 → 服务器状态 and observes online/offline status; do not make this check with a browser page instead.

## How to get to it (user POV)

- Install the release APK on the Android device, open `资料与记录`, then use the bottom tabs `资料`, `记录`, `我的`.
- From `我的`, open the account card for `账号设置`, then `登录或注册`; `服务器状态` is on the `我的` page.
- Android system install prompts and first-run permissions are real user steps; do not bypass them with a test-only build.

## Driving it with adb and uiautomator

Preconditions:

- Run `node .agents/skills/verify-quizbook/scripts/verify.mjs device` first. Read its `classification`: an attached **phone** is preferred for APK checks; an attached **tablet** proves tablet behavior only and must not be reported as phone layout verification.
- Use the APK built from the target commit with the project's original release keystore; record `sha256sum <apk>` and run `apksigner verify --print-certs <apk>` agreeing with `.local/dev-local.md`.
- `adb devices` shows the device as `device` (unlocked, USB debugging authorized). Use `-s <serial>` when more than one device is attached.
- Local tool paths (adb, apksigner, keystore) are in `.local/dev-local.md`; do not copy device serials or keystore secrets into repository files or proof artifacts.

- **Choose the device honestly.** If only a tablet is connected, run functional/native checks on it and mark phone-device layout `未验证`; run the phone layout check with the default `390x844` web helper or a Pixel-class phone AVD. If you temporarily simulate phone size on a tablet with `adb shell wm size <WxH>` and `adb shell wm density <dpi>`, save the original output first, restore with `adb shell wm size reset` and `adb shell wm density reset` in a `finally` block, and report the result as simulated, not physical-phone verification.
- **Install and confirm version.** Run `adb install -r <apk>` and then `adb shell dumpsys package com.quizbook.local | Select-String versionName`. Installation succeeds; version matches `android/version.txt`. A signature mismatch (`INSTALL_FAILED_UPDATE_INCOMPATIBLE`, `-7`) means the wrong keystore was used—stop and report it.
- **Launch.** Run `adb shell am start -n com.quizbook.local/.MainActivity`. Dump the UI with `adb shell uiautomator dump /sdcard/quizbook-ui.xml` and `adb pull /sdcard/quizbook-ui.xml .local/verify-artifacts/android/launch.xml`. The visible text includes `资料`, `记录`, `我的`.
- **Open 我的 and 服务器状态.** Tap the center of the `我的` node found in the dump (do not hardcode coordinates; device resolution varies), then dump again. The page shows `服务器状态` and the account card. Tap `服务器状态`; the modal shows `服务器状态` with `在线` or `离线`, and `重新检查`/`关闭`.
- **Check native server-address entry.** Return to `我的` → account card → `登录或注册`, then dump again. First confirm which branch this APK came from:
  - **main build:** the XML contains the read-only prompt `服务器地址` field along with `账号`/`密码` inputs (IDs or text as rendered by the WebView). If only `账号`/`密码` appear on a main build, report the requirement failed; do not substitute a browser test.
  - **multi-server build:** the login page has no address field; instead open 我的 → 服务器状态 and verify the management block renders: `添加服务器地址` input (`#serverNewUrl`), `保存并连接`, and saved-server `连接`/`移除` actions. Do not flag the missing login-page address field as a regression on this generation.
- **Proof.** Save the APK SHA-256 and `apksigner` output, installation result, version line, UI dumps/screenshots, and the date/time under `.local/verify-artifacts/android/<run-id>/`. Do not save real account passwords or auth tokens.

## Gotchas

- Headless Chrome against a deployed web page is not APK proof: the APK loads bundled assets and native bridges, and the browser hides native-only fields.
- A tablet is not a phone proxy. Screen width in dp, not pixel resolution, decides the layout class: the helper reports `tablet` when the physical shortest side is at least `600dp`.
- If a `wm size` / `wm density` override is left active after a crash, `device` reports it; run `adb shell wm size reset` and `adb shell wm density reset` before any further layout check.
- `adb install -r` requires the same signing certificate as the installed app; never generate a new keystore in a fresh worktree.
- Do not reuse a stale APK from an older branch; rebuild from the exact commit being verified and compare its hash.
- `uiautomator dump` reports bounds in device pixels; tap node centers, not fixed raw numbers copied from another device.
- If a real account login is required and no disposable test credentials are available, record the login as `未验证` with the reason; do not inject tokens or claim success from a UI-structure check alone.