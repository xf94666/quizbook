---
name: verify-quizbook
description: "Drive and verify QuizBook like a user: launch an isolated local web instance in a 390x844 phone viewport, detect connected Android devices, run doctor, exercise mapped flows (服务器状态/资料/记录/账号), and verify Android APK release checks with proof. Use before claiming UI behavior works, reproducing a UI bug, or checking a release artifact."
---

# Verify QuizBook

Use this skill to prove QuizBook user-facing behavior through the real UI, not through internal setters or test-only endpoints. For the web/desktop page surface, the helper launches an isolated server and Chrome profile under `.local/verify-artifacts/quizbook/<run-id>/`, drives visible controls through Chrome DevTools Protocol, captures evidence, and stops only the processes it started.

The maintained feature recipes are in [features/README.md](./features/README.md).

## Auto-trigger and mandatory checklists

This skill is **auto-triggered** for any QuizBook change; the user does not need to call it explicitly. After reading `AGENTS.md` / `quizbook-dev`, read [checklists.md](./checklists.md) first: identify the task type from the changed paths, run that type's fixed commands, check its regression sentinels, and write any new or recurring problem back into `checklists.md` / `features/` before committing. `SKILL.md` explains how to drive the real UI and device; `checklists.md` defines what each task type must test, which old issues must be re-checked, and how findings are written back.

## Surface boundary

- **Flutter app (`flutter_app/**`):** use `checklists.md` §2.2 G and [features/flutter.md](./features/flutter.md). Flutter UI is verified with `flutter analyze`, `flutter test` (including `TestTextInput` focus/IME assertions), and `flutter_app/scripts/verify.ps1` for Android/Windows builds. This CDP/Chrome helper drives the legacy WebView page and must not be used as proof for Flutter UI.
- **Web/desktop page (this helper):** serves `web/` from an isolated `server/server.js` data directory. By default it emulates a **390x844 phone viewport** at DPR 2, because the primary product target is a phone. It proves browser-visible flows only. Pass `--viewport desktop` (1280x900) only when the task is desktop-specific; never use desktop width to claim the phone UI works.
- **Android packaged APK (separate artifact):** an installed APK loads bundled assets through the native shell and has native-only UI and certificate pinning. The native server entry differs by branch: main builds show a login-page `服务器地址` field (`#authServer`); multi-server builds move server add/switch into the 我的 → 服务器状态 modal (`#serverNewUrl` and related actions). Do not use this helper's headless Chrome result, a deployed web page, or a `localStorage` token injection to claim the APK works. Use [features/android.md](./features/android.md) with the exact APK built from the target commit.
- If a requirement mentions an entry point that is hidden in the web build (such as the native server-address field), report the web path as unavailable and verify it on Android/Windows instead. Never swap in a different entry point and mark the requirement verified. When comparing against a native build, first identify its branch/generation so a generation-specific missing field is not misreported as a bug.

## Launch

Run from the repository root with Node 22. Pick a unique run id for each verification run.

```powershell
node .agents/skills/verify-quizbook/scripts/verify.mjs start --run verify-files-1
```

The helper:

- starts `server/server.js` on `http://127.0.0.1:18740/` with `QUIZBOOK_DATA=.local/verify-artifacts/quizbook/<run-id>/scratch/data`, `QUIZBOOK_HOST=127.0.0.1`, `QUIZBOOK_INVITE=VERIFY123`, and `QUIZBOOK_NO_TLS=1`;
- starts headless Chrome on CDP port `19440` with its own profile under the same run directory and applies the phone viewport through CDP emulation;
- waits until the server answers `/api/v1/auth/status`, serves the QuizBook HTML, and the browser reaches `#view .top`;
- detects a connected Android device with `adb` and records its model, phone/tablet class, screen dp, and installed QuizBook version in `state.json` (if available);
- records the exact PIDs, ports, paths, and viewport target in `<run-dir>/state.json` and points `latest.json` at this run.

Override ports with `--port` / `--cdp-port`, Chrome with `--chrome <path>` (or `QUIZBOOK_VERIFY_CHROME`), and viewport with `--viewport phone` (default 390x844), `--viewport desktop` (1280x900), or `--viewport WIDTHxHEIGHT`. Run only one instance at a time unless you give every run distinct ports; the default ports are intentionally outside the regression tests' range.

Never point the helper at the real `data/` directory or a real user Chrome profile. Launch must succeed from an empty data directory.

## Device and layout

Run `device` first for any UI or Android task, before choosing a verification path:

```powershell
node .agents/skills/verify-quizbook/scripts/verify.mjs device
```

It uses `adb` from `--adb`, `QUIZBOOK_ADB`, `ANDROID_HOME`, or `ANDROID_SDK_ROOT`, selects the only authorized device (or `--serial` when several are attached), and reports `phone` vs `tablet` from physical dp (`shortest side < 600dp` is a phone). It writes `.local/verify-artifacts/quizbook/device.json` and never stores the device serial.

- **Connected phone + Android touched:** build and install the APK from the exact target commit and run [features/android.md](./features/android.md) on that phone. Do not replace this with browser results.
- **Connected tablet only:** use it for tablet functional/native checks only. A tablet does **not** prove phone layout and must never be reported as phone verification. Use the default 390x844 web viewport for phone layout checks, or a phone AVD/device when an APK-level phone check is required.
- **No phone device but need APK-level layout:** create/use a Pixel-class phone AVD, or as a last resort temporarily override the tablet with `adb shell wm size <WxH>` and `adb shell wm density <dpi>`. Record the original `wm size` / `wm density` output first and always restore with `adb shell wm size reset` and `adb shell wm density reset` in a `finally` block; label the result as simulated phone size, not a physical phone.
- **Desktop-specific change:** use `--viewport desktop` only for that task; keep phone layout checks on the default viewport. Web CSS switches to the desktop layout at `900px`, so 1280px-wide results say nothing about phone layout.

## Doctor

Run this before driving whenever a launch was a while ago or anything looks off:

```powershell
node .agents/skills/verify-quizbook/scripts/verify.mjs doctor --run verify-files-1
```

It checks that the recorded server/Chrome PIDs are alive, the listening ports belong to those PIDs, `/api/v1/auth/status` and the app HTML respond, the page URL matches this run, the QuizBook view is present, the actual `window.innerWidth`/`innerHeight` and mobile/desktop breakpoint match the run's viewport target, and the page has no uncaught exceptions. It writes `artifacts/doctor.json` (including the detected Android device summary) and exits non-zero on failure. If doctor fails, clean up and launch a fresh run rather than driving a half-broken instance.

## Drive

Before driving a changed feature, design the check from the user requirement, not from the implementation:

1. Write the user-visible action and expected result in one line; list every entry point the user named.
2. Cover the positive path, persistence after reload when data is saved, a negative/empty/error path when the UI exposes one, and phone layout at 390x844.
3. Add an invariance assertion for nearby existing behavior you did not mean to change.
4. If no recipe exists, drive it ad hoc with `click`/`eval`/`shot`, then codify the path as a feature file and `drive` recipe. Do not verify only the most convenient entry point.

Use the helper's `drive` recipes for mapped web features:

```powershell
node .agents/skills/verify-quizbook/scripts/verify.mjs drive server --run verify-server-1
node .agents/skills/verify-quizbook/scripts/verify.mjs drive files --run verify-files-1
node .agents/skills/verify-quizbook/scripts/verify.mjs drive records --run verify-records-1
node .agents/skills/verify-quizbook/scripts/verify.mjs drive account --run verify-account-1
```

Each recipe exercises real UI controls through CDP, checks the visible result and that the viewport stayed at its target, and fails on any failed check or uncaught page error. `server` opens 我的 → 服务器状态, checks online/version/actions, snapshots which interface generation renders (main native `#authServer`, multi-server modal management entry, or plain web shell), confirms 重新检查 sends a fresh `/api/v1/health` request, and closes the modal. `files` and `records` save and reload to prove persistence. `account` registers through the real login/register form. Android release verification is in [features/android.md](./features/android.md), not in this browser helper.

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
- `doctor.json` — doctor checks, page identity, viewport target, and Android device summary;
- `device.json` — `device` command output (model, class, screen dp, installed app version; no serial);
- `cleanup.json` — which recorded processes stopped, whether scratch was removed, and whether artifacts still exist.

Proof standards:

- Exercise the real visible path and stable selectors, not internal test-only endpoints or setters. Do not inject `qb.auth`, `qb.local.v1`, or other application storage to skip login, configuration, or creation.
- Capture both the action state and the resulting state; for persistence, reload and observe the result again; for a refresh button, confirm a new request was sent.
- Confirm the side effect in `localStorage` (`qb.local.v1` for local data; `qb.auth` only for login state) alongside the UI.
- Never copy real credentials, tokens, user data, or screenshots from the user's real instance into proof. The helper's isolated data uses only generated test values.
- Artifacts must survive cleanup; a cleanup that deletes them fails verification.
- Report each requirement against its own entry point and artifact. If a path was not driven, say `未验证` with the reason; do not present partial coverage as full pass.

This skill proves user-facing behavior; it does not replace the repository's `tests/*.mjs` regression suite or GitHub Actions `verify`.

## Companion skills

When installed, use `poteto-mode` for the overall verified workflow, `matt-tdd` / `poteto-tdd` for test design, `systematic-debugging` before proposing a bug fix, `interrogate` for adversarial review, and `verification-before-completion` before any completion claim. They are generic methods; this skill stays authoritative for QuizBook entry points, phone/tablet classification, APK rules, and proof locations.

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
| `start [--run <id>] [--port N] [--cdp-port N] [--viewport phone\|desktop\|WIDTHxHEIGHT] [--chrome <path>]` | Launch isolated server + headless Chrome in the target viewport (default phone 390x844) and detect Android devices |
| `doctor [--run <id>]` | Read-only health check including viewport/breakpoint; writes `artifacts/doctor.json` |
| `drive server\|files\|records\|account [--run <id>]` | Drive a mapped web feature and write proof |
| `device [--serial <serial>] [--adb <path>]` | Detect attached Android device, classify phone/tablet, report app version; writes `device.json` |
| `text\|click\|eval\|shot [--run <id>]` | Ad hoc inspection/driving after doctor passes |
| `cleanup [--run <id>]` | Stop recorded PIDs, remove scratch, preserve artifacts |

If `--run` is omitted, commands use the run id in `.local/verify-artifacts/quizbook/latest.json`.