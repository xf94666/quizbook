# Records

Records lets a user create a study record from the 记录 page, save a title and body, and confirm the record survives a reload.

## Sub-features

- `records-open-editor` opens the full-screen new-record editor from the 记录 page.
- `records-save` saves the title and body as a local record.
- `records-persist` keeps the record visible after reload and in local storage.

## How to get to it (user POV)

- Open the `记录` tab and choose the bottom-right `＋` (`新建记录`) button, or `写第一条记录` in the empty state.
- Fill the optional title and required body, then choose `保存`.

## Driving it with verify-quizbook

Preconditions:

- A fresh run is launched and `doctor --run <id>` passes.
- No record has the generated verification title/content.

- **Open editor.** Choose `记录`, then `新建记录`. Run `node .agents/skills/verify-quizbook/scripts/verify.mjs click '[data-tab="records"]' --run <id>` and `node .agents/skills/verify-quizbook/scripts/verify.mjs click '[data-act="new-record"]' --run <id>`. The editor shows `#recordTitle` and `#recordText`.
- **Enter content.** Set title `验证记录 <run-id>` and body `记录内容：<run-id>，用于确认保存后仍然存在。` through the recipe or `eval`/CDP fill. The character counter updates.
- **Save.** Choose `保存`. Run `node .agents/skills/verify-quizbook/scripts/verify.mjs drive records --run <id>`. The editor closes and the 记录 list shows the saved content.
- **Confirm persistence.** Reload the page, return to the `记录` tab, and read the list again. The record is still present and `localStorage['qb.local.v1']` contains its title in `records`.
- **Capture proof.** The recipe writes `artifacts/records-before.png`, `artifacts/records-after.png`, `artifacts/records.json`, and `artifacts/records.txt`; `records.json` reports `ok: true`.

## Gotchas

- A record requires non-empty body text; the title is optional, so always assert on the body snippet, not only the title.
- The body may be truncated with an ellipsis in the list card; assert on a short substring unique to the run id.
- A save toast or editor close is not proof; require the list card after reload plus the local-storage summary.
- If `records` is driven after `files` in the same run, the data dir is shared and both records coexist; for a clean count, start a fresh run.