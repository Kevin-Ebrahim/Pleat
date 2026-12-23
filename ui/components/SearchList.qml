pragma ComponentBehavior: Bound
import QtQuick
import ".."

// The caller supplies live objects and the item renderer. Keep selection
// separate from activation so a changing list cannot initiate a connection.
Column {
    id: root
    property WidgetState widget: null
    property var tones: widget?.tones ?? Style
    readonly property bool hoverEnabled: listHover.hoverEnabled
    required property var entries
    required property Component delegate
    required property string hint
    required property string emptyMessage
    property string noMatchesMessage: "No matches"
    property var searchText: entry => entry.name.toLowerCase()
    property var keyFor: entry => entry
    property var canChoose: entry => true
    signal chosen(var item, bool pointer)
    property bool showSearch: true
    property int rowHeight: 38
    property int rowSpacing: 0
    property PanelField searchField: search
    readonly property string query: searchField.input.text.trim().toLowerCase()
    readonly property var results: query && searchText ? entries.filter((entry, i) => searchText(entry, i).includes(query)) : entries
    // Replacing an array model resets ListView's scroll and keyboard selection.
    // Keep the existing delegates when another batch of results arrives.
    ListModel { id: rows; dynamicRoles: true }
    property var previousKeys: []
    property string previousQuery: ""
    onResultsChanged: {
        const keys = results.map(keyFor)
        const old = previousKeys
        const selected = old[list.currentIndex]
        const live = new Set(keys)
        for (let i = old.length - 1; i >= 0; --i) {
            if (live.has(old[i])) continue
            rows.remove(i)
            old.splice(i, 1)
        }
        for (let i = 0; i < results.length; ++i) {
            const key = keys[i]
            const from = i === old.length ? -1 : old.indexOf(key, i)
            if (from < 0) {
                rows.insert(i, {entry: results[i]})
                old.splice(i, 0, key)
            } else {
                if (from !== i) {
                    rows.move(from, i, 1)
                    old.splice(from, 1)
                    old.splice(i, 0, key)
                }
                if (rows.get(i).entry !== results[i]) rows.setProperty(i, "entry", results[i])
            }
        }
        // A vanished selection must not let Enter activate its neighbour.
        const index = keys.indexOf(selected)
        list.currentIndex = query !== previousQuery || (!list.activeFocus && index < 0)
            ? (results.length ? 0 : -1) : index
        previousQuery = query
        previousKeys = keys
    }
    function choose(entry, pointer = false) {
        if (enabled && entry != null && canChoose(entry)) chosen(entry, pointer)
    }
    Connections {
        target: root.searchField
        function onMoveDown() { root.focusResults() }
        function onAccepted() { if (root.results.length === 1) root.choose(root.results[0]) }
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
    }
    Text {
        visible: !list.count
        width: parent.width
        text: root.query ? root.noMatchesMessage : root.emptyMessage
        color: root.tones.muted
        font.family: root.tones.family
        font.pixelSize: 13
        wrapMode: Text.Wrap
    }
    ListView {
        id: list
        ListHover { id: listHover; parent: list; scrollBehavior: motion }
        PanelScroll on contentY { id: motion; widget: root.widget }
        // Key repeat must never outrun the visible selection.
        function revealCurrent() {
            motion.stop()
            if (activeFocus && currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
        }
        onCurrentIndexChanged: revealCurrent()
        onActiveFocusChanged: {
            listHover.keyboardNavigation = activeFocus
            if (activeFocus) revealCurrent()
        }
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Up || event.key === Qt.Key_Down) listHover.keyboardNavigation = true
            // A wheel gesture can leave the first or last row offscreen.
            // At the boundary the arrow key won't change currentIndex.
            event.accepted = (event.key === Qt.Key_Up && currentIndex === 0)
                || (event.key === Qt.Key_Down && currentIndex === count - 1)
            if (event.accepted) revealCurrent()
        }
        visible: count > 0
        width: root.width
        spacing: root.rowSpacing
        readonly property real extraHeight: Math.max(0, (currentItem?.height ?? 0) - root.rowHeight)
        onExtraHeightChanged: if (extraHeight > 0) Qt.callLater(revealCurrent)
        height: Math.max(0, Math.min(count * (root.rowHeight + spacing) + extraHeight,
                                    5 * (root.rowHeight + spacing)) - spacing)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        activeFocusOnTab: true
        model: rows
        delegate: root.delegate
        Keys.onReturnPressed: choose()
        Keys.onEnterPressed: choose()
        Keys.onSpacePressed: choose()
        function choose() {
            if (currentIndex >= 0 && currentIndex < count) root.choose(root.results[currentIndex])
        }
    }
}
