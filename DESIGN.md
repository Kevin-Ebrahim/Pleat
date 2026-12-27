# Designing for Pleat

Pleat is usually the second most important thing on the screen. Someone
is writing code, watching a video or about to join a call. They reach for
the bar because they need to know something or change something. Design
for the moment they can turn their attention back to what they were doing.

The bar should feel quiet at rest, immediate under the hand and familiar
by the second use. A little delight belongs here too. Opening a globe to
see who is awake across the world is a pleasure. Waiting for it to spin
every time you move down a list of cities gets old quickly.

## Start with the moment someone reaches for the bar

Before drawing a panel, finish this sentence.

> I'm in the middle of [task]. I need to [action]. I can get back to work when [outcome].

Be specific. "Manage audio" could justify almost any control. "My call
starts in ten seconds and I need to know which microphone is live" tells
you to show the input name and mute state together. It also tells you why
adjusting the level must leave a muted microphone muted.

Sketch the path from opening the panel to closing it. Take a step out.
What did you lose? If it was a click to start editing a value, good.
If it was the chance to see that forgetting a network will disconnect
you, put it back. "Forget this network and disconnect?" earns a click
that "Are you sure?" wastes.

When borrowing from another bar, name the part that made the interaction
good. Was it the information on screen, the order you saw it in, or the
distance your hand had to travel? Bring that quality into Pleat. The
reference may have solved a different problem with the rest of its layout.

## Decide what deserves to be visible

For each reading, ask **what would someone do differently if they knew this?**

| If it changes... | Put it... | In Battery |
| --- | --- | --- |
| Whether I need to open the panel | In the bar | Charge percentage |
| What I'll do in the next few seconds | In the opening view | Time remaining and power profile |
| How I investigate something unusual | Behind a disclosure | Battery level history, health and cycle count |

Try removing the most visually interesting part. If the common task gets
easier, you've found a good candidate for disclosure. The graph was worth
building in [Battery](ui/widgets/battery/BatteryPanel.qml). It just took
up more space than the answer to "Will I make it through this meeting?"

**Keep the context the next decision needs.** Expand in place when someone
will compare details with the summary above them. Give a task its own page
when it needs a sequence of decisions, as Brightness does for automation.
Give it an independent widget when someone might reasonably put it in the
bar by itself. A timer is useful with the clock hidden. A clock click can
still open Calendar.

There's a cost to hiding things, too. If people open a section on every
visit, move the useful part up. If they keep opening it for one number,
move just that number.

## Give the eye somewhere to land

Look at the panel for a second, then look away. What do you remember?
If it's the heading, a bright button or a row of identical boxes, check
whether that's what you wanted someone to see first.

- **Choose the emphasis to suit the task.** Make a countdown large enough
  to read at a distance. In a list of world times, give the digits a
  common right edge. Making one city enormous would slow comparison.
- **Group by distance first.** Put a value close to its unit and leave
  more room before the next setting. Add a fine divider if the groups
  still run together. Give something its own surface when it behaves as
  a unit. A notification earns its rounded background because you can
  expand or swipe the whole thing.
- **Try it without the accent.** Can you still find the selected row,
  tell which switch is on and read the most important value? Restore the
  accent where it saves a glance. A check can keep showing the selection
  while a quieter fill shows which row the pointer would activate.
- **Align full-width rows, cards and dividers.** Give them the same
  left and right edges. Add padding inside the row and keep the panel
  margins clear. Hover and keyboard focus should trace the same outline
  without moving the content. In Bluetooth, check that the switch row,
  connected device and Pair new device line up.
- **Balance the space inside a highlight.** Measure from the visible
  edges of the icon, text and switch. Use the same text column for
  neighbouring labels, such as Type, Address and Trusted.
- **Set spacing in the shared control.** Use
  [RadioToggle](ui/components/RadioToggle.qml) for switch rows and
  [StatusWidget](ui/widgets/StatusWidget.qml) for labelled bar pills.
  Their defaults live in [Style.qml](ui/Style.qml). A glyph already
  has space inside its box, so allow less padding before the box than
  after the label. Respect explicit widget padding. Check the battery
  at 100% and the switch row in the narrowest popup.
- **Centre labels within their buttons.** Position the whole button along
  the track. Hover over Min, a middle preset and Max in Brightness to
  check the padding at both ends.
- **Judge alignment by what you see.** The Pause button sat level with
  the clock, but the bars inside its circle sat high and left. Compare
  the space around the visible edges of icons and text. A Play triangle
  carries more weight on the left, so equal margins can still look uneven.
  If several icons drift the same way, fix the shared cause before
  adjusting individual glyphs.

Pleat pairs soft, rounded islands with precise, mostly monospaced text.
Let the [theme](docs/styling.md) supply colour and type through
`widget.tones`. Start with `ink` for the answer and `muted` for context on
a single `paper` surface. If the hierarchy feels weak, adjust spacing and
weight first. Check a second theme before introducing a new colour.

### Where can the widget have some character?

Look for a detail that teaches you how the control works. The gradient
on Night Light tells you which way is warmer before you read the labels.
In Audio, the bar under the pointer grows slightly to show where a click
will land. Either detail would lose its meaning on an unrelated button.
Keep the surrounding controls familiar so that one detail stands out.

## Choose the interaction by trying the alternatives

### Would I want to see the other choices before I click?

Four idle delays and Off fit in a row and you can compare them at a glance.
Three power profiles have longer names, and most of the time you only
want to check which one is active. **The number of choices alone is a
poor way to pick a control.**

Try the real labels at the narrowest supported width. Use
`SegmentedControl` when direct comparison is useful and every choice
still has comfortable padding. Use an anchored `PanelSelector` when the
current value tells most of the story. If someone will come looking for
a particular name in a changing list, give them `SearchList`.

### Does the value already look like the place to change it?

If someone points to "50%" when you ask where they'd edit brightness,
let them edit it there. A slider is good for finding a comfortable level
by feel. Typing is good for getting back to exactly 35%. Both can share
one row.

A row of equally spaced presets suggests equal steps. Walk along it and
read the values aloud. A first jump from 10% to 25% followed by jumps
of 25 points feels arbitrary. Use Min and Max for the hardware limits,
quarter steps in between, or the actual levels on a coarse device.

### What happens on the hundredth use?

Make the first use discoverable and the hundredth short. Left-click opens
Night Light settings. Once you know the control, right-click toggles it.
A shortcut is worthwhile even if it saves only one click on a frequent
task. Keep a visible way to reach the same action.

A useful delay on the first interaction can be irritating on the second.
[PanelHint](ui/components/PanelHint.qml) waits 450 ms to avoid opening
while the pointer passes through. Move to the next label within 250 ms
and the hint appears immediately. The user has already shown their intent.

## Keep up with the hand

**Once someone starts aiming, keep the target still.** Point at the
control beside a timer and watch it cross an hour. Open a panel before
its data arrives. If you have to correct your aim, reserve enough space
for the changing value or keep the previous measurement while refreshing.
Animating a moving target still makes it a moving target.

**Keep the target on the control.** In a settings row, leave the label
and gap inert. In [ProfileSelector](ui/components/ProfileSelector.qml),
only the icon, value and chevron open the menu. Give that group a fill
only on hover. [SwitchMark](ui/components/SwitchMark.qml) includes a
little padding for aiming. Use the hand cursor and the switch's own
motion without a hover background. Keep the keyboard outline on the
control. A device row opens one detail view, so the whole row is a target.

Follow the input the person is using now.

- Open Calendar and press Right. The date should move on the first press.
  In a segmented control, Tab enters the group and the arrows move within it.
- Park the pointer over a list and hold Down. Only the keyboard target
  should look focused. Use `ListHover` on the list to suppress hover until
  the pointer moves or scrolling resumes. A pointer resting on a slider
  must never hide its focus outline. Use `FocusRing` or bind the existing
  border to `tones.focusWidth` (1.5 px).
- Give each enabled menu option hover feedback, including the selected
  one. Keep the selection mark visible when the pointer moves away.
- Move diagonally from a workspace marker into its preview. If it closes
  while crossing the gap, allow a little time to get there.
- Use `PanelScroll on contentY` for vertical scrolling. A wheel tick can
  glide. A precise trackpad gesture should take over mid-glide and stop
  with the fingers. At the end of a nested list, keep scrolling the page.

**Show the requested change while the service responds.** Press Play
and the button should offer Pause immediately. Keep the waveform and
`pleat status` tied to the player's actual state. If the service rejects
or ignores a request, return the control to the last confirmed value.
Try a slow reply, a second press and a change of device before shipping.

## Decide whether to animate

Start with the interaction working instantly. Add motion where the
instant version makes a change hard to follow. Ask these questions in
order.

1. **How often will I see it?** Keep keyboard selection, repeated steps
   and live readings immediate. A deliberate change of view can take
   longer than a control someone presses several times in a row.
2. **What should the first frame tell me?** A button should acknowledge
   the press now, even if the device takes a second to respond. Start
   fast and ease out. If the control feels late, check when it first
   moves before shortening the whole animation.
3. **Where did this come from?** Expand a menu from the edge nearest its
   trigger. When it opens upwards, the origin moves to the bottom. A
   workspace preview still grows from its chip when the screen edge
   pushes the preview sideways.
4. **Can I change my mind halfway through?** Click twice, switch panels
   or press Escape mid-transition. Reverse from the visible frame. Never
   make someone wait for the entrance to finish before they can leave.

Use [HoverGlow](ui/components/HoverGlow.qml) for switch tracks and
primary actions such as Play and Start. The fill and glow fade together
over 180 ms. Keep the glow inside the panel padding and leave the hit
area unchanged. A selected timer preset shows a choice, so it keeps
its usual tint on hover.

Use [ColorFade](ui/components/ColorFade.qml) for animated colours. Set
`target` to the desired colour and bind the fill or icon tint to `value`.
When a dark button opens a panel, its solid highlight can change to a
light, translucent tint. Fading RGB and opacity separately makes the
button flash halfway through. `ColorFade` multiplies RGB by alpha before
interpolating so the visible colour stays between the two endpoints.
Give each end of a gradient its own fade.

Use [HoverFade](ui/components/HoverFade.qml) only for numbers such as
opacity and hover progress. Both components default to 150 ms with
`cubic-bezier(0.4, 0, 0.2, 1)`. Reduced motion shortens the fade to 100 ms.
Keep keyboard focus immediate. Switches, sliders and text inputs keep
their own feedback.

Hover should deepen the colour already on the button. Set the resting
fill in [PanelButton](ui/components/PanelButton.qml) with `backgroundColor`.
The button doubles the opacity of a tint while keeping its hue. Connect
goes from 8% ink to 16%, and Forget goes from 14% red to 28%. Transparent
buttons fade in the theme's neutral highlight. Solid buttons mix in a
little ink. Move the pointer on and off Connect quickly. The fill should
reverse smoothly without flashing or turning grey.

Sweep across the workspace numbers. As one highlight fades out, the
next fades in. Only the active workspace marker slides. Split the gap
between adjacent targets evenly across their hit areas so the pointer
never loses both highlights. Keep the visible spacing unchanged.

Workspace previews wait 350 ms on the first hover. Moving to another
workspace updates the open preview immediately. Keep the 150 ms entrance
and 100 ms dismissal interruptible: returning during dismissal reverses
from the visible frame. Allow 160 ms to cross the gap. Selecting a window
closes the preview immediately. Keep window titles bright and the header
quiet; add an app label only when titles repeat. The dot marks the last
window observed in focus on that workspace.

Use [Style.qml](ui/Style.qml) as a starting point. On a pointer press,
`PressFace` shrinks the button and its contents together. A 1% change is
hard to see on a small icon, so compact buttons and dropdown triggers
shrink to 96%. Other wide buttons shrink to 98.5%. Use `buttonEase` for
both the 150 ms press and the quicker 100 ms release. Keep the hit area
and focus ring fixed.

In [PanelSelector](ui/components/PanelSelector.qml), release the press
when the pointer lifts. Keep the trigger highlighted while the menu is
open. Rotate the chevron as the menu opens and reverse it as soon as the
menu starts closing.

`SwapGlyph` crossfades Play and Pause over 300 ms with `feedbackEase`.

Give a larger movement more time only when the eye needs it. The
[World Clock globe](ui/widgets/time/WorldClockPanel.qml) takes 250 ms to
expand from the header button and 200 ms to return. On the way back you
already know where you're going.

With `Style.reduced`, keep a short fade or colour change where it helps
explain state. Remove travel, rotation and scale. When
`tones.motionEnabled` is false, settle immediately.

## What if the device takes a second to respond?

Give feedback on press. Show success only when the device confirms the
change. Try the design with a slow command, then one that fails. At what
point would someone be tempted to click again?

For a profile change, let the shared `Spinner` occupy the chevron's slot.
Keep the pending value distinct from the confirmed one. Crossfade the
chevron back over `confirmationMs` (140 ms) so the spinner can finish
without snapping to its starting angle. If the change fails, show the
problem beside the control and make it clear which profile is still active.

Leave the panel while the command runs. When you come back, the result
should make sense even if you missed every frame of the transition.

## Try the reasoning on a new widget

Imagine a weather widget for someone about to walk home. The first sketch
has a large temperature, a weather icon, humidity, wind and a graph.
Cover the graph. Can you tell whether it's worth waiting ten minutes
before leaving?

If the forecast supports it, "Rain easing in 10 min" might deserve the
most prominent line. Let the hourly forecast expand below. Now try a
day when it rains on and off. A small graph might answer the question
faster than a sentence. That's a good reason to bring the graph back.

## How to review your own work

Try two versions with the same data. Change one decision between them.
Use each at normal speed, in the bar, with a real task waiting behind it.
Describe the difference in terms of what your eyes or hands had to do.

For alignment changes, capture the control at 100% and 125% display
scaling. Compare the before and after screenshots at actual size. Check it at rest,
on hover, with keyboard focus and while pressed. Watch for a jump when
Play changes to Pause or the stopwatch gains an hour digit.

| If it feels... | Try this | Watch for |
| --- | --- | --- |
| Busy | Remove the strongest fill | Can you still tell what belongs together? |
| Cramped | Try a 240 px popup with a long device name | Keep the action and units readable. Shorten the name and let a hint reveal it. |
| Sluggish | Disable motion, then repeat the action quickly | If the delay remains, look for a late response to input or a wait on the device. |
| Jumpy | Replay the interaction slowly and pause at the handoff | Check whether the label, icon or target moves when its neighbour changes. |
| Polished only with demo data | Try empty, single and crowded states in the checkout's widget gallery (`tests/desktop/sweep.qml`) | Does each state still offer a sensible next action? |

When two versions work equally well, keep the one that asks less of the
person using it. Reuse the [shared controls](ui/components) so what they
learn in one widget carries over to the next.
