import QtQuick

QtObject {
    required property string label
    property string actionId: label
    required property string icon
    required property string fallback
    property string text: ""
    property string textSample: text
    property bool tinted: false
    property bool opensPanel: false
    property bool enabled: true
    signal activated(bool byPointer)
}
