pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "../.."

Column {
    id: root
    required property var usage
    readonly property var tones: usage.tones
    readonly property var days: usage.days
    readonly property bool loading: !usage.reading && !usage.failed
    readonly property bool narrow: width < 255
    readonly property real peak: Math.max(1, ...days.map(d => d.tokens))
    readonly property real total: days.reduce((sum, d) => sum + d.tokens, 0)
    readonly property real average: days.length ? total / days.length : 0
    function barHeight(tokens) { return tokens ? Math.max(2, Math.round(68 * tokens / peak)) : 1 }
    property string selected: ""
    readonly property int index: selected ? days.findIndex(d => d.date === selected) : 6
    readonly property var day: days[index] ?? days[6]
    spacing: 12
    onIndexChanged: if (index < 0) selected = ""

    function count(n) {
        n = Number(n.toPrecision(3))
        for (const [scale, unit] of [[1e9, "B"], [1e6, "M"], [1e3, "k"]]) {
            if (n >= scale) return Number((n / scale).toPrecision(3)) + unit
        }
        return String(Math.round(n))
    }
    function tokenLabel(n, compact = false) {
        return (compact ? count(n) : n) + (n === 1 ? " token" : " tokens")
    }
    function dateLabel(i, full = false) {
        if (!days[i]) return ""
        if (i === 6 && !full) return "Today"
        return Qt.formatDate(new Date(days[i].date + "T12:00:00"), full ? "ddd d MMM" : "ddd")
    }
    function choose(i, byPointer) {
        selected = i === 6 ? "" : days[i].date
        chartHover.keyboardNavigation = !byPointer
        disclosure.expand(byPointer)
        if (byPointer) forceActiveFocus()
        else buttons.itemAt(i).forceActiveFocus()
    }
    Connections {
        target: root.usage
        function onRefresh() { root.forceActiveFocus() }
    }
    Keys.onLeftPressed: if (total) choose((index + 6) % 7, false)
    Keys.onRightPressed: if (total) choose((index + 1) % 7, false)
    function handleEscape() { return disclosure.collapseAndFocus() }
    function duration(minutes) {
        if (minutes < 60) return minutes + "m"
        if (minutes < 1440) return Math.floor(minutes / 60) + "h " + minutes % 60 + "m"
        return Math.floor(minutes / 1440) + "d " + Math.floor(minutes / 60) % 24 + "h"
    }

    component Label: Text {
        font.family: root.tones.family
        font.pixelSize: root.narrow ? 10 : 12
        color: root.tones.ink
        textFormat: Text.PlainText
        elide: Text.ElideRight
        maximumLineCount: 1
    }
    component Caption: Label { color: root.tones.muted }
    component Rule: Rectangle { width: root.width; height: 1; color: root.tones.line }
    component Stats: Row {
        required property var entries
        width: root.width
        Repeater {
            model: parent.entries
            delegate: Column {
                required property var modelData
                required property int index
                width: root.width / 3
                spacing: 2
                Label {
                    width: parent.width
                    horizontalAlignment: parent.index === 0 ? Text.AlignLeft : parent.index === 1 ? Text.AlignHCenter : Text.AlignRight
                    text: parent.modelData[0]
                    font.bold: true
                }
                Caption {
                    width: parent.width
                    horizontalAlignment: parent.index === 0 ? Text.AlignLeft : parent.index === 1 ? Text.AlignHCenter : Text.AlignRight
                    text: parent.modelData[1]
                }
            }
        }
    }

    Column {
        width: root.width
        visible: root.loading || root.total > 0
        Item {
            width: root.width
            height: 43
            Label {
                anchors.baseline: sum.baseline
                text: "Daily tokens"
                font.pixelSize: 14
                font.bold: true
            }
            Label {
                id: sum
                anchors.right: parent.right
                text: root.loading ? "—" : root.count(root.total)
                font.pixelSize: root.narrow ? 19 : 23
                font.bold: true
            }
            Caption { anchors.top: sum.bottom; text: "Last 7 days" }
            Caption {
                anchors.top: sum.bottom
                anchors.right: parent.right
                text: root.loading ? "" : "Avg " + root.count(root.average)
            }
        }
        Item {
            width: root.width
            height: 99
            Rectangle {
                visible: root.average > 0
                width: parent.width
                height: 1
                y: 74 - root.barHeight(root.average)
                color: Qt.alpha(root.tones.muted, 0.45)
            }
            ListHover { id: chartHover }
            Repeater {
                id: buttons
                model: 7
                delegate: PanelButton {
                    id: button
                    required property int index
                    readonly property real tokens: root.days[index]?.tokens ?? 0
                    readonly property bool chosen: !root.loading && root.index === index
                    enabled: !!root.day
                    x: index * width
                    width: root.width / 7
                    height: parent.height
                    tones: root.tones
                    labelOpacity: 0
                    label: root.dateLabel(index, true) + ", " + root.tokenLabel(tokens)
                    Accessible.selected: chosen
                    hoverEnabled: chartHover.hoverEnabled
                    activeFocusOnTab: activeFocus || chosen
                    radius: 6
                    onActivated: byPointer => root.choose(index, byPointer)
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 74 - height
                        width: Math.round(button.width * 0.54)
                        height: root.barHeight(button.tokens)
                        topLeftRadius: 4
                        topRightRadius: 4
                        color: button.chosen ? root.tones.accent : Qt.alpha(root.tones.muted, 0.55)
                    }
                    Label {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 79
                        text: root.dateLabel(button.index)
                        font.pixelSize: root.narrow ? 9 : 11
                        font.bold: button.chosen
                        color: button.chosen ? root.tones.accent : root.tones.muted
                    }
                }
            }
        }
        DisclosureButton {
            id: disclosure
            x: -Style.pillIconPadding
            width: root.width + 2 * Style.pillIconPadding
            tones: root.tones
            enabled: !!root.day
            label: root.dateLabel(root.index, true) + ", " + root.tokenLabel(root.day?.tokens ?? 0)
            Label {
                anchors.verticalCenter: parent.verticalCenter
                x: Style.pillIconPadding
                text: root.loading ? "Reading Codex sessions…" : root.dateLabel(root.index, true)
            }
            Label {
                anchors.right: arrow.left
                anchors.rightMargin: 5
                anchors.verticalCenter: parent.verticalCenter
                text: root.loading ? "" : root.tokenLabel(root.day?.tokens ?? 0, true)
                font.bold: true
            }
            Glyph {
                id: arrow
                visible: !root.loading
                anchors.rightMargin: Style.pillIconPadding
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                size: 14
                family: root.tones.family
                icon: "󰅀"
                fallback: "⌄"
                tint: root.tones.muted
                rotation: disclosure.chevronRotation
            }
        }
        Item {
            width: root.width
            height: summary.implicitHeight * disclosure.heightFraction
            visible: !root.loading && disclosure.showing
            clip: true
            Column {
                id: summary
                width: root.width
                spacing: 10
                opacity: disclosure.reveal
                Caption { visible: !root.day?.tokens; text: "No usage recorded." }
                Stats {
                    visible: !!root.day?.tokens
                    entries: [[root.day?.turns ?? 0, "Turns"], [root.day?.sessions ?? 0, "Sessions"],
                              [root.day?.turns ? root.count(root.day.tokens / root.day.turns) : "—", "Per turn"]]
                }
                Column {
                    visible: !!root.day?.tokens
                    width: root.width
                    spacing: 5
                    component ModelRow: Item {
                        id: row
                        property var entry: null
                        width: root.width
                        height: name.implicitHeight
                        Label {
                            id: name
                            width: parent.width * 0.5
                            text: row.entry?.name ?? (models.count > 5 ? "Models (" + models.count + ")" : "Model")
                            color: row.entry ? root.tones.ink : root.tones.muted
                            HoverHandler { id: hover }
                            PanelHint { tones: root.tones; label: name.text; requested: name.truncated && hover.hovered }
                        }
                        Label {
                            anchors.right: parent.right
                            anchors.rightMargin: parent.width * 0.28
                            text: row.entry?.turns ?? "Turns"
                            color: name.color
                        }
                        Label {
                            anchors.right: parent.right
                            text: row.entry ? root.count(row.entry.tokens) : "Tokens"
                            color: name.color
                        }
                    }
                    ModelRow { id: columns }
                    ListView {
                        id: models
                        width: root.width
                        height: Math.max(0, Math.min(5, count) * (columns.height + spacing) - spacing)
                        activeFocusOnTab: activeFocus || count > 5
                        keyNavigationEnabled: false
                        Keys.onDownPressed: incrementCurrentIndex()
                        Keys.onUpPressed: decrementCurrentIndex()
                        onActiveFocusChanged: if (activeFocus) positionViewAtIndex(currentIndex, ListView.Contain)
                        highlightMoveDuration: 0
                        highlightResizeDuration: 0
                        spacing: 5
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        PanelScroll on contentY {
                            widget: root.usage
                            onScrolled: if (models.activeFocus) root.forceActiveFocus()
                        }
                        // Update rows in place so a count change doesn't reset the viewport.
                        model: ListModel { id: rows }
                        readonly property var incoming: root.day?.models ?? []
                        property string date: ""
                        onIncomingChanged: {
                            const sameDay = date === root.day?.date
                            const name = sameDay && activeFocus && currentIndex >= 0
                                ? rows.get(currentIndex)?.name : undefined
                            date = root.day?.date ?? ""
                            for (let i = 0; i < incoming.length; ++i) rows.set(i, incoming[i])
                            if (rows.count > incoming.length)
                                rows.remove(incoming.length, rows.count - incoming.length)
                            if (!sameDay) {
                                currentIndex = rows.count ? 0 : -1
                                positionViewAtBeginning()
                            } else if (name !== undefined) {
                                const next = incoming.findIndex(row => row.name === name)
                                if (next >= 0) currentIndex = next
                            }
                        }
                        delegate: ModelRow {
                            required property var model
                            entry: model
                            FocusRing {
                                focused: models.activeFocus && parent.ListView.isCurrentItem
                                tones: root.tones
                                radius: 3
                            }
                        }
                    }
                }
                Rule { visible: !!root.day?.tokens }
                Stats {
                    visible: !!root.day?.tokens
                    entries: [[root.count(root.day?.input ?? 0), "Input"],
                              [root.day?.input ? Math.round(100 * root.day.cached / root.day.input) + "%" : "—", "Cached"],
                              [root.count(root.day?.output ?? 0), "Output"]]
                }
            }
        }
    }

    Rule { visible: root.total > 0 }
    Column {
        visible: root.usage.limits.length > 0
        width: root.width
        spacing: 9
        SystemClock { id: clock; precision: SystemClock.Minutes }
        Item {
            width: root.width
            height: heading.implicitHeight
            Caption { id: heading; text: "Quota left now" }
            Caption { anchors.right: parent.right; text: "Resets in" }
        }
        Repeater {
            model: root.usage.limits
            delegate: Item {
                id: limit
                required property var modelData
                width: root.width
                height: period.implicitHeight
                readonly property var warning: root.usage.quotaWarning(modelData.left)
                Label {
                    id: period
                    text: limit.modelData.minutes === 10080 ? "Weekly" : limit.modelData.minutes === 300 ? "5-hour"
                        : root.duration(limit.modelData.minutes)
                }
                ProgressTrack {
                    anchors.left: parent.left
                    anchors.leftMargin: root.narrow ? 46 : 60
                    anchors.right: percent.left
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    height: 5
                    value: limit.modelData.left / 100
                    color: root.tones.line
                    fillColor: limit.warning ?? (limit.modelData.left === root.usage.remaining ? root.tones.accent : root.tones.ink)
                }
                Label {
                    id: percent
                    width: root.narrow ? 30 : 40
                    anchors.right: parent.right
                    anchors.rightMargin: root.narrow ? 60 : 80
                    horizontalAlignment: Text.AlignRight
                    color: limit.warning ? Style.readable(limit.warning, root.tones) : root.tones.ink
                    text: Math.round(limit.modelData.left) + "%"
                    font.bold: true
                }
                Caption {
                    anchors.right: parent.right
                    text: root.duration(Math.max(0, Math.ceil((limit.modelData.reset - clock.date.getTime() / 1000) / 60)))
                }
            }
        }
    }
    PanelNote {
        tones: root.tones
        visible: root.total > 0 && !root.usage.limits.length
        text: "No current quota in local sessions."
    }
    PanelNote {
        tones: root.tones
        visible: !!text
        text: root.usage.failed ? "Could not read Codex usage. Retrying…"
            : root.loading ? ""
            : root.usage.reading?.partial ? "Some Codex sessions could not be read."
            : !root.total ? "No local Codex usage in the last 7 days." : ""
    }
}
