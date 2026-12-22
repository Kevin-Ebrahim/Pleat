pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Item {
    id: wave
    required property MicrophoneFeed feed
    required property color ink
    required property bool motionEnabled
    readonly property bool small: height <= 18
    readonly property bool stationary: Style.reduced || !motionEnabled
    readonly property int count: small ? 7 : feed.historySize
    readonly property var samples: visible ? feed.samples : []
    readonly property real current: samples[samples.length - 1] ?? 0

    Repeater {
        model: wave.count
        Rectangle {
            id: stem
            required property int index
            readonly property real distance: Math.abs(2 * index / (wave.count - 1) - 1)
            readonly property real weight: 1 - 0.75 * distance
            // The island shows one instantaneous level. Only the panel scrolls.
            readonly property real level: wave.small ? wave.current * weight
                : wave.samples[wave.samples.length - wave.count + index] ?? 0
            anchors.verticalCenter: parent.verticalCenter
            x: Math.round(index * (wave.width - width) / (wave.count - 1))
            width: wave.small ? 2 : 3
            height: wave.stationary ? wave.height * weight : wave.height
            radius: width / 2
            color: wave.ink
            opacity: wave.stationary ? 0.25 + 0.75 * Math.max(0, Math.min(1, wave.current * 4 - distance * 3)) : 1
            transform: Scale {
                origin.y: stem.height / 2
                yScale: wave.stationary || !stem.height ? 1 : (2 + stem.level * (stem.height - 2)) / stem.height
            }
        }
    }
}
