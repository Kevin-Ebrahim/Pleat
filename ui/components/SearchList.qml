pragma ComponentBehavior: Bound
import QtQuick
import ".."

// The caller supplies live objects and the item renderer. Keep selection
// separate from activation so a changing list cannot initiate a connection.
Column {
    id: root
    property WidgetState widget: null
    property var tones: widget?.tones ?? Style
    readonly property bool hoverEnabled: !motion.scrolling && !list.keyboardNavigation
    required property var entries
    required property Component delegate
    required property string hint
    required property string emptyMessage
    property var labelFor: entry => entry.name
    signal chosen(var item)
    property bool showSearch: true
    property int rowHeight: 38
    property int rowSpacing: 0
    property PanelField searchField: search
    readonly property string query: searchField.input.text.trim().toLowerCase()
    readonly property var results: query ? entries.filter(e => labelFor(e).toLowerCase().includes(query)) : entries
    // Replacing an array model resets ListView's scroll and keyboard selection.
    // Keep the existing delegates when another batch of results arrives.
    ListModel { id: rows; dynamicRoles: true }
    onResultsChanged: {
        let keep = 0
        while (keep < rows.count && keep < results.length && rows.get(keep).entry === results[keep])
            ++keep
        if (keep < rows.count) rows.remove(keep, rows.count - keep)
        for (let i = keep; i < results.length; ++i) rows.append({entry: results[i]})
    }
    spacing: 6
    function reset() { searchField.input.clear() }
    function stopScroll() { motion.stop() }
    function focusResults() {
        if (list.count) list.forceActiveFocus()
        else if (searchField.visible) searchField.input.forceActiveFocus()
    }

    PanelField {
        id: search
        visible: root.showSearch && root.searchField === search
        width: parent.width
        tones: root.tones
        hint: root.hint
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
        property bool keyboardNavigation: false
        PanelScroll on contentY {
            id: motion
            widget: root.widget
            onScrolled: list.keyboardNavigation = false
        }
        // Rows can move beneath a stationary pointer during key repeat.
        HoverHandler {
            parent: list
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            readonly property point cursorPosition: point.scenePosition
            onCursorPositionChanged: list.keyboardNavigation = false
        }
        // Key repeat must never outrun the visible selection.
        function revealCurrent() {
            motion.stop()
            if (activeFocus && currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
        }
        onCurrentIndexChanged: revealCurrent()
        onActiveFocusChanged: {
            keyboardNavigation = activeFocus
            if (activeFocus) revealCurrent()
        }
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Up || event.key === Qt.Key_Down) keyboardNavigation = true
            // A wheel gesture can leave the first or last row offscreen.
            // At the boundary the arrow key won't change currentIndex.
            event.accepted = (event.key === Qt.Key_Up && currentIndex === 0)
                || (event.key === Qt.Key_Down && currentIndex === count - 1)
            if (event.accepted) revealCurrent()
        }
        visible: count > 0
        width: root.width
        spacing: root.rowSpacing
        height: Math.max(0, Math.min(count, 5) * (root.rowHeight + spacing) - spacing)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        activeFocusOnTab: true
        model: rows
        delegate: root.delegate
        Keys.onReturnPressed: choose()
        Keys.onEnterPressed: choose()
        Keys.onSpacePressed: choose()
        function choose() {
            if (currentIndex >= 0 && currentIndex < count) root.chosen(root.results[currentIndex])
        }
    }
}
