# Server status and server entry points

Server status lets a user open 我的 → 服务器状态, check whether the current QuizBook server is online, see response/version/time/uptime, and request a fresh health check. Server-address entry points differ both by shell (native/desktop vs plain browser) and by interface generation: the current main login page has a server-address field on native/desktop shells, while the multi-server build moves adding/switching/connecting servers into the 服务器状态 modal.

## Interface generations — identify before asserting

First decide which interface the checked build renders, then assert only what that interface exposes. Do not treat a missing field as a bug just because it exists on the other generation.

- **main (native/desktop shell):** the 登录或注册 page shows a `#authServer` 服务器地址 field; the plain browser build hides it. The 服务器状态 modal shows 在线/离线, 响应耗时, 服务器版本, 服务器时间, 已运行, plus 重新检查 and 关闭.
- **multi-server (`feature/multi-server`):** the 登录或注册 page has **no** server-address input; it only shows the current server (editable shells). Adding/switching/connecting/removing servers lives in the 我的 → 服务器状态 modal: `#serverNewUrl` 添加服务器地址 input, `[data-act="server-add-connect"]` 保存并连接, `[data-act="server-switch"]` 连接, `[data-act="server-remove"]` 移除. The modal still shows the same health status and 重新检查.
- **Plain browser build (both generations):** the web helper drives a plain browser; both address-entry sets are hidden by the web shell. Their absence in headless Chrome is expected and is not proof about the APK or desktop shell.

## Sub-features

- `server-status-open` opens the 服务器状态 modal from 我的.
- `server-status-online` shows 在线, response time, server version, server time, and uptime when `/api/v1/health` responds.
- `server-status-refresh` sends a new `/api/v1/health` request and keeps the modal open with updated status.
- `server-manage-entry` (multi-server, editable shell only) the modal renders `#serverNewUrl` and the 保存并连接 button; saved servers list shows 连接/移除 actions.
- `server-entry-web` in a plain browser there is no server-address field; requests go to the same origin serving the page.
- `server-entry-native` main native/desktop login pages show `#authServer`; multi-server native shells instead expose the modal management entry above.

## How to get to it (user POV)

- Open `我的`, then choose `服务器状态`.
- In the modal choose `重新检查` or `关闭`; on multi-server editable shells also add a server address, 保存并连接, or 连接/移除 a saved server.
- For the main native/desktop server-address entry: open `我的` → account card (`账号设置`) → `登录或注册`; the web browser hides that field. For multi-server, the equivalent entry is the modal management block, not the login page.

## Driving it with verify-quizbook

Preconditions:

- A fresh web run is launched with the disposable server and `doctor --run <id>` passes.
- The run is in local mode (not logged in); 我的 still shows the `服务器状态` row.

- **Open 服务器状态.** Choose `我的`, then `服务器状态`. Run `node .agents/skills/verify-quizbook/scripts/verify.mjs click '[data-tab="me"]' --run <id>` and `node .agents/skills/verify-quizbook/scripts/verify.mjs click '[data-act="open-server-status"]' --run <id>`. The modal heading reads `服务器状态`, the badge reads `在线`, and it lists `响应耗时`, `服务器版本`, `服务器时间`, and `已运行`, with `关闭` and `重新检查` buttons.
- **Identify the interface.** The `drive server` recipe snapshots the rendered DOM plus the shell flags (`window.Native.api` / `window.__QB_DESKTOP.desktop`) and records which generation is present: `.server-manage` / `#serverNewUrl` / `[data-act="server-add-connect"]` / `[data-act="server-switch"]` (multi-server), otherwise an editable native/desktop shell (main-native), otherwise the plain web shell (`web-hidden`). It does not require `#authServer` to exist while the 我的 page is open. On a multi-server editable shell it asserts the management entry renders; on any other shell it records the block as hidden by the shell, which is expected.
- **Refresh.** Choose `重新检查`. Run `node .agents/skills/verify-quizbook/scripts/verify.mjs drive server --run <id>` (or click `[data-act="server-status-refresh"]` and observe the modal). A new `/api/v1/health` request is sent and the modal still shows `在线` with `重新检查`.
- **Close.** Choose `关闭`. Click `#modal [data-act="close-modal"]`; the 服务器状态 modal becomes hidden.
- **Proof.** The recipe writes `artifacts/server-before.png`, `artifacts/server-modal.png`, `artifacts/server-refreshed.png`, `artifacts/server.json`, and `artifacts/server.txt`; `server.json` reports `ok: true`, records the detected interface (`interface`: `multi-server` / `main-native` / `web-hidden`), the DOM snapshot, and the refreshed modal text (never credentials or tokens).
- **Native server-address entry.** The web browser build does not render `#authServer`; that is expected and is not proof about the APK. Verify the native login page with [android.md](./android.md), checking the field against the branch the APK was built from.

## Gotchas

- Opening the modal is asynchronous; wait until `#modalBody` contains `服务器状态` and `在线` before reading it.
- A modal that still shows `在线` after clicking `重新检查` is insufficient proof by itself; confirm another `/api/v1/health` request was sent (the `drive server` recipe does this).
- Do not conclude “服务器地址写死/没有入口” from the browser build alone: the web build hides the address field on both generations, and the two generations place the address entry in different places. Confirm the requested entry point actually exists where the user expects it for the checked branch before marking a requirement passed.
- A multi-server APK/desktop build missing `#authServer` on the login page is not a regression; look for the management block in the 服务器状态 modal instead. Conversely, a main build missing `#serverNewUrl` is expected; do not ask for it.
- Starting the disposable instance uses `QUIZBOOK_INVITE=VERIFY123`; do not reuse the user's real server data or credentials.
