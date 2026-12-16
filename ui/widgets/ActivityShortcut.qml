import QtQuick

QtObject {
    required property string label
    required property string icon
    required property string fallback
    property string text: ""
    property bool opensPanel: false
    property bool enabled: true
    signal activated(bool byPointer)
}
