# Compare widget designs

Use this workflow when the user wants alternatives. For a direct build,
choose a design and deliver it.

## Pick a meaningful difference

Choose one decision to explore. Name two or three directions and say
what each makes easier. For pull requests, an Inbox might fit the most
titles, Review could put requests awaiting my response first, and Repos
could group related work. Keep the theme, width, data and actions the
same. A colour swap alone teaches little about the layout.

## Build a native comparison

1. Work in a separate temporary package with a fresh ID. Leave the original
   source, installation and layout untouched. Share a provider and realistic
   fixtures across variants. Stub external effects that shouldn't run.
2. For a popup, copy [Picker.qml](../assets/Picker.qml) beside the temporary
   `widget.yaml` and set `popup: {qml: Picker.qml}`. Change `variants` to
   short names that also work as QML filenames. For the defaults, write
   `Inbox.qml`, `Review.qml` and `Repos.qml` beside the picker. Each is a
   complete [panel](panels.md) with a required widget and implicit height.
3. [Check and preview](testing.md) the temporary package. Open the panel
   and switch by clicking a segment or using Left and Right with the
   picker focused. Switching recreates the view. Keep shared state in the
   provider. Restart the preview after editing a cached child.
4. Exercise each variant, including keyboard input and failure recovery.
   Check the log for child errors even if the picker itself loaded.
   Capture each at the same scale with the same data when possible.

For an embedded activity panel, put a temporary SegmentedControl and
Loader inside its panel Component. Switch the Loader's `sourceComponent`
between views bound to the same activity. If the provider, manifest or
bar indicator itself differs, compare separate temporary previews one
at a time. Give each a fresh ID to isolate saved state.

## Hand off the choice

Give the preview command and path, controls and a short tradeoff for each
direction. Keep the comparison available and wait for the user's choice.
If a live preview is unavailable, say which interactions remain untested.

After selection, promote only the chosen view and its required files.
Restore real data and actions. Recheck the result without the picker,
then clean up only your temporary work unless asked to keep it.
