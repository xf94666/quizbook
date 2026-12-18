# Files

Files lets a user create a new text material from the 资料 page, save it to the local library, and see the saved card again after returning to or reloading the app.

## Sub-features

- `files-open-editor` opens the full-screen new-material editor from the 资料 page.
- `files-text-mode` switches the editor from upload-file mode to writing text.
- `files-save` saves a named text material into the local library.
- `files-persist` keeps the material visible after a page reload and in local storage.

## How to get to it (user POV)

- Open the `资料` tab and choose the bottom-right `＋` (`新建资料`) button, or `新建第一份资料` in the empty state.
- In the editor choose `写文本`, fill `名称` and the body, then choose `保存`.

## Driving it with verify-quizbook

Preconditions:

- A fresh run is launched and `doctor --run <id>` passes.
- The data directory is empty, so the 资料 page shows the empty state.

- **Open editor.** Choose `资料`, then `新建资料`. Run `node .agents/skills/verify-quizbook/scripts/verify.mjs click '[data-act="new-paper"]' --run <id>`. The editor shows `#paperName` and the two kind cards.
- **Switch to text.** Choose `写文本`. Run `node .agents/skills/verify-quizbook/scripts/verify.mjs click '[data-act="paper-kind"][data-kind="text"]' --run <id>`. The `#paperText` textarea becomes visible.
- **Enter content.** Fill the name and body. Run `node .agents/skills/verify-quizbook/scripts/verify.mjs eval '(document.querySelector("#paperName").value="验证资料", true)' --run <id>` and the equivalent fill for `#paperText` through CDP, or run the one-step recipe below. The counter shows the entered length.
- **Save.** Choose `保存`. Run `node .agents/skills/verify-quizbook/scripts/verify.mjs drive files --run <id>`. The modal closes and the 资料 list contains `验证资料 <run-id>` with the saved text size.
- **Confirm persistence.** Reload the page and read the 资料 list again. The saved card is still present and `localStorage['qb.local.v1']` contains the material name in `filesCache`.
- **Capture proof.** The recipe writes `artifacts/files-before.png`, `artifacts/files-after.png`, `artifacts/files.json`, and `artifacts/files.txt`; `files.json` reports `ok: true`.

## Gotchas

- Clicking `写文本` after typing into the form may re-render the editor; switch mode before filling values.
- The save action is asynchronous because it writes the material; wait for the card text rather than assuming an immediate modal close.
- A toast alone is not proof; assert the saved card after reload and the local-storage summary together.
- The generated name includes the run id, so assertions must use the exact run id rather than a fixed title.