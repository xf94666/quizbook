---
name: verify-quizbook
description: "Drive and verify QuizBook like a user: launch an isolated local web instance, run doctor, exercise mapped flows (服务器状态/资料/记录/账号) and Android APK release checks, capture proof, and clean up. Use before claiming UI behavior works, reproducing a UI bug, or checking a release artifact."
---

# Verify QuizBook

Use this skill to prove QuizBook user-facing behavior through the real UI, not through internal setters or test-only endpoints. For the web/desktop page surface, the helper launches an isolated server and Chrome profile under `.local/verify-artifacts/quizbook/<run-id>/`, drives visible controls through Chrome DevTools Protocol, captures evidence, and stops only the processes it started.

The maintained feature recipes are in [features/README.md](./features/README.md).

## Surface boundary

- **Web/desktop page (this helper):** serves `web/` from an isolated `server/server.js` data directory. It proves browser-visible flows only.
- **Android packaged APK (separate artifact):** an installed APK loads bundled assets through the native shell and has native-only UI (for example the login page `服务器地址` field) and certificate pinning. Do not use this helper's headless Chrome result, a deployed web page, or a `localStorage` token injection to claim the APK works. Use [features/android.md](./features/android.md) with the exact APK built from the target commit.
- If a requirement mentions an entry point that is hidden in the web build (such as the native server-address field), report the web path as unavailable and verify it on Android/Windows instead. Never swap in a different entry point and mark the requirement verified.

## Launch

Run from the repository root with Node 22. Pick a unique run id for each verification run.

```powershell
node .agents/skills/verify-quizbook/scripts/verify.mjs start --run verify-files-1
```

The helper:

- starts `server/server.js` on `http://127.0.0.1:18740/` with `QUIZBOOK_DATA=.local/verify-artifacts/quizbook/<run-id>/scratch/data`, `QUIZBOOK_HOST=127.0.0.1`, `QUIZBOOK_INVITE=VERIFY123`, and `QUIZBOOK_NO_TLS=1`;
- starts headless Chrome on CDP port `19440` with its own profile under the same run directory;
- waits until the server answers `/api/v1/auth/status`, serves the QuizBook HTML, and the browser reaches `#view .top`;
- records the exact PIDs, ports, and paths in `<run-dir>/state.json` and points `latest.json` at this run.

Override ports with `--port` / `--cdp-port` or Chrome with `--chrome <path>` (or `QUIZBOOK_VERIFY_CHROME`). Run only one instance at a time unless you give every run distinct ports; the default ports are intentionally outside the regression tests' range.

Never point the helper at the real `data/` directory or a real user Chrome profile. Launch must succeed from an empty data directory.

## Doctor

Run this before driving whenever a launch was a while ago or anything looks off:

```powershell
node .agents/skills/verify-quizbook/scripts/verify.mjs doctor --run verify-files-1
```

It checks that the recorded server/Chrome PIDs are alive, the listening ports belong to those PIDs, `/api/v1/auth/status` and the app HTML respond, the page URL matches this run, the QuizBook view is present, and the page has no uncaught exceptions. It writes `artifacts/doctor.json` and exits non-zero on failure. If doctor fails, clean up and launch a fresh run rather than driving a half-broken instance.

## Drive

Use the helper's `drive` recipes for mapped web features:

```powershell
node .agents/skills/verify-quizbook/scripts/verify.mjs drive server --run verify-server-1
node .agents/skills/verify-quizbook/scripts/verify.mjs drive files --run verify-files-1
node .agents/skills/verify-quizbook/scripts/verify.mjs drive records --run verify-records-1
node .agents/skills/verify-quizbook/scripts/verify.mjs drive account --run verify-account-1
```

Each recipe exercises real UI controls through CDP, checks the visible result, and fails on any failed check or uncaught page error. `server` opens 我的 → 服务器状态, checks online/version/actions, confirms 重新检查 sends a fresh `/api/v1/health` request, and closes the modal. `files` and `records` save and reload to prove persistence. `account` registers through the real login/register form. Android release verification is in [features/android.md](./features/android.md), not in this browser helper.

For ad hoc diagnosis after `doctor` passes:

```powershell
node .agents/skills/verify-quizbook/scripts/verify.mjs text --run <id>
node .agents/skills/verify-quizbook/scripts/verify.mjs click '[data-act="new-paper"]' --run <id>
node .agents/skills/verify-quizbook/scripts/verify.mjs eval 'document.title' --run <id>
node .agents/skills/verify-quizbook/scripts/verify.mjs shot my-shot.png --run <id>
```

## Evidence

Every run writes proof to `.local/verify-artifacts/quizbook/<run-id>/artifacts/`:

- `<feature>.json` — checks, pass/fail state, runtime exceptions, test data used, and storage summary;
- `<feature>.txt` — visible page text after the flow;
- `<feature>-before.png` / `<feature>-after.png` or equivalent screenshots (for `server`: `server-before.png`, `server-modal.png`, `server-refreshed.png`);
- `doctor.json` — doctor checks and page identity;
- `cleanup.json` — which recorded processes stopped, whether scratch was removed, and whether artifacts still exist.

Proof standards:

- Exercise the real visible path and stable selectors, not internal test-only endpoints or setters. Do not inject `qb.auth`, `qb.local.v1`, or other application storage to skip login, configuration, or creation.
- Capture both the action state and the resulting state; for persistence, reload and observe the result again; for a refresh button, confirm a new request was sent.
- Confirm the side effect in `localStorage` (`qb.local.v1` for local data; `qb.auth` only for login state) alongside the UI.
- Never copy real credentials, tokens, user data, or screenshots from the user's real instance into proof. The helper's isolated data uses only generated test values.
- Artifacts must survive cleanup; a cleanup that deletes them fails verification.
- Report each requirement against its own entry point and artifact. If a path was not driven, say `未验证` with the reason; do not present partial coverage as full pass.

This skill proves user-facing behavior; it does not replace the repository's `tests/*.mjs` regression suite or GitHub Actions `verify`.

## Cleanup

Always clean up with the run id, including after a failed drive:

```powershell
node .agents/skills/verify-quizbook/scripts/verify.mjs cleanup --run verify-files-1
```

Cleanup stops only the recorded server and Chrome PIDs after checking their command lines belong to this run, removes only `<run-dir>/scratch/`, leaves `artifacts/` and `server.log`/`chrome.log` in place, and writes `cleanup.json`. It refuses to recursively remove a path other than the run's own `scratch/` directory. If you overrode ports or created a run manually, still stop only what you started; never kill processes by name.

## Helpers

The single helper is `scripts/verify.mjs`:

| Command | Purpose |
| --- | --- |
| `start [--run <id>] [--port N] [--cdp-port N] [--chrome <path>]` | Launch isolated server + headless Chrome and wait until usable |
| `doctor [--run <id>]` | Read-only health check; writes `artifacts/doctor.json` |
| `drive server\|files\|records\|account [--run <id>]` | Drive a mapped web feature and write proof |
| `text\|click\|eval\|shot [--run <id>]` | Ad hoc inspection/driving after doctor passes |
| `cleanup [--run <id>]` | Stop recorded PIDs, remove scratch, preserve artifacts |

If `--run` is omitted, commands use the run id in `.local/verify-artifacts/quizbook/latest.json`.