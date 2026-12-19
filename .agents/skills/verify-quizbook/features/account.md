# Account

Account lets a user open 账号设置 from the 我的 page, enter the login/register page, register a new account with an invite code, and land in the logged-in app.

## Sub-features

- `account-open-settings` opens the full-page 账号设置 from 我的.
- `account-open-auth` opens the 登录或注册 page from the local-mode account settings.
- `account-register` switches to register mode, submits username/password/password-confirmation/invite, and logs in.
- `account-session` stores the logged-in session and shows the account name in the app.

## How to get to it (user POV)

- Open the `我的` tab and choose the account card at the top (`账号设置`).
- Choose `登录或注册`, then the `注册` mode tab.
- Fill `账号`, `密码`, `确认密码`, and `邀请码` (when the server requires it), then choose `注册并登录`.

## Driving it with verify-quizbook

Preconditions:

- A fresh run is launched and `doctor --run <id>` passes.
- The run uses its disposable server with `QUIZBOOK_INVITE=VERIFY123`; the browser is still in local mode (not logged in).
- Start a new run for this feature; `drive account` expects the local-mode `open-auth` entry.

- **Open account settings.** Choose `我的`, then the account card. Run `node .agents/skills/verify-quizbook/scripts/verify.mjs click '[data-tab="me"]' --run <id>` and `node .agents/skills/verify-quizbook/scripts/verify.mjs click '.me-card[data-act="open-account-settings"]' --run <id>`. The page heading reads `账号设置` and shows `登录或注册`.
- **Open login/register.** Choose `登录或注册`. Run `node .agents/skills/verify-quizbook/scripts/verify.mjs click '[data-act="open-auth"]' --run <id>`. The page shows `#authName` and `#authPassword`.
- **Switch to register.** Choose `注册`. Run `node .agents/skills/verify-quizbook/scripts/verify.mjs click '[data-act="auth-mode"][data-mode="register"]' --run <id>`. The form shows `#authPassword2` and `#authInvite`.
- **Register.** Fill a generated username (`verify` + base36 suffix), password `Verify12345`, the same confirmation, and invite `VERIFY123`, then choose `注册并登录`. Run `node .agents/skills/verify-quizbook/scripts/verify.mjs drive account --run <id>`. The app leaves the auth screen, `localStorage['qb.auth']` contains the user name, and the account name is visible in the app.
- **Capture proof.** The recipe writes `artifacts/account-settings.png`, `artifacts/account-after.png`, `artifacts/account.json`, and `artifacts/account.txt`; `account.json` reports `ok: true` and the generated user name.

## Gotchas

- Usernames must be 3–20 characters, start with a letter, and contain only letters, digits, `_`, or `-`; passwords need 8–64 characters with at least one letter and one digit.
- The address-entry UI differs by generation and shell. On the main build, native/desktop shells show `#authServer` on the login page; on the multi-server build the login page has no address field at all (server add/switch lives in 我的 → 服务器状态, see [server.md](./server.md)). The plain web build hides the address field on both generations. Identify the checked branch/shell before asserting: a missing `#authServer` on multi-server, or a missing `#serverNewUrl` on main, is expected, not a bug. Check native fields with [android.md](./android.md), not by observing their absence in the browser.
- The invite code is required on a fresh data dir; use the run's `VERIFY123`.
- Never log or copy the auth token into artifacts; the recipe records only whether `qb.auth` exists and the user name.
- If the run is already logged in (for example after rerunning a drive), start a fresh run instead of clearing storage directly.