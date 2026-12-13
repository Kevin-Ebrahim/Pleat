# Pleat

- Run `scripts/verify` before shipping. It packages tracked files, so stage new assets first.
- Use headless Sway and simulated inputs for power and display tests.
- Preserve the snapshot JSON that custom panels read.
- On invalid edits, keep the last valid layout and watch for missing files.
- Style changes must preserve running providers and open panels.
