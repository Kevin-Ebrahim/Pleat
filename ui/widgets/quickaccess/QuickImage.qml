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
    sourceSize: fullSize ? Qt.size(640, 640) : Qt.size(300, 300)
}
