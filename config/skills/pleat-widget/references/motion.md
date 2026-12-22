# Decide what should move

What would the user miss if the change were instant? Leave keyboard
navigation, focus, repeated shortcuts and routine data refreshes immediate.
Keep the values someone is comparing still. A new reading should never
replay the entrance of every row.

## Let Pleat handle the common interactions

Pleat opens and closes popups and moves the dynamic island. A second
entrance on the panel body delays the first useful view. Shared buttons
already handle hover, press and focus. Use CopyButton for copy confirmation,
Spinner for a pending request and ProgressTrack for a known fraction.

## Add feedback to a custom control

Choose one cue for the change. For example, let a pointer highlight fade
while the focus outline appears immediately. With `import qs`, put this
inside a custom Item whose `panel.widget` is in scope.

```qml
HoverHandler {
    id: hover
    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
}
Rectangle {
    anchors.fill: parent
    color: highlight.value
    ColorFade {
        id: highlight
        target: hover.hovered ? Qt.alpha(panel.widget.tones.ink, 0.08) : "transparent"
        motionEnabled: panel.widget.tones.motionEnabled
    }
}
```

Use ColorFade for each animated colour. For numeric hover feedback, use
`HoverFade on opacity { enabled: panel.widget.tones.motionEnabled }`.
Both shorten the fade under reduced motion.

For a custom disclosure, keep the trigger still and reveal the detail
from that edge. Bind a Behavior to the changing property so a second
click reverses from the current value. Use `Style.expandMs` and
`Style.collapseMs` with `Style.layoutEase` for a size change. Disable travel
and scale when `Style.reduced` is true. When `widget.tones.motionEnabled`
is false, settle immediately. Keep hidden controls out of the tab order.

Try reversing halfway through and pressing Escape during the change.
Check for a flash, a moving target or a delay before input works. If the
motion obscures the answer, remove it.
