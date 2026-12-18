# Server status and server entry points

Server status lets a user open 我的 → 服务器状态, check whether the current QuizBook server is online, see response/version/time/uptime, and request a fresh health check. Server-address entry points differ by shell: Android and Windows desktop login pages show a server-address field, while the ordinary browser build does not.

## Sub-features

- `server-status-open` opens the 服务器状态 modal from 我的.
- `server-status-online` shows 在线, response time, server version, server time, and uptime when `/api/v1/health` responds.
- `server-status-refresh` sends a new `/api/v1/health` request and keeps the modal open with updated status.
- `server-entry-web` in a plain browser there is no server-address field; requests go to the same origin serving the page.
- `server-entry-native` Android and Windows desktop login pages show `#authServer` for selecting the server.

## How to get to it (user POV)

- Open `我的`, then choose `服务器状态`.
- In the modal choose `重新检查` or `关闭`.
- For server-address entry: open `我的` → account card (`账号设置`) → `登录或注册` on Android or Windows desktop; the web browser hides that field.

## Driving it with verify-quizbook

Preconditions:

- A fresh web run is launched with the disposable server and `doctor --run <id>` passes.
- The run is in local mode (not logged in); 我的 still shows the `服务器状态` row.

- **Open 服务器状态.** Choose `我的`, then `服务器状态`. Run `node .agents/skills/verify-quizbook/scripts/verify.mjs click '[data-tab="me"]' --run <id>` and `node .agents/skills/verify-quizbook/scripts/verify.mjs click '[data-act="open-server-status"]' --run <id>`. The modal heading reads `服务器状态`, the badge reads `在线`, and it lists `响应耗时`, `服务器版本`, `服务器时间`, and `已运行`, with `关闭` and `重新检查` buttons.
- **Refresh.** Choose `重新检查`. Run `node .agents/skills/verify-quizbook/scripts/verify.mjs drive server --run <id>` (or click `[data-act="server-status-refresh"]` and observe the modal). A new `/api/v1/health` request is sent and the modal still shows `在线` with `重新检查`.
- **Close.** Choose `关闭`. Click `#modal [data-act="close-modal"]`; the 服务器状态 modal becomes hidden.
- **Proof.** The recipe writes `artifacts/server-before.png`, `artifacts/server-modal.png`, `artifacts/server-refreshed.png`, `artifacts/server.json`, and `artifacts/server.txt`; `server.json` reports `ok: true` and records the refreshed modal text (never credentials or tokens).
- **Native server-address entry.** The web browser build does not render `#authServer`; that is expected and is not proof about the APK. Verify the native login page with [android.md](./android.md).

## Gotchas

- Opening the modal is asynchronous; wait until `#modalBody` contains `服务器状态` and `在线` before reading it.
- A modal that still shows `在线` after clicking `重新检查` is insufficient proof by itself; confirm another `/api/v1/health` request was sent (the `drive server` recipe does this).
- Do not conclude “服务器地址写死/没有入口” from the browser build alone; the web build hides `#authServer` while native shells show it. Also check that the requested entry point actually exists where the user expects it before marking a requirement passed.
- Starting the disposable instance uses `QUIZBOOK_INVITE=VERIFY123`; do not reuse the user's real server data or credentials.