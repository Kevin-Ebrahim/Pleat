import QtQuick
import ".."

Surface {
    id: pill
    required property bool motionEnabled
    anchors.fill: parent
    anchors.margins: Style.pillInset
    baseColor: Qt.alpha(Style.line, 0)
    ColorFade { id: topFade; target: pill.topFill; motionEnabled: pill.motionEnabled }
    ColorFade { id: bottomFade; target: pill.bottomFill; motionEnabled: pill.motionEnabled }
    color: topFade.value
    bottomColor: bottomFade.value
}
