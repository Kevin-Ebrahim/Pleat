import QtQuick
import "../.."

// Qt includes the decode size and aspect mode in its image cache key.
// Crop the painted thumbnail so it can reuse the viewer's fitted image.
Image {
    required property var entry
    property bool fullSize: true
    property string videoPoster: ""
    asynchronous: true
    source: !entry ? "" : entry.video ? videoPoster
        : StatePath.fileUrl(entry.value) + (entry.revision ? "#" + entry.revision : "")
    sourceSize: fullSize ? Qt.size(640, 640) : Qt.size(300, 300)
    fillMode: fullSize ? Image.PreserveAspectFit : Image.PreserveAspectCrop
}
