# Design a widget around one decision

Finish this sentence before choosing controls. "I opened this panel to
find out ___ so I can ___." Try the shortest path through the interface
with realistic data. What can you leave out?

## Decide what stays visible

Keep a reading in the bar if it changes whether someone opens the panel.
Use the first view for what they need to act. Reveal the details of one
item when they need to investigate. For a list of pull requests, a review
request may deserve a bar indicator. The popup needs a recognisable title
and repository. A full description can wait until the user opens the PR.

## Design for comparison

For departures, cover the heading and the refresh control. Can someone
still tell which bus to catch? Give each route a stable starting position,
let the destination use the flexible space and align the times on the right.

```text
14   Downtown            6 min
27   Airport            12 min
 8   University         18 min
```

Reserve room for the widest realistic value and unit. Keep them visible
when a label grows. Wrap a meaningful title or reveal its full text on
focus as well as hover. Check that similar names remain distinguishable.
Try the panel at 240 px and at the intended width.

Use spacing and font weight to group related items before adding boxes.
Use `widget.tones.ink` for the answer, `muted` for context and `accent`
sparingly. Check whether the selected item is still clear without colour.

## Make the next action obvious

- If each row opens one destination, make the whole row one keyboard and
  pointer target. A full-width PanelButton can carry a custom Row. Keep
  its accessible `label` and set `labelOpacity: 0` when drawing the text.
- If a switch changes one setting, keep focus and hover on that control.
  Avoid nesting a second action inside a clickable row.
- A data panel rarely needs a primary button. Keep Refresh secondary or
  use a labelled PanelIconButton. If a request fails, show what failed
  beside the action and offer a way to retry.
- Keep controls in place while loading. Reserve space for a pending
  indicator and show success only after confirmation. Keep keyboard focus
  on the same item across refreshes when possible.

## Inspect the result

Open the actual preview at normal size. Try empty, single and crowded
states. Check what catches your eye first. Hover a target through a
refresh, then reach it by keyboard. Look for clipped text, jumping
controls and focus rings cut off by a list. Check a second theme or
display scale when available. Name any visual checks you couldn't run.
