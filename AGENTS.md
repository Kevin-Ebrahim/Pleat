# Working on Pleat

Run `scripts/verify` before shipping. It rebuilds the CLI, validates the
shipped layouts and runs the desktop tests in headless Sway. The release
check fails on any skip. Report missing tools, skipped tests and simulated
inputs. Never test a power or display change on the user's desktop.

## Where to make a change

| Change | Owner | Check |
| --- | --- | --- |
| YAML, placement or style inheritance | `src/config/` | `cargo test --locked --test config` and the affected example |
| Widget controls and readings | `src/widgets/` validates settings. QML reads live values. | Reproduce the invalid setting in Rust and exercise the edit in Quickshell. |
| Popup motion, input or layout | `native/` | Run `python3 -B tests/desktop/run.py` with Sway and grim after rebuilding. Check narrow and scaled layouts. |
| Paths, installation or launch | `src/launcher.rs` and `pleat` | Test outside the checkout with a clean config directory. |

## Rules

- Reproduce a bug through a public command or a visible desktop change before fixing it.
- Use Rust types for validated choices. Keep extensible widget data open.
  Prefer typed QML properties for stable values. Preserve the JSON that custom panels read.
- Keep the last valid layout and watch missing dependencies after an invalid edit.
  A style edit must keep the provider and its open popup alive.
- Use the pinned toolchain and commit lockfile changes with dependency changes.
  Fix lint warnings at their source. Explain any narrow exception beside it.
- Keep runnable layout examples in `examples/`. Update the relevant guide when a setting changes.
- Keep build output and test logs out of Git. Never publish a release from a local check.
