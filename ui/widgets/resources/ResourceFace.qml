pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Row {
    id: root
    required property ResourceState source
    required property bool popupOpen
    signal clicked(string gesture, bool byPointer)
    readonly property var spec: source.spec
    Repeater {
        model: root.source.groups
        delegate: MouseArea {
            id: hit
            required property var modelData
            readonly property bool combined: modelData.length > 1
            readonly property string key: modelData[0]
            readonly property bool selected: root.popupOpen && modelData.includes(root.source.metric)
            readonly property var paint: Style.paint(root.source, containsMouse, selected, pressed && containsMouse)
            readonly property string summary: modelData.map(k => k.toUpperCase() + " " + root.source.percentage(k)).join(", ")
            height: Style.diameter
            readonly property int trailing: root.spec.padding ?? Style.pillLabelPadding
            readonly property int leading: combined || !label.visible ? trailing : (root.spec.padding ?? Style.pillIconPadding)
            width: row.width + leading + trailing + 2 * Style.pillInset
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
            Accessible.role: Accessible.Button
            Accessible.name: summary
            Accessible.onPressAction: activate("left")
            onClicked: mouse => activate(mouse.button === Qt.LeftButton ? "left" : mouse.button === Qt.RightButton ? "right" : "middle", true)
            function activate(gesture, byPointer = false) {
                const action = root.spec.interactions[gesture]
                if (action === "popup") {
                    const switching = root.popupOpen && (!selected || root.source.settingsOpen)
                    if (!selected) root.source.selected = key
                    root.source.settingsOpen = false
                    if (switching) return
                }
                root.clicked(gesture, byPointer)
            }
            PressFace {
                anchors.fill: parent
                down: hit.pressed && hit.containsMouse
                motionEnabled: root.source.tones.motionEnabled
                Surface {
                    id: pill
                    anchors.fill: parent
                    anchors.margins: Style.pillInset
                    skin: hit.paint
                    baseColor: Qt.alpha(Style.line, 0)
                    ColorFade { id: topFade; target: pill.topFill; motionEnabled: root.source.tones.motionEnabled }
                    ColorFade { id: bottomFade; target: pill.bottomFill; motionEnabled: root.source.tones.motionEnabled }
                    color: topFade.value
                    bottomColor: bottomFade.value
                }
                Row {
                    id: row
                    x: Style.pillInset + hit.leading
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: root.spec.gap ?? (hit.combined ? 6 : Style.pillLabelGap)
                    Repeater {
                        model: hit.combined ? hit.modelData : []
                        delegate: ResourceDial {
                            motionEnabled: root.source.tones.motionEnabled
                            id: dial
                            required property string modelData
                            small: true
                            accent: root.source.colors[modelData]
                            track: Qt.alpha(hit.paint.labelColor, 0.22)
                            percent: ResourceFeed.sample[modelData]?.percent ?? null
                            Glyph {
                                anchors.centerIn: parent
                                family: root.spec.font ?? Style.family
                                icon: root.source.symbolFor(dial.modelData)
                                fallback: dial.modelData[0].toUpperCase()
                                size: 13
                                tint: hit.paint.labelColor
                            }
                        }
                    }
                    Glyph {
                        visible: !hit.combined
                        anchors.verticalCenter: parent.verticalCenter
                        family: root.spec.font ?? Style.family
                        icon: root.source.symbolFor(hit.key)
                        fallback: hit.key[0].toUpperCase()
                        size: root.spec.size ?? 18
                        tint: hit.paint.color
                    }
                    Text {
                        id: label
                        visible: !hit.combined && root.spec.show_label !== false
                        anchors.verticalCenter: parent.verticalCenter
                        width: reserve.advanceWidth
                        horizontalAlignment: Text.AlignHCenter
                        font.family: root.spec.font ?? Style.family
                        font.pixelSize: root.spec.font_size ?? 13
                        color: hit.paint.labelColor
                        text: root.source.percentage(hit.key)
                        TextMetrics { id: reserve; text: "100%"; font: label.font }
                    }
                }
            }
        }
    }
}
