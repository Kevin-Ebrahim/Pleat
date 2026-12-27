# Glossary

| Term | Meaning |
| --- | --- |
| Activity | A live reading or control beside the clock, such as a countdown or a microphone indicator. |
| Definition | A widget's YAML file. The filename supplies the ID for a single file such as `timer.yaml`. For a package, the folder supplies the ID. |
| Dynamic island | A centre island that can show activities and brief messages such as a volume change around the clock. |
| Fragment | A YAML file that supplies part of a layout, such as shared colours or a laptop's controls. |
| Instance | One use of a definition. For example, `study` and `rest` can both use `timer` and keep separate countdowns. |
| Island | A group of items that share a position and shape on the bar. |
| Layout | The YAML file that arranges islands and sets styles and widget overrides, together with any fragments it loads. |
| Package | A folder containing `widget.yaml` and any scripts, icons or QML files the widget needs. |
| Panel | The expanded view of a widget. The icon and panel share one provider. |
| Profile | A named fragment that Pleat applies last. You can select it by hostname or with `--profile`. |
| Provider | The part of a widget that reads live data and handles actions. |
| Revision | A number that increases when the running bar accepts a changed layout. A failed edit leaves it unchanged. |
| Snapshot | The result of checking a layout. It lists files to watch and contains either the resolved settings or an error. |
| Widget | A named control or indicator on the bar, such as Audio or Battery. |
