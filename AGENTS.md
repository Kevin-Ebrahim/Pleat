# Pleat

Keep verification proportional to the change.

- Run targeted tests locally and batch checks for related changes.
- Run `scripts/verify` before pushing significant changes or shipping. Stage new assets first because it packages tracked files.
- Let CI run in the background unless you're preparing to merge, shipping, fixing CI or the user asks you to wait.
- Use headless Sway and simulated inputs for power and display tests.
- Preserve the snapshot JSON that custom panels read.
- On invalid edits, keep the last valid layout and watch for missing files.
- Style changes must preserve running providers and open panels.
