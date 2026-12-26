import QtQuick
import "../.."

// Leave the image at its implicit size. Qt's aspect fill modes can decode
// a very long capture far beyond sourceSize. QuickPreview scales it to the frame.
Image {
    required property var entry
    property bool fullSize: true
    property string videoPoster: ""
    asynchronous: true
    source: !entry ? "" : entry.video ? videoPoster
        : StatePath.fileUrl(entry.value) + (entry.revision ? "#" + entry.revision : "")

    // Qt can round the short edge to zero and still report Ready. Retry only
    // that URL at one pixel on the short edge, keeping the original aspect.
    property url thinSource
    readonly property bool thin: source.toString() !== "" && source === thinSource
    onStatusChanged: {
        if (status === Image.Ready && !thin && (!implicitWidth || !implicitHeight))
            thinSource = source
    }
    sourceSize: thin ? Qt.size(1, 1) : fullSize ? Qt.size(640, 640) : Qt.size(300, 300)
    fillMode: thin ? Image.PreserveAspectFit : Image.Stretch
}
