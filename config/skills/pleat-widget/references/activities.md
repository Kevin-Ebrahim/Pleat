# Dynamic island activities

Place the instance ID in the centre island's `dynamic.activities` list.
Use a command when a process already knows whether the activity is running.

```yaml
icon: B
status: [./backup-status]
interval: 5
activity: {field: progress, unit: "%", completion: Backup finished}
```

Print `{"enabled":true,"progress":72}` to show 72%. Use `activity: {}` for
an icon alone. Pleat announces completion on consecutive successful
readings that go from enabled to disabled. Omit the message if cancellation
looks like success. A failed probe hides the activity.

The right button opens the panel by default. For a shortcut, supply an
`action` on the widget and a label such as `shortcut: Pause` in `activity`.
Middle-click or Space still works when a second reading occupies the button.

## Own the activity in QML

Start with the activity template for a counter or timer. With
`activity: {qml: Tally.qml, shortcut: Add}`, omit `action`, `status` and
`interval`. Keep the state on the activity object. Pleat recreates its
views when the user switches activities.

- Declare `required property var widget` and a boolean `active` for visibility.
- Expose `text` for the reading and implement `function trigger()` for a named shortcut.
- An optional `indicator` Component fills an 18 × 18 slot. Pleat handles input.
- A `panel` Component supplies the fold-down body. Bind to the outer object's
  widget and give the body an implicit height. The island falls back to
  `popup.qml` when there is no panel. A standalone popup uses `popup.qml`.
- To announce completion, set `active` to false and call
  `widget.activityCompleted("Set finished")`.

## Save a session

For a count that survives restarts, import `qs` and put these members on
the activity QtObject. Replace the starter's count and trigger. Call the
same setter for Reset.

```qml
readonly property WidgetStore store: WidgetStore { spec: tally.widget.spec }
property int count: 0

Component.onCompleted: {
    const saved = store.load({})
    if (Number.isInteger(saved.count) && saved.count >= 0)
        count = saved.count
}

function setCount(value) {
    count = value
    store.save({count: count})
}

function trigger() { setCount(count + increment) }
```

Here `tally` is the root ID and `increment` comes from the starter.
For a popup, use the panel's widget spec instead. Give the session one
writer and save the whole object on user changes. Validate restored fields.
Keep preferences in settings and credentials outside the store.

WidgetStore keys the session by provider kind (`widget.spec.source`, usually
`command`) and instance ID. Two folders named `water` share preview state
even in different repositories. Preview and the regular bar have separate
stores. Restart with the same ID to test restoration. Choose a fresh ID
to test first use or compare forks independently.
