pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Item {
    id: wave
    required property MicrophoneFeed feed
    readonly property var samples: visible ? feed.samples : []
    required property color ink
    required property bool motionEnabled
    readonly property bool small: height <= 18
    readonly property int count: small ? 7 : feed.historySize

    Repeater {
        model: wave.count
        Rectangle {
            required property int index
            readonly property real level: wave.samples[wave.samples.length - wave.count + index] ?? 0
            anchors.verticalCenter: parent.verticalCenter
            x: Math.round(index * (wave.width - width) / (wave.count - 1))
            width: wave.small ? 2 : 3
            height: 2 + level * (wave.height - 2)
            radius: width / 2
            color: wave.ink
            Behavior on height {
                enabled: wave.motionEnabled && !Style.reduced && wave.samples.length > 0
                NumberAnimation { duration: wave.feed.sampleMs / 2; easing.type: Easing.Linear }
            }
        }
    }
}
