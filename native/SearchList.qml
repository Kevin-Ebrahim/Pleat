pragma ComponentBehavior: Bound
import QtQuick

// The caller supplies live objects and the item renderer. Keep selection
// separate from activation so a changing list cannot initiate a connection.
Column {
    id: root
    required property var tones
    required property var entries
    required property Component delegate
    required property string hint
    required property string emptyMessage
    signal chosen(var item)
    readonly property string query: search.input.text.trim().toLowerCase()
    readonly property var results: query ? entries.filter(e => e.name.toLowerCase().includes(query)) : entries
    spacing: 6
    function reset() { search.input.clear() }
    function focusResults() {
        if (list.count) list.forceActiveFocus()
        else if (search.visible) search.input.forceActiveFocus()
    }

    PanelField {
        id: search
        width: parent.width
        tones: root.tones
        hint: root.hint
        visible: root.entries.length > 5 || !!input.text || input.activeFocus
        onMoveDown: root.focusResults()
        onAccepted: if (root.results.length === 1) root.chosen(root.results[0])
    }
    Text {
        visible: !list.count
        width: parent.width
        text: root.query ? "No matches" : root.emptyMessage
        color: root.tones.muted
        font.family: root.tones.family
        font.pixelSize: 13
        wrapMode: Text.Wrap
    }
    ListView {
        id: list
        visible: count > 0
        width: root.width
        height: Math.min(count, 5) * 38
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        activeFocusOnTab: true
        model: root.results
        delegate: root.delegate
        Keys.onReturnPressed: choose()
        Keys.onEnterPressed: choose()
        Keys.onSpacePressed: choose()
        function choose() {
            if (currentIndex >= 0 && currentIndex < count) root.chosen(root.results[currentIndex])
        }
    }
}
