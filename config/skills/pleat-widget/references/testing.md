# Test a widget

Run `pleat widget check ./my-widget --json` on the source folder. Verify the
resolved arguments, defaults and file paths. Test an override with `--set`
and check that an invalid value fails. Use `pleat check --config FILE` for
layout links, aliases and profile overrides. Standalone checks ignore them.

## Exercise a trusted preview

Run `pleat widget preview ./my-widget --verbose` on a Wayland desktop.
Preview uses separate saved state but runs real commands. For network
widgets, stub the external command on the preview's PATH to test success,
no results and failure without a live account.

Wait for `Ready`. This checks the activity interface, but a popup only loads
when opened. Follow the printed gesture. For an embedded activity panel,
check the visible controls and their effect. Only a separately loaded QML
file produces its own load message.

If automating a standalone popup, launch the preview
directly in the background and capture its PID with `pid=$!` in the same
shell. After readiness, target only that preview.

```sh
qs ipc --pid "$pid" call pleat status
qs ipc --pid "$pid" call pleat togglePopup my-widget
```

Use the actual instance ID. Check the popup in status and wait for the
panel load in the log. Exercise the action with pointer and keyboard when
available. Confirm the effect, such as the URL received by a test opener.
Opening a panel alone doesn't test the action.

A rejected manifest leaves the previous revision visible. Check the
accepted revision after fixing it. Restart if imported QML children stay
cached. Close an interactive preview with Ctrl+C. A background job can ignore
SIGINT. Send SIGTERM to the preview PID and bound the wait for exit.
`pleat stop` targets the regular bar.

## Share a package

Keep `widget.yaml` at the folder or Git repository root. Optional `metadata`
needs a `name` and accepts `description`, `version`, `author`, `license` and
`homepage` as text. Use relative assets and executable helpers such as
`./fetch-prs`. Helpers should find sibling files relative to themselves.

Check hidden files too. Pleat copies them except for the top-level `.git`
directory. Exclude secrets, caches, symlinks, submodules and the installed
receipt `.pleat-install.json`. List prerequisites and authentication steps.

Run `pleat widget install ./my-widget --dry-run` or, for a managed source,
`pleat widget update ID --dry-run`. Inspect permissions and any profile
warnings. Installation copies the package. Placement is a separate layout
edit. A layout already referencing the ID can load the code immediately.

For a published package, give the public HTTPS Git URL and an optional
`--ref TAG` to `pleat widget install`. Use `--as ID` for a different name.
Keep editing the source and use `pleat widget update ID` to refresh the copy.
