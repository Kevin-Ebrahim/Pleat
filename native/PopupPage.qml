pragma ComponentBehavior: Bound
import QtQuick

// Keep a page alive only while selected or fading. Reversing the switch
// reuses the same controls, including the current device and scroll offset.
Loader {
    id: page
    required property WidgetState widget
    required property bool selected
    required property real transfer
    required property real hostX
    property real startX: 0
    property real startBlend: 0
    readonly property real blend: selected ? startBlend + (1 - startBlend) * transfer
                                           : startBlend * (1 - transfer)
    readonly property var tones: widget?.tones ?? Style
    readonly property var options: widget?.spec.popup ?? ({})

    active: selected || blend > 0
    visible: blend > 0
    enabled: selected
    // Dim overlapping labels faster than the panel changes shape.
    opacity: Style.reduced ? blend : blend * blend
    x: Style.reduced && !selected ? startX - hostX + 21 : parent.width - width - 21
    transformOrigin: Item.TopRight
    scale: Style.reduced ? 1 : 0.95 + 0.05 * blend

    sourceComponent: Item {
        implicitHeight: body.implicitHeight + 80
        // Fade both full surfaces in place without cropping the taller one.
        Surface {
            visible: Style.reduced
            skin: page.options
            x: -21; width: parent.width + 42; height: parent.height
            baseRadius: 21
        }
        Text {
            y: 14; height: 32
            width: parent.width - 36
            verticalAlignment: Text.AlignVCenter
            text: page.widget?.title ?? ""
            textFormat: Text.PlainText
            elide: Text.ElideRight
            font.family: page.tones.family
            font.pixelSize: 17
            font.bold: true
            color: page.tones.ink
        }
        Flickable {
            y: 59
            width: parent.width
            height: parent.height - 72
            contentWidth: width
            contentHeight: body.implicitHeight + 8
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            onContentHeightChanged: returnToBounds()
            Loader {
                id: body
                width: parent.width
                sourceComponent: !page.widget ? null : page.options.qml ? custom
                    : page.widget.panel ?? standard
            }
        }
    }

    Component {
        id: standard
        ControlPanel { widget: page.widget }
    }

    Component {
        id: custom
        Item {
            implicitHeight: view.status === Loader.Error ? 40 : view.implicitHeight
            Loader {
                id: view
                width: parent.width
                property string path: page.options.qml ?? ""
                onPathChanged: if (path) setSource(path, {widget: page.widget})
            }
            Text {
                visible: view.status === Loader.Error
                text: "Unable to load panel"
                font.family: page.tones.family
                color: page.tones.muted
            }
        }
    }
}
