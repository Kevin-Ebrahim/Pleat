# Configure the bar

## Choose the file

Pleat uses the first match at startup.

1. The path you pass with `--config`.
2. `$XDG_CONFIG_HOME/pleat/pleat.yaml`, usually `~/.config/pleat/pleat.yaml`.
3. The [bundled layout](../config/pleat.yaml).

To start a personal layout, copy the bundled file once. The `-n` option
leaves an existing file alone.

```sh
dir="${XDG_CONFIG_HOME:-$HOME/.config}/pleat"
mkdir -p "$dir"
cp -n config/pleat.yaml "$dir/pleat.yaml"
./pleat check --config "$dir/pleat.yaml"
```

Restart Pleat to switch files. A running instance watches its selected file,
placed widget definitions, local assets and the current Omarchy palette.
`./pleat reload` asks it to check that same layout again. Use
`./pleat check --config config/examples/split.yaml` to check another file without
applying it. Add `--json` to inspect resolved settings and watched paths.

## Preview a layout

Stop the running bar with `./pleat stop` before trying another layout.
Run one of these commands in the foreground. Press Ctrl+C to finish,
then run `./pleat start` to return to your personal layout.

| Layout | Command |
| --- | --- |
| Split controls | `./pleat --config config/examples/split.yaml` |
| Top notch | `./pleat --config config/examples/notch.yaml` |
| Individual pills | `./pleat --config config/examples/pills.yaml` |

All three examples include [Night Light](installation.md#outside-omarchy).
To customise an example, copy it to a new file and pass that path with
`--config`. Save your changes to see them on the bar.

## Arrange the bar

An island groups widgets at the `left`, `center` or `right` of the bar.
The default position is `right`. Islands at the same position appear in
file order. This layout puts eight pixels between the two groups on the
right and four pixels between Network and Battery.

```yaml
bar:
  gap: 8
islands:
  - id: controls
    widgets: [night-light, audio]
  - id: status
    gap: 4
    widgets: [network, battery]
```

Use each widget ID once. Every island needs at least one widget. Give
islands distinct IDs or let Pleat number them in order.

Workspaces appear on the left and the clock in the centre. To group them
with Audio, use `widgets: [bar.workspaces, bar.clock, audio]`. Hide a
standalone element with `bar.clock.visible` or `bar.workspaces.visible` set
to `false`. Use `islands: []` to show only the standalone elements. Keep
at least one island or standalone element visible.

The default `capsule` leaves a top margin. A [notch](../config/examples/notch.yaml)
meets the top edge. Try `shape: notch` with `bar.top` set to `0`. See
[styling](styling.md) for padding, colours, typography and live rules.

The bar reserves 54 logical pixels by default. Opening a panel keeps the
same reservation. On narrow screens Pleat shifts the centre group, then
reduces gaps and finally scales the row. Unavailable widgets and empty
islands take no space. Check `layout` in `./pleat status` for bounds and
scale. Moving a widget keeps its open panel and current reading.

## Widget definitions and overrides

The [bundled definitions](../config/widgets/) supply each widget's icon,
actions and default settings. To change just the speaker size, add
`audio` under the top-level `widgets` key in your layout.

```yaml
widgets:
  audio:
    size: 20
```

Keep the existing entries under that key. The `widgets` list inside an
island controls placement. An override alone won't put Audio on the bar.

To [write a new widget](widgets.md), save its definition in a `widgets/`
directory beside your layout. Run `./pleat widgets` to see which files
Pleat uses and which widgets appear in the layout.

Set `reduced_motion: true` at the top level to fade panels in place.
See [Use the bar](usage.md) for clicks, scrolling and keyboard controls.

## Recover from an edit

If `./pleat status` shows an error, check the file it names. Fix the
setting or restore the missing file and save. A failed edit leaves the
revision unchanged. If just one widget dims, check its status command and
[expected response](widgets.md#read-status).

For very large layouts, `check` can succeed while launch exceeds the
system's environment limit. The launch error reports the size of
`PLEAT_SNAPSHOT`. Remove repeated rules or reduce the inherited environment.
