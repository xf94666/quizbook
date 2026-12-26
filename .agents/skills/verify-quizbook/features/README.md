# QuizBook verification map

This directory is the maintained source for verifying the user-facing behavior of QuizBook. Read this index before driving the app, then use the matching feature file as the recipe. Task types, mandatory checks per task type, regression sentinels, and the write-back rules for newly found issues are in [../checklists.md](../checklists.md) — read it first on any QuizBook task.

## Baseline preconditions

- The repository is checked out and `node --version` reports Node 22.
- Chrome is available at the default path (or pass `--chrome` / set `QUIZBOOK_VERIFY_CHROME`).
- Start a disposable web instance with `node .agents/skills/verify-quizbook/scripts/verify.mjs start --run <id>`. It uses an isolated data directory under `.local/verify-artifacts/quizbook/<id>/scratch/data`, `QUIZBOOK_INVITE=VERIFY123`, ports `18740` (app) and `19440` (CDP), and a **390x844 phone viewport** by default.
- Run `doctor --run <id>` and require every check to pass (including viewport/breakpoint checks) before driving.
- For any UI or Android task, run `device` first. A connected phone is preferred for APK checks; a connected tablet is only a tablet check and must not be reported as phone layout proof. See [android.md](./android.md).
- Never drive an instance that was not started by this verification run; never use the real `data/` directory or the user's real browser profile.
- For Android APK behavior, do not use the web helper as a substitute; follow [android.md](./android.md).

## Driving conventions

- Start every recipe from the baseline state unless its preconditions say otherwise.
- Drive through the real UI controls via the helper or documented user commands; do not write application data directly into `localStorage` as a shortcut.
- Treat every command and selector as literal. Keep quoted names and flags unchanged.
- Keep the default `390x844` phone viewport for UI verification. Use `--viewport desktop` only for a desktop-specific requirement; CSS switches to desktop at `900px`, so a desktop pass does not prove the phone layout.
- Run one default-port run at a time; give concurrent runs distinct ports.
- Always run `cleanup --run <id>` after a drive, including failed attempts. Do not remove proof artifacts during cleanup.

## Test design before driving a change

- Start from the user request: list every named entry point, the action, and the expected visible result.
- Cover the positive path; for saved data, reload and prove persistence; when the UI exposes an error/empty state, cover it; always check phone layout at `390x844`.
- Add an invariance check for adjacent existing flows that the change must not alter.
- If a requirement has a native-only entry, test it on the APK recipe; do not replace it with a browser path.
- If no recipe exists, drive ad hoc first, then add a feature file and extend `drive` so the next agent can rerun the proof.

## Proof and skip reporting

- Capture the user action and the resulting state, not only the final screen.
- UI proof includes a screenshot with app identity visible plus the visible result text.
- Mutation proof includes a second view after reload and a summary of persisted `localStorage` data.
- Action proof for refresh/retry controls confirms the request was actually sent again, not just that the modal still looks the same.
- Record the feature ID and entry point used with every artifact.
- Report an unreachable path with the attempted command and unmet precondition.
- Do not report a skipped entry point as verified through a different path. Browser tests must not claim Android-only behavior.

## Feature entry contract

Each feature file starts with an H1 title and one paragraph describing the user-visible behavior. It then uses exactly four H2 sections in this order.

1. `Sub-features` lists short IDs with one line for each behavior.
2. `How to get to it (user POV)` lists every user entry point.
3. `Driving it with <harness>` starts with `Preconditions:` and pairs each user action with an exact command and observable result.
4. `Gotchas` lists traps that can waste or invalidate a verification run.

Keep implementation details out of the map. Name only user paths, stable handles, required state, commands, and observable proof.

## Features

- [Server status and server entry points](./server.md) covers 我的 → 服务器状态, refresh proof, and the boundary between browser and native server-address UI across both interface generations (main login-page `#authServer`; multi-server modal management entry `#serverNewUrl`).
- [Android APK release check](./android.md) covers installing the exact packaged APK, checking version/signature, and driving native-only UI such as the login page server field.
- [Flutter app](./flutter.md) covers the Flutter rewrite (`flutter_app`): editor focus/IME connection, table editing, undo/redo, Markdown rendering, export/backup checks, and arm64/x86_64 Android builds via `flutter test` and `scripts/verify.ps1`.
- [Files](./files.md) covers creating a text material, saving it, and confirming persistence after reload.
- [Records](./records.md) covers creating a study record, saving it, and confirming persistence after reload.
- [Account](./account.md) covers account settings and registering a new account through the login/register page.