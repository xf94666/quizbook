# QuizBook verification map

This directory is the maintained source for verifying the user-facing behavior of QuizBook. Read this index before driving the app, then use the matching feature file as the recipe.

## Baseline preconditions

- The repository is checked out and `node --version` reports Node 22.
- Chrome is available at the default path (or pass `--chrome` / set `QUIZBOOK_VERIFY_CHROME`).
- Start a disposable web instance with `node .agents/skills/verify-quizbook/scripts/verify.mjs start --run <id>`. It uses an isolated data directory under `.local/verify-artifacts/quizbook/<id>/scratch/data`, `QUIZBOOK_INVITE=VERIFY123`, and ports `18740` (app) and `19440` (CDP).
- Run `doctor --run <id>` and require every check to pass before driving.
- Never drive an instance that was not started by this verification run; never use the real `data/` directory or the user's real browser profile.
- For Android APK behavior, do not use the web helper as a substitute; follow [android.md](./android.md).

## Driving conventions

- Start every recipe from the baseline state unless its preconditions say otherwise.
- Drive through the real UI controls via the helper or documented user commands; do not write application data directly into `localStorage` as a shortcut.
- Treat every command and selector as literal. Keep quoted names and flags unchanged.
- Run one default-port run at a time; give concurrent runs distinct ports.
- Always run `cleanup --run <id>` after a drive, including failed attempts. Do not remove proof artifacts during cleanup.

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

- [Server status and server entry points](./server.md) covers 我的 → 服务器状态, refresh proof, and the boundary between browser and native server-address UI.
- [Android APK release check](./android.md) covers installing the exact packaged APK, checking version/signature, and driving native-only UI such as the login page server field.
- [Files](./files.md) covers creating a text material, saving it, and confirming persistence after reload.
- [Records](./records.md) covers creating a study record, saving it, and confirming persistence after reload.
- [Account](./account.md) covers account settings and registering a new account through the login/register page.