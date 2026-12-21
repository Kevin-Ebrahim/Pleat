---
name: pleat-widget
description: Create, extend, debug, preview or package custom Pleat status bar widgets, including QML popups and dynamic island activities. Use for widget authoring rather than moving existing widgets in a layout.
---

# Pleat widget

Work in the widget's source directory. For an installed widget, find the source
with `pleat widget show ID` before editing. Pleat tracks changes to installed
copies and can refuse updates. Use `pleat` on PATH, or the checkout's
`./pleat` when developing against that build. No Pleat checkout is required.

## Pick the smallest implementation

For a new package, run `pleat widget new my-widget --template command`
with a fresh lowercase directory name and the appropriate template below.
The directory supplies the ID. Preserve the format of existing widgets.

| Need | Template and reference |
| --- | --- |
| Launch, toggle, choose an option or adjust a number | `command`. Use [YAML controls and settings](references/manifest.md) before writing QML. |
| Custom content or actions in a popup | `popup`. Use [shared controls and theme values](references/panels.md). Feed the panel through a [status command](references/manifest.md#read-status). |
| Show progress from a command | `command` with an [activity](references/activities.md). |
| Keep logic alive while island views change | `activity`. Adapt the [QML activity](references/activities.md). |

Expose user preferences as [settings](references/manifest.md#settings).
For data that must survive a restart, use [WidgetStore](references/activities.md#save-a-session).
Keep credentials out of settings, logs and packages. Use the service's existing
authentication. Check `pleat schema widget` for the local manifest format.

## Verify the result

1. Run `pleat widget check my-widget --json`. Exercise changed settings with
   `--set key=value`. Fix errors at the reported file and line. This check
   neither runs helpers nor loads QML.
2. Inspect scripts and QML before preview. They run with the user's permissions.
   Use fixtures for unsafe actions and unavailable services.
3. [Preview and exercise the interaction](references/testing.md), including
   opening any popup. Verify the user's requested outcome and relevant failure
   states. Report what you exercised and anything you couldn't observe.
4. For a [shareable package](references/testing.md#share-a-package), inspect the
   files and dry-run installation. Leave the source editable. Install, change
   layouts or publish only when requested.
