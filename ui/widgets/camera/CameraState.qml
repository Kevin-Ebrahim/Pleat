pragma ComponentBehavior: Bound
import QtQuick
import "../.."

WidgetState {
    id: root
    readonly property CameraFeed feed: CameraFeed {}
    active: feed.inputs.length > 0
    symbol: "󰕧"
    data: ({running: active, inputs: feed.inputs.length})
    indicatorPriority: 1
    activityIndicator: Component {
        Glyph {
            choices: root.iconChoices
            fallback: root.fallback
            family: root.tones.family
            tint: root.tint
        }
    }
    panel: Component { CameraPanel { capture: root } }
    compactPanel: panel
}
