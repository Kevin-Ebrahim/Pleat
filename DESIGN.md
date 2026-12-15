# Designing for Pleat

Pleat should feel quiet at rest and quick under the pointer. On a laptop,
you can glance at the bar, open one panel, make a change and return to
work. The other icons stay where your hand expects them.

## What belongs on screen

Use [Battery](ui/widgets/battery/BatteryPanel.qml) to judge how much
information to show. Its bar icon and percentage answer "How much is left?"
Open it and you can see how long that will last or change the power profile.
Only **Show details** brings in the graph, health and cycle count.

Keep the summary in place as details unfold below it. Give longer tasks
a page with a visible way back, as Brightness does for automation.

<!-- 2026-12-15: "hide the graph and extra details until i expand" -->

Give independently useful tools their own placements. Clock, Calendar,
World Clock, Timer and Stopwatch can each stand alone. A clock click can
still open Calendar. Let the selected date lead there so the grid stays
close to the top.

<!-- 2026-12-15: "its own separate widget. More flexible" and "Is there a need for the time to show here?" -->

## Visual character

The [default bar](config/pleat.yaml) floats in compact, rounded islands.
Inside a popup, most rows sit directly on the same surface. Separate
sections with space and thin dividers. A subtle fill groups a notification
or a connected network with its actions.

Use the [shared controls](ui/components) for their proportions. These are
defaults in logical pixels. Honour [theme and layout overrides](docs/styling.md).

| Element | Reference |
| --- | --- |
| Bar | 36 px high. Reserve room for changing readings so adjacent targets stay put. |
| Popup | At 322 px wide, the 21 px side insets leave 280 px for content. `PopupPage` already supplies the insets, header and close control. |
| Corners | 21 px on the popup, 12 px on notification cards, 8 to 10 px on buttons and fields. |
| Type | Monospace by default. Use 17 px bold for the standard title, 13 to 15 px for controls and 11 to 12 px for supporting text. Save large digits for the main reading. |

Read colours and type from `widget.tones`. Use `paper` for the surface,
`ink` for primary text, `muted` for context and `line` for dividers and
hover fills. Use `family` for text and `Glyph` with a fallback for icons.

Let the accent pick out the current value, selection or primary action.
Opening a widget tints its icon and adds a faint background. The label
keeps its usual colour. Night Light gets its warmth from `active_color`
so the same controls can follow another theme.

## Choosing a control

| Decision | Control | Example |
| --- | --- | --- |
| On or off | A labelled row with `SwitchMark` on the right | Do Not Disturb |
| Short choices fit side by side | `SegmentedControl` | Dim when idle |
| Show the current choice and keep alternatives nearby | `PanelSelector` anchored above or below its trigger | Power profile or audio device |
| Find an item by name | `SearchList` with separate space for status | Wi-Fi networks or cities |
| Set an exact level | Edit the displayed value in place | Saved battery and AC brightness |

<!-- 2026-12-15: "we'll do the anchored dropdown" and "Why can't I edit these fields directly?" -->

Align **Min, 25%, 50%, 75%, Max** with the brightness track. On hardware
with only a few levels, show the actual steps. Centre each label inside
its highlight. Move the whole button to align it with the track so both
endpoints have the same padding as the middle values.

<!-- 2026-12-15: "The highlight padding looks strange cus Min and Max are left and right aligned" -->

## Pointer, keyboard and scrolling

- Make settings reachable by left-click. Right-click is a shortcut for
  actions such as muting Audio or toggling Night Light.
- Give every enabled menu row hover feedback. Keep the check beside
  the selected option as the pointer moves over other choices.
- Put focus where the first arrow key will work. Calendar opens on the
  date grid. Tab reaches the selected segment in a group. Left and Right
  move within it.
- Use `FocusRing` or bind an existing border to `tones.focusWidth` (1.5 px).
  A parked pointer must never hide keyboard focus or highlight a second
  row during key repeat. Attach `ListHover` to the visual list to resume
  hover when the pointer moves or scrolling resumes.
- Use `PanelScroll on contentY` for vertical lists and popup bodies.
  Wheel ticks glide. Precise trackpad input takes over immediately.
  Nested lists pass scrolling to the parent at either end.

<!-- 2026-12-15: "If I am scrolling with arrow key, ignore cursor highlight" -->

## Motion and feedback

Show where a surface came from. A workspace preview grows from its chip
even when the screen edge shifts it sideways. The [World Clock globe](ui/widgets/time/WorldGlobe.qml)
expands from the header button. A second click reverses the transition
from the visible frame.

Use [Style.qml](ui/Style.qml) for short interactions. `PanelButton` scales
its contents to 97% over `pressMs` (125 ms) and releases over `feedbackMs`
(100 ms) with `feedbackEase`. Its hit area stays fixed. The selected
segment moves over `navigationMs` (150 ms) on a click and immediately
on a key press.

For pending work, use the shared `Spinner`. In a selector it occupies the
chevron's slot and fades out over `confirmationMs` (140 ms) as the chevron
returns. Mark a requested value as pending until the device confirms it.
Show failures beside the affected control.

<!-- 2026-12-15: "make it a shared component so other widgets can use it" and "Can you make the spinner settle a bit smoother?" -->

With `Style.reduced`, remove travel, rotation and scale. A short fade can
still show what changed. When `tones.motionEnabled` is false, settle
immediately.

## Check the result

- Try a 240 px popup with a long name and a trailing action. Keep actions
  and units readable. Use `PanelHint` to reveal clipped names.
- Check empty, single and long lists in the [widget gallery](tests/desktop/sweep.qml).
  In the time zone picker, park the pointer over a result and hold Down.
- Switch panels while data loads. Watch the neighbouring icons as a track
  changes or a timer crosses an hour.
- Reverse an opening animation. Repeat with reduced motion and with the
  popup duration set to zero. The same controls should be reachable.
