"""Use real Quickshell discovery and transport on a private MPRIS bus."""

import hashlib
import json
import shutil
import subprocess
import sys
import time
import unittest
from pathlib import Path

from .pleat_cli import ROOT, snapshot
from .sway import SwayTest


class MediaTest(SwayTest):
    def setUp(self):
        super().setUp()
        address = f"unix:path={self.home}/bus"
        self.env["DBUS_SESSION_BUS_ADDRESS"] = address
        self.start("dbus-daemon", "--session", "--nofork", "--address=" + address)
        self.wait_for((self.home / "bus").is_socket)
        layout = self.home / "pleat.yaml"
        layout.write_text("islands: [{widgets: [media, audio]}]\n"
                          "widgets: {media: {show_label: true, popup: {duration: 0, width: 240}}}")
        self.env["PLEAT_SNAPSHOT"] = json.dumps(snapshot(layout))
        self.env["PLEAT_EXECUTABLE"] = str(ROOT / "pleat")
        shell = shutil.copytree(ROOT / "ui", self.home / "ui")
        source = shell / "shell.qml"
        source.write_text(source.read_text().replace("import QtQuick", "import QtQuick\nimport QtTest")
                          .replace("id: panel", """
            id: panel
            TestCase { id: keys; when: false }
            property int standaloneLoads: 0
            Component { id: standalone; Item { Component.onCompleted: panel.standaloneLoads++ } }
        """)
                          .replace('target: "pleat"', """
            target: "pleat"
            function drive(action: string): string {
                const popup = panel.popup
                const button = bar.findWidget("media")
                if (action === "shortcutFocused") return String(!!bar.Window.activeFocusItem?.parent?.shortcut)
                if (action === "keyboard") return String(panel.windowActive && bar.navigating)
                if (action === "cancelTimer") { bar.findWidget("timer").provider.cancel(); return "" }
                if (action === "cancelVisibleTimer") {
                    const timer = bar.findWidget("timer").provider
                    const face = find(bar, i => i instanceof PressFace && i.visible
                        && i.parent?.provider === timer && !i.parent.shortcut)
                    const shortcut = find(bar, i => i instanceof PressFace && i.visible
                        && i.parent?.shortcut === timer.activityShortcut)
                    if (!face || face.opacity < 1 || !shortcut || shortcut.opacity < 1) return ""
                    timer.cancel()
                    if (bar.islandFeedback.clock.keyboardTarget) return "interactive"
                    if (!face.visible || !face.opacity) return "gone"
                    return shortcut.visible && shortcut.opacity === face.opacity ? "fading" : "dimmed"
                }
                if (action === "startTimer") { bar.findWidget("timer").provider.start(); return "" }
                if (action === "watchSide") { button.provider.panel = standalone; return "" }
                if (action === "sideLoads") return String(panel.standaloneLoads)
                if (action.startsWith("interrupt ")) {
                    const mode = action.slice(10)
                    const clock = () => keys.mouseClick(bar, bar.width / 2, bar.height / 2)
                    const frame = host => [host.x, host.y, host.width, host.height]
                    const shared = () => island.visible && side.visible && side.painted && !island.painted
                        && JSON.stringify(frame(side)) === JSON.stringify(frame(island))
                    if (["early", "earlySide", "momentum", "anchor", "closing", "closingSide"].includes(mode)) {
                        const from = ["early", "anchor", "closing"].includes(mode) ? island : side
                        const closing = mode.startsWith("closing")
                        if (closing) (from === island ? bar.findWidget("bar.clock") : button).click("left")
                        if (from === island) clock()
                        else button.click("left", true)
                        if (closing) {
                            for (let i = 0; i < 100 && from.extent > 0.95; ++i) keys.wait(5)
                        } else {
                            for (let i = 0; i < 120 && from.fold < 0.68; ++i) keys.wait(5)
                        }
                        if (mode === "anchor") {
                            // The body starts closing before the clock gives up its width.
                            const [,, width, height] = frame(island)
                            clock()
                            for (let i = 0; i < 80 && island.height > height * 0.95; ++i) keys.wait(5)
                            if (island.height >= height || Math.abs(island.width - width) > 0.01)
                                return "clock moved with closing body"
                            const partial = frame(island)
                            clock()
                            if (JSON.stringify(frame(island)) !== JSON.stringify(partial)) return "reopen jumped"
                            for (let i = 0; i < 80 && island.height <= partial[3]; ++i) keys.wait(5)
                            if (island.height <= partial[3]) return "did not reopen"
                        }
                        if (mode === "momentum") {
                            // Each click must keep the visible frame and carry the old
                            // direction briefly before the panel turns around.
                            function reverse(direction) {
                                const before = frame(side)
                                button.click("left", true)
                                if (JSON.stringify(frame(side)) !== JSON.stringify(before)) return false
                                for (let i = 0; i < 80 && side.width === before[2]; ++i) keys.wait(5)
                                return direction * (side.width - before[2]) > 0
                            }
                            if (!reverse(1)) return "lost opening momentum"
                            for (let i = 0; i < 120 && side.viewport.opacity > 0.5; ++i) keys.wait(5)
                            if (!reverse(-1)) return "lost closing momentum"
                        }
                        function content() {
                            const view = from.viewport
                            const point = view.mapToItem(panel.contentItem, 40, 30)
                            return [view.scale, point.x, point.y, view.opacity]
                        }
                        const initial = content()
                        const before = frame(from)
                        if (from.joined) {
                            before[1] -= from.triggerSize
                            before[3] += from.triggerSize
                        }
                        if (from === island) button.click("left", true)
                        else clock()
                        return JSON.stringify([before, frame(side), shared(), initial, content()])
                    }
                    button.click("left", true)
                    for (let i = 0; i < 40 && side.viewport.opacity < 0.45; ++i) keys.wait(5)
                    if (!shared()) return "no shared frame"
                    const before = JSON.stringify(frame(side))
                    const ink = island.viewport.opacity * island.opacity
                    if (mode === "escape") keys.keyClick(Qt.Key_Escape)
                    else button.click("left", true)
                    if (mode === "reopen" || mode === "reopenIsland") {
                        for (let i = 0; i < 20 && side.opacity > 0.75; ++i) keys.wait(5)
                        const start = side.opacity
                        if (start <= 0 || start >= 1) return "missed fade"
                        if (mode === "reopen") button.click("left", true)
                        else clock()
                        if (JSON.stringify(frame(side)) !== before || side.opacity !== start) return "snap"
                        let last = start
                        let recovered = false
                        for (let i = 0; i < 80 && side.moving; ++i) {
                            if (side.opacity < last) return "still fading"
                            if (side.opacity > start && side.opacity < 1) recovered = true
                            last = side.opacity
                            keys.wait(5)
                        }
                        const target = mode === "reopen" ? side : island
                        return recovered && target.opened && !target.moving && target.opacity === 1 ? "open" : "stuck"
                    }
                    for (let i = 0; i < 80 && (side.visible || island.visible); ++i) {
                        if (!shared() || JSON.stringify(frame(side)) !== before) return "jump"
                        if (island.viewport.opacity * island.opacity > ink + 0.001) return "reappeared"
                        keys.wait(5)
                    }
                    return side.visible || island.visible ? "stuck" : "closed"
                }
                if (action === "reverseTravel") {
                    button.click("left", true)
                    for (let i = 0; i < 30 && side.viewport.opacity < 0.05; ++i) keys.wait(5)
                    function frame() {
                        return [side.x, side.y, side.width, side.height,
                                side.viewport.opacity, island.viewport.opacity]
                    }
                    const before = frame()
                    const aligned = island.x === side.x && island.y === side.y
                        && island.width === side.width && island.height === side.height
                    const painted = side.painted && !island.painted && side.opacity === 1
                    const pages = side.viewport.opacity > 0 && island.viewport.opacity > 0
                    keys.mouseClick(bar, bar.width / 2, bar.height / 2)
                    return JSON.stringify([before, frame(), aligned, painted, pages])
                }
                if (action === "handoff") {
                    if (!island.currentPage?.active || !side.currentPage?.active) return "single"
                    if (island.opened === side.opened || !island.joined || side.joined) return "invalid"
                    if (island.opacity <= 0 || island.opacity >= 1 || side.opacity <= 0 || side.opacity >= 1)
                        return "waiting"
                    const background = find(bar, item => item.dynamic === true && item.drop > 0)
                    if (!background || background.opacity !== island.opacity) return "opaque background"
                    if (side.width !== side.targetWidth || side.height !== side.targetHeight
                            || island.height !== island.targetHeight) return "resizing"
                    if (background.scale !== 1 || side.viewport.scale !== 1) return "shrinking"
                    return popup === island ? "to island" : "to side"
                }
                if (action === "opaque") return String(popup.opacity === 1)
                if (action === "unfolded") return String(popup.fold === 1)
                if (action === "switched") return String(popup.transfer === 1)
                if (action === "settled") return String(!popup.owner)
                if (action === "right") { button.click("right"); return "" }
                if (action === "open") { button.click("left", true); return "" }
                if (action.startsWith("level ")) {
                    const feedback = bar.islandFeedback
                    const levels = action.slice(6).split(" ").map(Number)
                    return JSON.stringify(levels.map(value => {
                        feedback.show(bar.findWidget("audio").provider, Math.abs(value), value < 0)
                        keys.compare(feedback.level, Math.abs(value))
                        return feedback.fillLevel
                    }))
                }
                if (action === "fill") return String(bar.islandFeedback.fillLevel)
                if (action === "instantMeter") {
                    bar.findWidget("audio").provider.feedback(45, false)
                    return String(bar.islandFeedback.progress)
                }
                if (action === "mute") { bar.findWidget("audio").provider.feedback(60, true); return "" }
                if (action === "expireTimer") {
                    bar.findWidget("timer").provider.deadline = Date.now() - 1
                    return ""
                }
                if (action === "completion") {
                    const notice = bar.islandFeedback.completion
                    return notice.visible && notice.opacity === 1 ? notice.message : ""
                }
                if (action === "playerHeight") return String(popup.height)
                if (action === "meterShowing") return String(bar.islandFeedback.showing)
                if (action === "meter") {
                    const feedback = bar.islandFeedback
                    return feedback.meter.visible && feedback.muted ? "Muted" : ""
                }
                if (action === "middleClock" || action === "rightClock") {
                    keys.mouseClick(bar, bar.width / 2, bar.height / 2,
                                    action === "middleClock" ? Qt.MiddleButton : Qt.RightButton)
                    return ""
                }
                if (action === "clockEdge") {
                    const label = bar.findWidget("bar.clock").clockLabel
                    keys.mouseClick(label, label.width - 3, label.height / 2)
                    return ""
                }
                if (action === "clockWidths") {
                    const time = bar.findWidget("bar.clock")
                    return JSON.stringify([time.width, time.clockLabel.width])
                }
                if (action === "clockCenter") {
                    const time = bar.findWidget("bar.clock")
                    return String(time.mapToItem(panel.contentItem, time.width / 2, 0).x)
                }
                if (action === "hoverShortcut" || action === "leaveShortcut") {
                    keys.mouseMove(bar, bar.width / 2 + (action === "hoverShortcut" ? 65 : 0), bar.height / 2)
                    return ""
                }
                if (action === "joined") return String(popup.joined)
                if (action === "compactWave") {
                    const badge = find(bar, i => i instanceof ActivityBadge && i.visible)
                    if (!badge || !find(badge, i => i instanceof MediaWave && i.visible)) return "missing"
                    keys.mouseClick(badge)
                    return "ok"
                }
                if (action.startsWith("at ")) {
                    keys.mouseClick(bar, bar.width / 2 + Number(action.slice(3)), bar.height / 2)
                    return ""
                }
                if (action === "clock" || action === "wave" || action === "middleRight") {
                    const offset = action === "clock" ? 0 : action === "wave" ? -48 : 64
                    keys.mouseClick(bar, bar.width / 2 + offset, bar.height / 2,
                                    action === "middleRight" ? Qt.MiddleButton : Qt.LeftButton)
                    return ""
                }
                if (action === "geometry") return JSON.stringify([popup.width, popup.currentPage.width])
                if (action === "reverse") {
                    keys.mouseClick(bar, bar.width / 2, bar.height / 2, Qt.MiddleButton)
                    popup.transfer = 0.5
                    const outgoing = button.islandPage.width
                    const narrow = popup.currentPage.width
                    const pages = [button.islandPage, popup.currentPage]
                    const steady = pages.every(page => page.scale === 1 && page.opacity > 0 && page.opacity < 0.25)
                    const interactive = pages.some(page => page.enabled)
                    keys.mouseClick(bar, bar.width / 2, bar.height / 2)
                    return JSON.stringify([outgoing, narrow, popup.currentPage.width, steady, interactive])
                }
                if (action === "panelCenter") return String(popup.x + popup.width / 2)
                if (action === "panelTop") return String(popup.y - bar.height)
                if (action.startsWith("fold ")) {
                    popup.fold = Number(action.slice(5))
                    if (!keys.waitForRendering(popup, 1000)) return "missing"
                    return JSON.stringify([popup.width, popup.height, popup.viewport.opacity])
                }
                if (action === "close" || action === "headerEnd") {
                    const edge = popup.width / 2 - 23
                    keys.mouseClick(bar, bar.width / 2 + (action === "close" ? -edge : edge), bar.height / 2)
                    return ""
                }
                function find(item, match) {
                    if (match(item)) return item
                    for (const child of item.children) {
                        const result = find(child, match)
                        if (result) return result
                    }
                }
                if (action === "art" || action === "scrollArt" || action === "artBounds") {
                    const tile = find(popup.currentPage.item, i => i instanceof MediaTile && i.visible)
                    const title = find(popup.currentPage.item, i => i instanceof RevealText && i.visible && i.text === "Night Drive")
                    if (!tile || !title) return "waiting"
                    if (action === "artBounds") {
                        const point = tile.mapToItem(panel.contentItem, 0, 0)
                        return JSON.stringify([Math.round(point.x), Math.round(point.y), tile.width])
                    }
                    const scroll = find(popup.currentPage.item, i => i.panelScroll)
                    if (action === "scrollArt") scroll.contentY = 12
                    const pos = tile.mapToItem(title.parent, tile.width, tile.height / 2)
                    const loaded = !!find(tile, i => i instanceof Image && i.status === Image.Ready)
                    return JSON.stringify([Math.round(-pos.x), Math.round(pos.y) - Math.ceil(title.parent.height / 2), loaded, scroll.contentY])
                }
                if (action === "wave red tint") {
                    const wave = find(bar, i => i instanceof MediaWave && i.visible)
                    return String(!!wave && wave.ink.r > wave.ink.b && wave.ink.r > wave.ink.g)
                }
                if (action === "wavePhase") {
                    const wave = find(bar, i => i.visible && i.moving && i.phase !== undefined)
                    return wave ? String(wave.phase) : "still"
                }
                if (action === "enterActivity" || action === "spaceActivity" || action === "waveReady") {
                    const hit = find(bar, i => i.activeFocusOnTab && i.visible && i.enabled && i.parent?.media === button.provider)
                    if (!hit) return "waiting"
                    if (action === "waveReady") return "ready"
                    hit.forceActiveFocus()
                    if (action === "spaceActivity") { keys.keyClick(Qt.Key_Space); return "" }
                    keys.keyClick(Qt.Key_Return)
                    return panel.popup.joined && panel.popup.fold === 1 ? "open" : "opening"
                }
                if (action === "escape") { keys.keyClick(Qt.Key_Escape); return String(popup.fold) }
                if (action === "stack" || action === "stackKey") {
                    const control = find(bar, i => i.visible && i.enabled && i.label === "Switch right activity")
                    if (!control) return "waiting"
                    if (action === "stackKey") {
                        control.forceActiveFocus()
                        keys.keyClick(Qt.Key_Return)
                    } else {
                        // The painted circle extends beyond the focus ring.
                        const button = control.parent
                        keys.mouseClick(button, button.width - 1, button.height / 2)
                    }
                    return "opened"
                }
                if (action === "stackLeft") {
                    keys.mouseClick(bar, bar.width / 2 - 60, bar.height / 2, Qt.RightButton)
                    return ""
                }
                if (action === "previousChoice") { keys.keyClick(Qt.Key_Up); return "" }
                const page = popup.currentPage?.item
                if (action === "calendar zone") {
                    const zone = find(page, i => i.visible && i.label === "Time zone" && i.activated)
                    const copy = find(page, i => i.visible && i instanceof CopyButton)
                    if (!zone || !copy) return "missing"
                    return copy.mapToItem(page, copy.width, 0).x <= zone.mapToItem(page, 0, 0).x ? "inline" : "overlap"
                }
                if (action === "popup red tint") return String(popup.color.r > popup.bottomColor.r
                    && popup.color.g < popup.bottomColor.g)
                if (action.startsWith("queue ")) {
                    const trigger = find(popup.joined ? bar : page, i => i.label === "Up next")
                    if (action === "queue visible") return String(!!trigger?.visible)
                    if (action === "queue open") {
                        if (!trigger?.visible || !trigger.enabled) return "waiting"
                        keys.mouseClick(trigger)
                        return "clicked"
                    }
                    const view = find(page, i => i instanceof MediaQueue)
                    if (!view) return "closed"
                    const list = find(view, i => i instanceof ListView)
                    if (action === "queue covers") {
                        return JSON.stringify([0, 1, 2].map(index => {
                            const row = list.itemAtIndex(index)
                            const image = row && find(row, i => i instanceof MediaTile)?.image
                            return [image?.source.toString(), image?.status === Image.Ready]
                        }))
                    }
                    if (action === "queue scroll") {
                        list.forceActiveFocus()
                        list.currentIndex = 5
                        list.contentY = view.rowHeight * 3
                    }
                    if (action === "queue delete") keys.keyClick(Qt.Key_Delete)
                    if (action === "queue down") keys.keyClick(Qt.Key_Down)
                    if (action === "queue permissions") {
                        const q = view.queue
                        return JSON.stringify([q.canEdit("remove", 0), q.canEdit("play_next", 1),
                            q.canEdit("play_last", 0), q.canEdit("move", 0, 1)])
                    }
                    if (action === "queue refresh") view.queue.refresh()
                    if (action === "queue position") {
                        const top = list.indexAt(1, list.contentY + 1)
                        return JSON.stringify([list.model[top]?.uid, list.model[list.currentIndex]?.uid])
                    }
                    if (action === "queue offset" || action === "queue grab hint") {
                        if (action === "queue grab hint") {
                            keys.mousePress(list, list.width / 2, 20)
                            keys.mouseMove(list, list.width / 2 - 15, 20)
                            keys.mouseMove(list, list.width / 2 - 30, 20)
                            keys.wait(100)
                        }
                        const title = index => find(list.itemAtIndex(index), i => i instanceof Text
                            && i.text === list.model[index].title).mapToItem(list, 0, 0).x
                        const offset = title(0) - title(1)
                        if (action === "queue grab hint") keys.mouseRelease(list, list.width / 2 - 30, 20)
                        return String(offset)
                    }
                    if (action === "queue first visible") {
                        const row = list.itemAtIndex(0)
                        if (!row) return "false"
                        const top = row.mapToItem(page, 0, 0).y
                        return String(top >= 0 && top + row.height <= page.height)
                    }
                    if (action === "queue labels") {
                        const labels = []
                        find(page, i => {
                            if (i.visible && i instanceof Text && i.text) labels.push(i.text)
                            return false
                        })
                        return JSON.stringify(labels)
                    }
                    if (action === "queue drag") keys.mouseDrag(list, list.width - 12, 25, -40, 100)
                    if (action === "queue up") {
                        list.forceActiveFocus()
                        keys.keyClick(Qt.Key_Down)
                        keys.keyClick(Qt.Key_Up, Qt.ControlModifier)
                    }
                    if (action.startsWith("queue swipe ")) {
                        const [dx, row = 0] = action.slice(12).split(" ").map(Number)
                        keys.mouseDrag(list, list.width / 2, row * view.rowHeight + 20, dx, 0,
                                       Qt.LeftButton, Qt.NoModifier, 40)
                    }
                    if (action === "queue undo") keys.mouseClick(find(page, i => i.label === "Undo"))
                    if (action === "queue pause") keys.mouseClick(find(page, i => i.visible && i.label === "Pause"))
                    if (action === "queue play") keys.mouseClick(find(page, i => i.visible && i.label === "Play"))
                    if (action === "queue transport") {
                        const controls = find(page, i => i.visible && i instanceof MediaTransport)
                        return JSON.stringify(controls.children.filter(i => i.visible && i.label).map(i => i.label))
                    }
                    return JSON.stringify([list.count, list.model[0]?.title, view.queue.editable, view.queue.error])
                }
                function playButton() {
                    return find(page, i => i instanceof PanelButton && ["Pause", "Play"].includes(i.Accessible.name))
                }
                if (action.startsWith("playback ")) {
                    const control = page
                        ? playButton()
                        : find(bar, i => i.activeFocusOnTab && i.parent?.shortcut === button.provider.activityShortcut)
                    if (!control?.visible || !control.enabled) return "waiting"
                    if (action === "playback label") return control.Accessible.name
                    const glyph = find(page ? control : control.parent, i => i instanceof SwapGlyph)
                    if (action === "playback feedback") {
                        if (glyph.animate) return "fade"
                        return glyph.current.opacity === 1 ? "instant" : "fading"
                    }
                    keys.mouseMove(control, control.width / 2, control.height / 2)
                    control.forceActiveFocus()
                    if (action === "playback click") keys.mouseClick(control)
                    else keys.keyClick(Qt.Key_Space)
                    return ""
                }
                if (action.startsWith("transport")) {
                    const control = playButton()
                    const y = control.height / 2
                    if (action === "transportY") return String(control.mapToItem(bar, 0, y).y)
                    if (action === "transportPressEdge") keys.mousePress(control, 0, y)
                    if (action === "transportPress") keys.mousePress(control, control.width / 2, y)
                    if (action === "transportLeave") keys.mouseMove(control, -10, y)
                    if (action === "transportReturn") keys.mouseMove(control, 0, y)
                    if (action === "transportRelease") keys.mouseRelease(control, 0, y)
                    const face = find(control, i => i instanceof PressFace)
                    if (action === "transportState") return JSON.stringify([control.scale, control.opacity, face.scale])
                    return JSON.stringify([face.scale, face.opacity])
                }
                if (action.startsWith("pick ")) {
                    const row = find(page, i => i.choose && i.label === action.slice(5))
                    if (!row) return "missing"
                    keys.mouseClick(row)
                    return ""
                }
                const players = find(popup.joined ? bar : page, item => item instanceof MediaPlayerSelector)
                if (action === "headerReady") return String(bar.islandFeedback.clock.header.enabled && !!players?.visible)
                if (action === "compactPlayer") {
                    const time = bar.findWidget("bar.clock")
                    const edge = players.mapToItem(time, players.width, 0).x
                    if (edge > 0.5) return "overlaps clock"
                    if (find(players.contentItem, item => item.visible && item.truncated)) return "clipped label"
                    keys.mouseMove(players)
                    return find(players.parent, item => item instanceof PanelHint && item.active)?.label ?? ""
                }
                if (action === "toggleDuration") {
                    const duration = find(page, item => item instanceof MediaDuration)
                    keys.mouseClick(duration)
                    return duration.label
                }
                if (action === "playerClick") {
                    keys.mouseClick(players)
                    return ""
                }
                if (action === "focusedPlayer") {
                    if (!players.popup.visible) return players.visualFocus ? "selector" : "none"
                    const current = players.model[players.highlightedIndex]
                    return current ? players.describe(current).label : "none"
                }
                if (action === "hoverAndMove") {
                    const old = players.popup.contentItem.itemAtIndex(0)
                    keys.mouseMove(old, 5, 5)
                    keys.keyClick(Qt.Key_Down)
                    return String(old.pointed)
                }
                if (action === "players") {
                    players.forceActiveFocus(Qt.TabFocusReason)
                    keys.keyClick(Qt.Key_Space)
                    return players.popup.visible ? "" : "missing"
                }
                if (action === "nextPlayer") {
                    keys.keyClick(Qt.Key_Down)
                    return players.model[players.highlightedIndex]?.player?.identity ?? "missing"
                }
                if (action === "confirm") { keys.keyClick(Qt.Key_Return); return "" }
                if (action.startsWith("choose ")) {
                    if (!players.popup.visible) return "missing"
                    const index = players.model.findIndex(row => players.describe(row).label === action.slice(7))
                    players.popup.contentItem.positionViewAtIndex(index, ListView.Contain)
                    const row = players.popup.contentItem.itemAtIndex(index)
                    if (!row) return "missing"
                    keys.mouseClick(row)
                    return ""
                }
                if (action.startsWith("playerSubtitle ") || action.startsWith("playerHint ")) {
                    const title = action.slice(action.indexOf(" ") + 1)
                    const index = players.model.findIndex(o => players.describe(o).subtitle === title)
                    const row = players.popup.contentItem.itemAtIndex(index)
                    if (!row) return "missing"
                    if (action.startsWith("playerHint ")) {
                        keys.mouseMove(row, row.width / 2, row.height / 2)
                        const hint = find(row, i => i instanceof PanelHint)
                        return hint?.active ? hint.label : ""
                    }
                    const label = find(row, i => i instanceof Text && i.text === title)
                    if (!label) return "missing"
                    const pos = label.mapToItem(row, 0, 0)
                    return String(label.lineCount === 1 && pos.y + label.paintedHeight <= row.height
                        && pos.x + label.paintedWidth <= row.width - row.rightPadding)
                }
                if (action.startsWith("caption ")) {
                    const text = action.slice(8)
                    const item = find(players.popup.contentItem, i => i.visible && i.text === text)
                        ?? find(page, i => i.visible && i.text === text)
                    return item ? String(item.mapToItem(page, 0, 0).y) : "missing"
                }
                if (action === "modes") {
                    const shuffle = find(page, i => i.visible && i.label === "Shuffle")
                    const repeat = find(page, i => i.visible && i.label?.startsWith("Repeat "))
                    return JSON.stringify([shuffle.selected, repeat.label])
                }
                if (action === "speed") {
                    const speed = find(page, i => i.describe && !i.alignRight && i.visible)
                    if (!speed) return "missing"
                    speed.forceActiveFocus()
                    keys.keyClick(Qt.Key_Space)
                    keys.keyClick(Qt.Key_Down)
                    keys.keyClick(Qt.Key_Down)
                    keys.keyClick(Qt.Key_Return)
                    return speed.model.join(",")
                }
                const item = find(page, i => i.label === action ||
                    (i.label === "Playback position" && action.startsWith("seek")))
                if (!item) return "missing"
                if (!item.enabled || !item.visible) return "disabled"
                if (action === "seekRing") return String(item.children.find(i => i instanceof FocusRing).visible)
                if (action === "seekMotion" || action === "seekSettled" || action === "seekFocused") {
                    const span = item.width - item.thumbSize
                    const handle = item.children.find(child => child.width === item.thumbSize)
                    if (action === "seekSettled") return String(Math.abs(handle.x - item.fraction * span) < 0.001)
                    if (action === "seekFocused") item.forceActiveFocus()
                    const start = handle.x
                    item.seek((start + 0.5) / span)
                    const small = handle.x - start
                    item.seek((start + 20) / span)
                    return JSON.stringify([small, handle.x - start])
                }
                if (action === "seekStart") item.seek(0.5)
                else if (action === "seekEnd") item.released(null)
                else if (action === "seekPreview") keys.mouseMove(item, item.width / 2, 18)
                else if (action === "seekFine") keys.mouseDrag(item, 30, 18, 92, 0, Qt.LeftButton, Qt.ShiftModifier)
                else if (action === "seekKey") keys.keyClick(Qt.Key_Left)
                else item.activated(false)
                return ""
            }
        """))
        self.env["PATH"] = str(self.home) + ":" + self.env["PATH"]
        self.host = self.start("qs", "-n", "-p", shell)
        self.wait_for(lambda: self.ipc("status").returncode == 0)

    def drive(self, action):
        result = self.ipc("drive", action)
        result.check_returncode()
        self.assertNotEqual(result.stdout.strip(), "missing", action)
        return result.stdout.strip()

    def player(self, name, state, *metadata):
        return self.start(sys.executable, "-B", Path(__file__).with_name("mpris_player.py"), name, state, *metadata)

    def external_playback(self, method):
        subprocess.run(["gdbus", "call", "--session", "--dest", "org.mpris.MediaPlayer2.Music",
                        "--object-path", "/org/mpris/MediaPlayer2", "--method", "org.mpris.MediaPlayer2.Player." + method],
                       env=self.env, check=True, capture_output=True)

    def expect(self, **fields):
        def matches():
            state = json.loads(self.ipc("status").stdout)
            media = state["widgets"][0]["media"]
            if all(media[k] == v for k, v in fields.items()):
                return state
        return self.wait_for(matches)

    def dynamic_layout(self, feedback="[]", duration=0):
        path = self.home / "pleat.yaml"
        path.write_text("""
bar: {clock: {interactions: {left: "popup:media"}}}
islands:
  - id: now
    position: center
    widgets: [bar.clock]
    padding: 0
    dynamic: {activities: [media], feedback: FEEDBACK}
  - widgets: [media, audio]
widgets: {media: {popup: {duration: DURATION}}}
""".replace("FEEDBACK", feedback).replace("DURATION", str(duration)))
        self.wait_for(lambda: self.expect()["config"]["revision"] == 2)
        return path

    def test_dynamic_clock_respects_each_binding_even_with_a_paused_player(self):
        path = self.dynamic_layout()
        layout = path.read_text().replace('left: "popup:media"',
            'left: "popup:calendar", middle: "popup:timer", right: "popup:stopwatch"')
        path.write_text(layout)
        self.wait_for(lambda: self.expect()["config"]["revision"] == 3)
        self.drive("clock")
        self.assertEqual(self.expect()["popup"], "calendar")
        self.player("Music", "Paused")
        self.expect(player="Music")
        for click, target in [("clock", None), ("middleClock", "timer"), ("rightClock", "stopwatch"),
                              ("clock", "calendar"), ("clock", None)]:
            self.drive(click)
            self.assertEqual(self.expect()["popup"], target)
        path.write_text(layout.replace('left: "popup:calendar"', 'left: none'))
        self.wait_for(lambda: self.expect()["config"]["revision"] == 4)
        self.drive("clock")
        self.assertIsNone(self.expect()["popup"])

    def test_activity_readings_and_player_share_the_clock_surface(self):
        path = self.dynamic_layout()
        path.write_text(path.read_text().replace('left: "popup:media"',
            'left: "popup:calendar", middle: "popup:timer", right: "popup:stopwatch"')
            .replace("activities: [media]", "activities: [media, timer, stopwatch]")
            + "reduced_motion: true\ndefaults: {popup: {duration: 0}}\n")
        self.wait_for(lambda: self.expect()["config"]["revision"] == 3)
        idle = self.expect()["layout"]["islands"][1]
        self.drive("clock")
        self.assertEqual(self.drive("joined"), "true")
        self.drive("headerEnd")
        self.assertEqual(self.expect()["popup"], "calendar")
        self.drive("middleClock")
        self.assertEqual(self.drive("joined"), "true")
        self.drive("Start")
        self.drive("middleClock")
        timer = self.expect()["layout"]["islands"][1]
        self.assertEqual(float(self.drive("clockCenter")), 640)
        self.assertLess(timer["x"] + timer["width"] - 640, 640 - timer["x"])
        self.assertGreater(timer["width"], idle["width"] + 50)
        self.player("Music", "Playing")
        playing = self.expect(playing=True)["layout"]
        self.assertEqual(self.drive("wavePhase"), "still")
        self.drive("middleRight")
        paused = self.expect(playing=False)
        self.assertIsNone(paused["popup"])
        self.assertEqual(paused["layout"], playing)
        self.drive("middleRight")
        self.expect(playing=True)
        for click, target in [("at 64", "media"), ("at -64", "timer"), ("rightClock", "stopwatch"),
                              ("clock", "calendar"), ("at 64", "media")]:
            self.drive(click)
            self.assertEqual(self.expect()["popup"], target)
            if target == "calendar":
                self.assertEqual(self.drive("calendar zone"), "inline")
            self.assertEqual(self.drive("joined"), "true")
            self.assertEqual(float(self.drive("clockCenter")), 640)
            self.assertEqual(float(self.drive("panelTop")), 0)
        self.assertNotRegex((self.home / "test.log").read_text(),
                            r"TypeError|ReferenceError|Binding loop|Unable to assign|Cannot assign")

    def test_wave_moves_only_during_visible_playback_and_keyboard_controls_are_immediate(self):
        self.dynamic_layout(duration=285)
        (self.home / "cover.ppm").write_bytes(b"P6\n2 2\n255\n" + b"\xff\x00\x00" * 4)
        self.player("Music", "Playing")
        self.expect(playing=True)
        self.wait_for(lambda: self.drive("wave red tint") == "true")
        self.wait_for(lambda: self.drive("wavePhase") != "still")
        phase = self.drive("wavePhase")
        self.wait_for(lambda: self.drive("wavePhase") not in ("still", phase))
        self.wait_for(lambda: self.drive("spaceActivity") != "waiting")
        self.expect(playing=False)
        self.assertEqual(self.drive("wavePhase"), "still")
        self.assertEqual(self.drive("spaceActivity"), "")
        self.expect(playing=True)
        self.assertEqual(self.drive("enterActivity"), "open")
        self.assertEqual(self.expect()["popup"], "media")
        self.assertEqual(self.drive("wavePhase"), "still")
        self.assertEqual(self.drive("escape"), "0")
        self.assertIsNone(self.expect()["popup"])

    def test_last_activity_releases_input_before_fading_and_can_restart(self):
        path = self.dynamic_layout(duration=285)
        path.write_text(path.read_text().replace("activities: [media]", "activities: [media, timer]"))
        self.wait_for(lambda: self.expect()["config"]["revision"] == 3)
        idle = self.expect()["layout"]["islands"][1]["width"]
        for _ in range(2):
            self.drive("startTimer")
            result = self.wait_for(lambda: self.drive("cancelVisibleTimer"))
            self.assertEqual(result, "fading")
        self.wait_for(lambda: self.expect()["layout"]["islands"][1]["width"] == idle)

        layout = "reduced_motion: true\n" + path.read_text()
        for revision, defaults, expected in ((4, "", "fading"), (5, "defaults: {popup: {duration: 0}}", "gone")):
            path.write_text(layout + defaults)
            self.wait_for(lambda: self.expect()["config"]["revision"] == revision)
            self.drive("startTimer")
            self.assertEqual(self.wait_for(lambda: self.drive("cancelVisibleTimer")), expected)
            self.wait_for(lambda: self.expect()["layout"]["islands"][1]["width"] == idle)

    def test_meter_glides_only_on_repeats_and_stops_for_mute(self):
        path = self.dynamic_layout("[audio]")

        def readings(*values):
            return json.loads(self.drive("level " + " ".join(map(str, values))))

        self.assertEqual(readings(20), [20])
        self.wait_for(lambda: self.drive("meterShowing") == "true")
        # Separate taps can share the same visible overlay.
        time.sleep(0.2)
        self.assertEqual(readings(40, 60), [40, 40])
        self.wait_for(lambda: self.drive("fill") == "60")
        self.assertEqual(readings(60, 80, -80, 65, 45), [60, 60, 0, 65, 65])
        self.wait_for(lambda: self.drive("fill") == "45")

        path.write_text("reduced_motion: true\n" + path.read_text())
        self.wait_for(lambda: self.expect()["config"]["revision"] == 3)
        self.assertEqual(readings(30), [30])
        self.wait_for(lambda: self.drive("meterShowing") == "true")
        self.assertEqual(readings(70, 80), [70, 80])

    def test_waveform_toggles_the_fold_and_feedback_obeys_its_own_motion_setting(self):
        path = self.dynamic_layout("[audio]", duration=285)
        path.write_text(path.read_text().replace("widgets: {media:", "widgets: {audio: {popup: {duration: 0}}, media:"))
        self.wait_for(lambda: self.expect()["config"]["revision"] == 3)
        self.player("Music", "Playing")
        self.expect(playing=True)
        self.wait_for(lambda: self.drive("waveReady") == "ready")
        self.drive("wave")
        self.wait_for(lambda: self.drive("unfolded") == "true")
        self.drive("wave")
        self.assertIsNone(self.expect()["popup"])
        self.wait_for(lambda: self.drive("settled") == "true")
        self.assertEqual(self.drive("instantMeter"), "1")

    def activity_layout(self, activities="[media, timer, stopwatch]"):
        path = self.dynamic_layout()
        path.write_text(path.read_text().replace('left: "popup:media"',
            'left: "popup:media", middle: "popup:timer", right: "popup:stopwatch"')
            .replace("activities: [media]", f"activities: {activities}")
            + "reduced_motion: true\ndefaults: {popup: {duration: 0}}\n")
        self.wait_for(lambda: self.expect()["config"]["revision"] == 3)
        return path

    def test_compositor_keyboard_can_reach_the_closed_island(self):
        # Keep a keyboard attached to the headless seat between keystrokes.
        self.start("wtype", "-s", "30000")
        self.activity_layout()

        def focus():
            self.ipc("focusIsland").check_returncode()
            self.wait_for(lambda: self.drive("keyboard") == "true")

        def key(name):
            subprocess.run(["wtype", "-k", name], env=self.env, check=True, timeout=3)

        self.drive("startTimer")
        focus()
        key("Tab")
        self.wait_for(lambda: self.drive("shortcutFocused") == "true")
        key("Escape")
        self.wait_for(lambda: self.drive("keyboard") == "false")
        self.player("Music", "Playing")
        self.assertEqual(self.expect(playing=True)["activities"]["right"]["current"], "media")
        self.drive("cancelTimer")
        focus()
        key("space")
        self.assertEqual(self.expect(playing=False)["activities"]["shortcut"], "Play")
        key("Return")
        self.wait_for(lambda: self.expect()["popup"] == "media")
        key("Escape")
        self.wait_for(lambda: self.expect()["popup"] is None)

        self.drive("startTimer")
        self.drive("rightClock")
        self.drive("Start")
        self.drive("rightClock")
        focus()
        key("Down")
        self.wait_for(lambda: self.expect()["popup"] == "bar.activities.left")

    def test_stopped_player_releases_its_retained_slot(self):
        self.dynamic_layout()
        self.player("Music", "Playing")
        self.expect(playing=True)
        self.drive("spaceActivity")
        self.assertEqual(self.expect(playing=False)["activities"]["shortcut"], "Play")
        self.external_playback("Stop")
        self.wait_for(lambda: self.expect(players=1)["activities"]["left"]["current"] is None)

    def test_pinned_group_keeps_its_displayed_side_until_close(self):
        self.activity_layout("{left: [timer], right: [media]}")
        self.player("Music", "Playing")
        self.expect(playing=True)
        self.drive("wave")
        self.assertEqual(self.expect()["popup"], "media")
        self.drive("startTimer")
        state = self.expect()["activities"]
        self.assertEqual(state["left"]["current"], "media")
        self.assertEqual(state["right"]["current"], "timer")
        self.drive("escape")
        self.wait_for(lambda: self.expect()["activities"]["right"]["current"] == "media")

    def test_new_activity_waits_for_the_pointer_then_fills_the_next_vacancy(self):
        self.activity_layout()
        self.drive("middleClock")
        self.drive("Start")
        self.drive("middleClock")
        self.drive("hoverShortcut")
        music = self.player("Music", "Playing")
        pending = self.expect(playing=True)["activities"]
        self.assertEqual(pending["shortcut"], "Pause timer")
        self.assertEqual(pending["waiting"], ["media"])
        self.drive("leaveShortcut")
        self.wait_for(lambda: self.expect()["activities"]["right"]["current"] == "media")
        self.drive("rightClock")
        self.drive("Start")
        self.drive("rightClock")
        pair = self.expect()["activities"]
        self.assertEqual(pair["waiting"], ["stopwatch"])
        self.assertEqual(pair["left"]["current"], "timer")
        self.assertEqual(pair["right"]["current"], "media")
        music.terminate()
        pair = self.expect(players=0)["activities"]
        self.assertEqual(pair["left"]["current"], "timer")
        self.assertEqual(pair["right"]["current"], "stopwatch")
        self.assertEqual(pair["waiting"], [])

    def test_stack_switches_only_the_chosen_side_and_keeps_the_other_activity_running(self):
        self.activity_layout()
        music = self.player("Music", "Playing")
        self.expect(playing=True)
        for action in ("middleClock", "Start", "middleClock"):
            self.drive(action)
        pair = self.expect()["layout"]
        for action in ("rightClock", "Start", "rightClock"):
            self.drive(action)
        self.assertEqual(self.expect()["layout"], pair)
        self.assertEqual(self.drive("stack"), "opened")
        self.assertEqual(self.expect()["popup"], "bar.activities.right")
        self.drive("pick Stopwatch")
        state = self.expect(playing=True)
        self.assertIsNone(state["popup"])
        self.assertEqual(state["activities"]["left"]["current"], "media")
        self.assertEqual(state["activities"]["right"]["current"], "stopwatch")
        self.assertEqual(state["activities"]["waiting"], ["timer"])
        self.assertEqual(state["layout"], pair)
        self.assertEqual(self.drive("stackKey"), "opened")
        self.drive("previousChoice")
        self.drive("confirm")
        self.assertEqual(self.expect()["activities"]["right"]["current"], "timer")
        self.drive("stackLeft")
        self.assertEqual(self.expect()["popup"], "bar.activities.left")
        self.drive("pick Stopwatch")
        state = self.expect(playing=True)["activities"]
        self.assertEqual(state["left"]["current"], "stopwatch")
        self.assertEqual(state["right"]["current"], "timer")
        self.assertEqual(state["waiting"], ["media"])
        self.drive("stack")
        music.terminate()
        self.assertIsNone(self.expect(players=0)["popup"])
        self.assertEqual(self.drive("stack"), "waiting")

    def test_grouped_stack_preserves_shortcuts_and_selection_across_reload(self):
        path = self.activity_layout("{left: [media], right: [timer, stopwatch]}")
        for action in ("middleClock", "Start", "middleClock", "rightClock", "Start", "rightClock"):
            self.drive(action)
        self.assertEqual(self.expect()["activities"]["shortcut"], "Pause timer")
        self.drive("stackLeft")
        self.drive("pick Stopwatch")
        state = self.expect()["activities"]
        self.assertEqual(state["shortcut"], "Pause stopwatch")
        self.assertEqual(state["waiting"], ["timer"])
        self.player("Music", "Playing")
        self.assertEqual(self.expect(playing=True)["activities"]["right"]["current"], "stopwatch")
        self.drive("stackLeft")
        self.assertIsNone(self.expect()["popup"])
        self.drive("stack")
        self.drive("escape")
        self.assertEqual(self.expect()["activities"]["right"]["current"], "stopwatch")
        path.write_text(path.read_text().replace("[timer, stopwatch]", "[stopwatch, timer]"))
        self.wait_for(lambda: self.expect()["config"]["revision"] == 4)
        self.assertEqual(self.expect()["activities"]["right"]["current"], "stopwatch")
        self.drive("stack")
        path.write_text(path.read_text().replace("[stopwatch, timer]", "[timer]"))
        self.wait_for(lambda: self.expect()["config"]["revision"] == 5)
        self.assertIsNone(self.expect()["popup"])
        self.assertEqual(self.expect()["activities"]["right"]["current"], "timer")

    def test_clock_shares_media_panel_and_preserves_layout(self):
        path = self.dynamic_layout()
        self.drive("clock")
        self.assertIsNone(self.expect()["popup"])
        music = self.player("Music", "Paused")
        left, idle, right = self.expect(player="Music")["layout"]["islands"]
        clock, digits = json.loads(self.drive("clockWidths"))
        self.assertAlmostEqual(idle["width"], digits + 48, delta=0.5)
        self.drive("right")
        self.expect(playing=True)

        def expanded():
            groups = self.expect()["layout"]["islands"]
            # The controls share the space reserved for badges on the idle clock.
            return groups if groups[1]["width"] == clock + 80 else None

        before = self.wait_for(expanded)
        self.assertEqual([before[0], before[2]], [left, right])
        self.assertEqual(before[1]["x"] + before[1]["width"] / 2, 640)
        for action, playing in (("Pause", False), ("Play", True)):
            self.assertEqual(self.expect()["activities"]["shortcut"], action)
            self.drive("at 56")
            changed = self.expect(playing=playing)
            self.assertIsNone(changed["popup"])
            self.assertEqual(changed["layout"]["islands"], before)
        self.assertEqual(float(self.drive("clockCenter")), 640)
        self.drive("wave")
        state = self.expect()
        self.assertEqual(state["popup"], "media")
        opened = state["layout"]["islands"]
        self.assertEqual([opened[0], opened[2]], [left, right])
        self.assertEqual(opened[1]["width"], 360)
        self.assertEqual(opened[1]["x"] + opened[1]["width"] / 2, 640)
        self.assertEqual(float(self.drive("panelCenter")), 640)
        self.assertEqual(float(self.drive("panelTop")), 0)
        self.drive("Next track")
        self.assertEqual(self.expect(title="Another Longer Song.wav")["layout"]["islands"], opened)
        self.drive("Pause")
        self.expect(playing=False)
        path.write_text(path.read_text().replace("[media]", "[audio]"))
        self.wait_for(lambda: "dynamic activity 'audio'" in self.expect()["config"]["error"])
        self.assertEqual(self.expect()["layout"]["islands"], opened)
        self.drive("close")
        self.wait_for(lambda: self.expect()["layout"]["islands"][1] == idle)
        self.drive("open")
        self.assertGreater(float(self.drive("panelCenter")), 1000)
        self.assertGreater(float(self.drive("panelTop")), 0)
        self.drive("open")
        self.drive("clock")
        self.drive("Play")
        self.expect(playing=True)
        music.terminate()
        self.assertIsNone(self.expect(players=0)["popup"])

    def test_activity_only_player_keeps_its_open_panel_when_moved_to_the_bar(self):
        path = self.dynamic_layout()
        placed = path.read_text()
        path.write_text(placed.replace("[media, audio]", "[audio]"))

        def status():
            return json.loads(self.ipc("status").stdout)

        self.wait_for(lambda: status()["config"]["revision"] == 3)
        self.assertEqual([w["id"] for w in status()["widgets"]], ["audio"])
        music = self.player("Music", "Playing")
        self.wait_for(lambda: status()["activities"]["left"]["current"] == "media")
        self.drive("clock")
        self.drive("Pause")
        self.wait_for(lambda: not status()["activities"]["left"]["active"])
        self.assertEqual(status()["activities"]["left"]["current"], "media")
        path.write_text(placed)
        self.wait_for(lambda: status()["config"]["revision"] == 4)
        self.assertEqual(self.expect(playing=False)["popup"], "media")
        self.drive("Play")
        self.expect(playing=True)
        music.terminate()
        self.wait_for(lambda: not status()["activities"]["left"]["current"])
        self.assertIsNone(status()["popup"])

    def test_player_discovery_and_live_stream_keep_playback_controls_still(self):
        path = self.dynamic_layout()
        path.write_text(path.read_text().replace("duration: 0", "duration: 0, width: 240"))
        self.wait_for(lambda: self.expect()["config"]["revision"] == 3)
        self.player("Music", "Playing")
        self.expect(playing=True)
        self.drive("wave")
        point = float(self.drive("transportY"))
        self.player("Radio", "Paused")
        self.expect(players=2)
        self.assertEqual(float(self.drive("transportY")), point)
        self.drive("players")
        self.drive("choose Radio")
        self.expect(player="Radio")
        self.assertEqual(float(self.drive("transportY")), point)
        self.assertEqual(self.drive("Previous track"), "disabled")
        self.assertEqual(self.drive("Next track"), "disabled")

    def test_island_widens_before_unfolding_playback_controls(self):
        self.dynamic_layout()
        self.player("Music", "Playing")
        self.expect(canSeek=True)
        self.drive("clock")
        # Sample the reveal independent of frame rate. Fading in controls must
        # preserve the panel's measured height throughout the unfold.
        width, height, ink = json.loads(self.drive("fold 0.5"))
        full_width, full_height, _ = json.loads(self.drive("fold 1"))
        self.assertGreater(width, 0.87 * full_width)
        self.assertGreater(height, 0)
        self.assertAlmostEqual(height * 4, full_height)
        self.assertGreater(ink, 0)
        self.assertLess(ink, 0.5)

    def test_artwork_follows_title_from_both_slots_and_during_scroll(self):
        path = self.dynamic_layout()
        layout = path.read_text().replace("duration: 0", "duration: 0, height: 120")
        self.player("Music", "Playing")
        self.expect(playing=True)
        path.write_text(layout.replace("[media]", "{left: [timer], right: [media]}"))
        self.wait_for(lambda: self.expect()["config"]["revision"] == 3)
        for side in ("left", "right"):
            if side == "right":
                self.drive("startTimer")
            self.wait_for(lambda: self.expect()["activities"][side]["current"] == "media")
            self.drive("clock")
            before = json.loads(self.drive("art"))
            self.assertEqual(before, [14, 0, side == "right", 0])
            if side == "left":
                (self.home / "cover.ppm").write_bytes(b"P6\n1 1\n255\nabc")
                self.external_playback("Play")
                self.wait_for(lambda: json.loads(self.drive("art"))[2])
            self.assertEqual(json.loads(self.drive("scrollArt")), [14, 0, True, 12])
            self.drive("clock")
            self.wait_for(lambda: self.drive("settled") == "true")

    @unittest.skipUnless(shutil.which("grim"), "requires grim to check thumbnail corners")
    def test_island_artwork_clips_to_gradient_after_leaving_queue(self):
        path = self.dynamic_layout(duration=150)
        path.write_text(path.read_text().replace(
            "padding: 0", 'padding: 0\n    background: ["#162638", "#594332"]'))
        self.wait_for(lambda: self.expect()["config"]["revision"] == 3)
        red = b"\xff\x00\x00"
        (self.home / "cover.ppm").write_bytes(b"P6\n2 2\n255\n" + red * 4)
        self.open_queue(island=True)
        self.wait_for(lambda: self.drive("queue first visible") == "true")
        self.drive("escape")

        def painted():
            bounds = self.drive("artBounds")
            if bounds == "waiting":
                return False
            x, y, size = json.loads(bounds)
            area = f"{x - 6},{y} {size + 6}x{size}"
            pixels = subprocess.check_output(
                ["grim", "-t", "ppm", "-g", area, "-"], env=self.env, timeout=3
            ).split(b"\n", 3)[3]

            def pixel(dx, dy):
                offset = (dy * (size + 6) + dx + 6) * 3
                return pixels[offset:offset + 3]

            middle = size // 2
            # The software renderer can round solid red down by one level.
            if pixel(0, middle) not in (red, b"\xfe\x00\x00"):
                return False
            # The corner and the pixel just outside the cover must match the gradient.
            self.assertEqual(pixel(0, 0), pixel(-6, 0))
            self.assertEqual(pixel(-1, middle), pixel(-6, middle))
            return True

        self.wait_for(painted)

    def test_reduced_motion_fades_the_island_background_with_its_page(self):
        path = self.dynamic_layout(duration=800)
        path.write_text(path.read_text() + "reduced_motion: true\n")
        self.wait_for(lambda: self.expect()["config"]["revision"] == 3)
        self.player("Music", "Playing")
        self.expect(playing=True)
        self.drive("clock")
        self.wait_for(lambda: self.drive("opaque") == "true")
        self.drive("open")
        self.wait_for(lambda: self.drive("handoff") == "to side")
        self.wait_for(lambda: self.drive("handoff") == "single")

    def test_dismiss_during_travel(self):
        self.dynamic_layout(duration=285)
        self.player("Music", "Playing")
        self.expect(playing=True)
        for mode in ("click", "escape"):
            with self.subTest(mode=mode):
                self.drive("clock")
                self.wait_for(lambda: self.drive("unfolded") == "true")
                self.assertEqual(self.drive("interrupt " + mode), "closed")
                self.wait_for(lambda: self.drive("settled") == "true")

    def test_reopen_during_travel_dismissal(self):
        self.dynamic_layout(duration=285)
        self.player("Music", "Playing")
        self.expect(playing=True)
        for mode in ("reopen", "reopenIsland"):
            with self.subTest(mode=mode):
                self.drive("clock")
                self.wait_for(lambda: self.drive("unfolded") == "true")
                self.assertEqual(self.drive("interrupt " + mode), "open")
                self.drive("escape")
                self.wait_for(lambda: self.drive("settled") == "true")

    def test_switch_during_initial_fold(self):
        self.dynamic_layout(duration=600)
        self.player("Music", "Playing")
        self.expect(playing=True)
        for mode in ("early", "earlySide", "momentum", "anchor", "closing", "closingSide"):
            with self.subTest(mode=mode):
                result = self.drive("interrupt " + mode)
                self.assertTrue(result.startswith("["), result)
                before, after, shared, initial, current = json.loads(result)
                self.assertTrue(shared)
                self.assertEqual(before, after)
                self.wait_for(lambda: self.drive("handoff") == "single")
                self.drive("escape")
                self.wait_for(lambda: self.drive("settled") == "true")
                self.assertGreater(initial[3], 0)
                for old, new in zip(initial, current):
                    self.assertAlmostEqual(old, new, places=4)

    def test_only_destination_disables_travel(self):
        path = self.dynamic_layout(duration=285)
        path.write_text(path.read_text().replace("popup:media", "popup:calendar")
                        .replace("widgets: {media:", "widgets: {calendar: {popup: {duration: 0}}, media:"))
        self.wait_for(lambda: self.expect()["config"]["revision"] == 3)
        self.player("Music", "Playing")
        self.expect(playing=True)
        self.drive("clock")
        _, _, aligned, painted, pages = json.loads(self.drive("reverseTravel"))
        self.assertTrue(aligned and painted and pages)
        self.assertEqual(self.drive("joined"), "true")
        self.assertEqual(self.drive("unfolded"), "true")

    def test_island_and_side_share_a_moving_surface_and_reverse_in_place(self):
        self.dynamic_layout(duration=800)
        self.player("Music", "Playing")
        self.expect(playing=True)
        self.drive("clock")
        self.wait_for(lambda: self.drive("unfolded") == "true")
        before, after, aligned, painted, pages = json.loads(self.drive("reverseTravel"))
        self.assertTrue(aligned and painted and pages)
        self.assertGreater(before[0], 640 - 360 / 2)
        self.assertLess(before[0], 1280 - 360)
        self.assertEqual(before, after)
        self.wait_for(lambda: self.drive("unfolded") == "true")
        self.wait_for(lambda: self.drive("handoff") == "single")
        self.assertEqual(self.drive("joined"), "true")

    def test_joined_width_survives_mid_switch_reversal(self):
        path = self.dynamic_layout(duration=125)
        path.write_text(path.read_text().replace('left: "popup:media"', 'left: "popup:media", middle: "popup:timer"')
                        .replace('widgets: {media:', 'widgets: {timer: {popup: {width: 240}}, media:'))
        self.wait_for(lambda: self.expect()["config"]["revision"] == 3)
        self.player("Music", "Playing")
        self.expect(playing=True)
        self.drive("clock")
        self.wait_for(lambda: self.drive("unfolded") == "true")
        self.assertEqual(json.loads(self.drive("geometry")), [360, 318])
        outgoing, narrow, restored, steady, interactive = json.loads(self.drive("reverse"))
        self.assertEqual([outgoing, narrow, restored], [318, 198, 318])
        self.assertFalse(interactive, "Faint pages must not accept input")
        self.assertTrue(steady, "Both pages should fade at their natural scale through the midpoint")
        self.wait_for(lambda: self.drive("switched") == "true")
        self.assertEqual(json.loads(self.drive("geometry")), [360, 318])
        self.drive("middleClock")
        self.wait_for(lambda: self.drive("switched") == "true")
        self.assertEqual(json.loads(self.drive("geometry")), [240, 198])

    def test_folding_up_or_switching_does_not_load_the_side_panel(self):
        path = self.dynamic_layout()
        path.write_text(path.read_text().replace('left: "popup:media"', 'left: "popup:media", middle: "popup:timer"'))
        self.wait_for(lambda: self.expect()["config"]["revision"] == 3)
        self.player("Music", "Playing")
        self.expect(playing=True)
        self.drive("watchSide")
        self.drive("clock")
        self.assertEqual(self.expect()["popup"], "media")
        self.drive("clock")
        self.wait_for(lambda: self.drive("settled") == "true")
        self.assertEqual(self.drive("sideLoads"), "0")
        self.drive("clock")
        self.drive("middleClock")
        self.assertEqual(self.expect()["popup"], "timer")
        self.wait_for(lambda: self.drive("switched") == "true")
        self.assertEqual(self.drive("sideLoads"), "0")
        self.drive("clock")
        self.ipc("toggleAudio").check_returncode()
        self.assertEqual(self.expect()["popup"], "audio")
        self.assertEqual(self.drive("sideLoads"), "0")
        self.drive("open")
        self.assertEqual(self.drive("sideLoads"), "1")

    def test_playback_feedback_follows_input_even_with_focus_and_hover_together(self):
        self.dynamic_layout(duration=125)
        self.player("Music", "Playing")
        self.expect(playing=True)
        for surface in ("shortcut", "clock", "open"):
            with self.subTest(surface=surface):
                if surface != "shortcut":
                    self.drive(surface)
                    self.wait_for(lambda: self.drive("unfolded") == "true")
                self.wait_for(lambda: self.drive("playback feedback") != "waiting")
                self.assertEqual(self.drive("playback click"), "")
                self.expect(playing=False)
                self.assertEqual(self.drive("playback feedback"), "fade")
                self.assertEqual(self.drive("playback key"), "")
                self.expect(playing=True)
                self.assertEqual(self.drive("playback feedback"), "instant")
                if surface == "clock":
                    self.drive("clock")
                    self.wait_for(lambda: self.drive("settled") == "true")

    def test_delayed_playback_feedback_is_consumed_once(self):
        self.dynamic_layout(duration=125)
        slow = self.home / "slow-playback"
        slow.touch()
        self.player("Music", "Paused")
        self.expect(player="Music")
        self.drive("open")
        self.wait_for(lambda: self.drive("unfolded") == "true")
        self.drive("playback key")
        self.assertEqual(self.drive("playback label"), "Pause")
        self.expect(playing=True)
        self.assertEqual(self.drive("playback feedback"), "instant")
        self.drive("playback click")
        self.assertEqual(self.drive("playback label"), "Play")
        self.expect(playing=False)
        self.assertEqual(self.drive("playback feedback"), "fade")
        slow.unlink()
        self.external_playback("Play")
        self.expect(playing=True)
        self.assertEqual(self.drive("playback feedback"), "instant")

    def test_unconfirmed_click_is_superseded_by_keyboard_or_player_change(self):
        self.dynamic_layout(duration=125)
        self.player("Music", "Paused")
        self.expect(player="Music")
        self.drive("open")
        self.wait_for(lambda: self.drive("unfolded") == "true")
        ignore = self.home / "ignore-playback"
        ignore.touch()
        self.drive("playback click")
        commands = self.home / "commands"
        self.wait_for(lambda: commands.exists() and "Music Play" in commands.read_text())
        self.assertEqual(self.drive("playback label"), "Pause")
        self.expect(playing=False)
        ignore.unlink()
        # The key reverses the displayed request even before Play is confirmed.
        self.drive("playback key")
        self.assertEqual(self.drive("playback label"), "Play")
        self.drive("playback key")
        self.expect(playing=True)
        self.assertEqual(self.drive("playback feedback"), "instant")

        # Have the replacement ready before the click so discovery cannot outlast the fade.
        self.player("Radio", "Paused")
        self.expect(players=2)
        ignore.touch()
        self.drive("playback click")
        self.wait_for(lambda: "Music Pause" in commands.read_text())
        self.assertEqual(self.drive("playback label"), "Play")
        self.drive("players")
        self.drive("choose Radio")
        self.expect(player="Radio", playing=False)
        self.assertEqual(self.drive("playback feedback"), "instant")

    def test_reversing_slow_playback_follows_the_last_press(self):
        (self.home / "slow-playback").touch()
        self.player("Music", "Paused")
        self.expect(player="Music")
        self.drive("open")
        self.wait_for(lambda: self.drive("playback label") == "Play")
        self.drive("playback click")
        self.drive("playback key")
        self.assertEqual(self.drive("playback label"), "Play")
        self.expect(playing=True)
        self.assertEqual(self.drive("playback label"), "Play")
        self.expect(playing=False)
        self.assertEqual((self.home / "commands").read_text().splitlines(), ["Music Play", "Music Pause"])

    def test_ignored_playback_request_returns_to_confirmed_state(self):
        (self.home / "ignore-playback").touch()
        self.player("Music", "Paused")
        self.expect(player="Music")
        self.drive("open")
        self.wait_for(lambda: self.drive("playback label") == "Play")
        self.drive("playback click")
        self.assertEqual(self.drive("playback label"), "Pause")
        self.expect(playing=False)
        self.wait_for(lambda: self.drive("playback label") == "Play")

    def test_pressing_play_keeps_the_outer_edge_clickable(self):
        self.dynamic_layout(duration=125)
        self.player("Music", "Paused")
        self.expect(player="Music", canSeek=True)
        for surface in ("clock", "open"):
            self.drive(surface)
            self.wait_for(lambda: self.drive("unfolded") == "true")
            self.drive("transportPressEdge")
            self.wait_for(lambda: json.loads(self.drive("transportState")) == [1, 1, 0.96])
            self.drive("transportLeave")
            self.wait_for(lambda: json.loads(self.drive("transportState")) == [1, 1, 1])
            self.drive("transportReturn")
            self.wait_for(lambda: json.loads(self.drive("transportState")) == [1, 1, 0.96])
            self.drive("transportRelease")
            self.expect(playing=surface == "clock")
            self.drive(surface)
            self.wait_for(lambda: self.drive("settled") == "true")

    def test_subpixel_progress_is_immediate_but_larger_seeks_animate(self):
        self.dynamic_layout(duration=125)
        self.player("Music", "Paused")
        self.expect(player="Music", canSeek=True)
        self.drive("clock")
        self.wait_for(lambda: self.drive("unfolded") == "true")
        # Read both positions in one event, before animation time advances.
        small, large = json.loads(self.drive("seekMotion"))
        self.assertAlmostEqual(small, 0.5)
        self.assertAlmostEqual(large, small)
        self.wait_for(lambda: self.drive("seekSettled") == "true")
        _, focused = json.loads(self.drive("seekFocused"))
        self.assertAlmostEqual(focused, 20)

    def test_keyboard_player_chooser_keeps_navigation_local_to_the_fold(self):
        self.dynamic_layout()
        self.player("Radio", "Paused")
        self.expect(player="Radio")
        self.player("Music", "Playing")
        self.expect(player="Music", players=2)
        self.drive("clock")
        self.drive("players")
        self.assertEqual(self.drive("focusedPlayer"), "Automatic")
        self.assertEqual(self.drive("hoverAndMove"), "false")
        focused = self.drive("focusedPlayer")
        self.assertIn(focused, ("Radio", "Music"))
        self.player("Podcast", "Paused")
        self.expect(players=3)
        self.assertEqual(self.drive("focusedPlayer"), focused)
        self.drive("confirm")
        self.expect(player=focused)
        self.assertEqual(self.drive("focusedPlayer"), "selector")
        self.drive("confirm")
        self.assertEqual(self.drive("focusedPlayer"), focused)
        self.assertEqual(self.drive("escape"), "1")
        self.assertEqual(self.drive("focusedPlayer"), "selector")
        self.drive("playerClick")
        self.drive("choose Automatic")
        self.assertEqual(self.drive("focusedPlayer"), "none")
        self.assertEqual(self.drive("escape"), "0")

    def test_clock_player_seeks_and_shares_selection_with_side_panel(self):
        self.dynamic_layout()
        self.player("Podcast", "Paused")
        self.expect(player="Podcast")
        self.player("Music", "Playing")
        self.expect(player="Music", players=2)
        self.drive("clock")
        self.drive("seekStart")
        self.drive("seekEnd")
        # A drag started on Music must not seek Podcast when released.
        self.drive("seekStart")
        self.drive("players")
        self.drive("choose Podcast")
        self.expect(player="Podcast", playing=False)
        self.assertEqual(self.drive("seekEnd"), "")
        self.ipc("toggleAudio").check_returncode()
        self.assertEqual(self.expect()["popup"], "audio")
        self.drive("open")
        self.assertGreater(float(self.drive("panelTop")), 0)
        self.drive("Play")
        self.expect(player="Podcast", playing=True)
        self.assertEqual((self.home / "commands").read_text().splitlines(),
                         ["Music SetPosition /track/Night 120000000", "Podcast Play"])

    def test_narrow_player_keeps_header_close_action_when_name_does_not_fit(self):
        path = self.dynamic_layout()
        path.write_text(path.read_text().replace("duration: 0", "duration: 0, width: 240"))
        self.wait_for(lambda: self.expect()["config"]["revision"] == 3)
        self.player("Chromium", "Playing")
        self.expect(playing=True)
        self.drive("wave")
        self.assertEqual(self.expect()["popup"], "media")
        self.drive("close")
        self.assertIsNone(self.expect()["popup"])

    def test_narrow_player_declines_meter_that_fits_only_when_closed(self):
        path = self.dynamic_layout("[audio]")
        path.write_text(path.read_text().replace("duration: 0", "duration: 0, width: 240")
                        .replace("clock: {", 'clock: {format: "hh:mm:ss AP", font_size: 17, '))
        self.wait_for(lambda: self.expect()["config"]["revision"] == 3)
        self.player("Music", "Playing")
        self.expect(playing=True)

        def request(kind):
            deadline = str(int(time.time() * 1000) + 5000)
            return self.ipc("showOsd", kind, "50", deadline).stdout.strip()

        self.assertEqual(request("muted"), "shown")
        self.wait_for(lambda: self.drive("meter") == "Muted")
        self.drive("clock")
        self.assertEqual(self.expect()["popup"], "media")
        self.assertEqual(self.drive("joined"), "true")
        self.wait_for(lambda: self.drive("headerReady") == "true")
        self.assertEqual(self.drive("compactPlayer"), "Music")
        self.assertEqual(request("audio"), "fallback")
        self.drive("clock")
        self.assertIsNone(self.expect()["popup"])
        self.assertEqual(self.drive("meterShowing"), "false")
        self.assertEqual(request("audio"), "shown")

    def test_press_without_scaling_clears_when_pointer_leaves(self):
        path = self.dynamic_layout()
        self.player("Music", "Paused")
        self.expect(player="Music")
        for reduced in (False, True):
            if reduced:
                path.write_text("reduced_motion: true\n" + path.read_text().replace("duration: 0", "duration: 125"))
                self.wait_for(lambda: self.expect()["config"]["revision"] == 3)
            self.drive("clock")
            self.wait_for(lambda: self.drive("unfolded") == "true")
            self.wait_for(lambda: self.drive("playback label") == "Play")
            scale, opacity = json.loads(self.drive("transportPress"))
            self.assertEqual(scale, 1)
            self.assertLess(opacity, 1)
            self.assertEqual(json.loads(self.drive("transportLeave")), [1, 1])
            self.drive("transportRelease")
            self.drive("clock")
            self.wait_for(lambda: self.drive("settled") == "true")

    def test_feedback_leaves_player_in_place(self):
        self.dynamic_layout("[audio]")
        self.player("Music", "Playing")
        self.expect(playing=True)
        self.drive("clock")
        opened = self.expect()["layout"]
        self.drive("mute")
        self.wait_for(lambda: self.drive("meter") == "Muted")
        self.assertEqual(self.expect()["layout"], opened)
        self.drive("Pause")
        self.expect(playing=False)
        self.wait_for(lambda: self.drive("meter") == "")
        self.assertEqual(self.expect()["layout"], opened)
        self.assertEqual(self.expect()["popup"], "media")

    def test_waiting_timer_finishes_below_player_during_volume_feedback(self):
        path = self.activity_layout()
        path.write_text(path.read_text().replace("feedback: []", "feedback: [audio], feedback_ms: 800"))
        self.wait_for(lambda: self.expect()["config"]["revision"] == 4)
        self.player("Music", "Playing")
        self.expect(playing=True)
        for action in ("rightClock", "Start", "rightClock", "middleClock", "Start", "middleClock"):
            self.drive(action)
        self.assertEqual(self.expect()["activities"]["waiting"], ["timer"])
        self.drive("wave")
        opened = self.expect()
        self.assertEqual(opened["popup"], "media")
        height = self.drive("playerHeight")
        self.drive("mute")
        self.drive("expireTimer")
        self.wait_for(lambda: self.drive("completion") == "Timer finished")
        self.assertEqual(self.drive("meter"), "Muted")
        self.assertEqual(self.drive("playerHeight"), height)
        self.wait_for(lambda: self.drive("meter") == "")
        self.assertEqual(self.drive("completion"), "Timer finished")
        state = self.expect(playing=True)
        self.assertEqual(state["layout"], opened["layout"])
        self.assertEqual(state["popup"], "media")
        self.assertEqual(state["activities"]["right"]["current"], "stopwatch")
        self.assertEqual(state["activities"]["waiting"], [])
        self.drive("Pause")
        self.expect(playing=False)

    def test_compact_notch_yields_to_neighbours(self):
        path = self.dynamic_layout()
        path.write_text("reduced_motion: true\n" + path.read_text().replace(
            "position: center", "position: center\n    shape: notch"))
        self.wait_for(lambda: self.expect()["config"]["revision"] == 3)
        self.player("Music", "Playing")
        self.expect(playing=True)
        self.env["SWAYSOCK"] = str(next(self.home.glob("sway-ipc.*.sock")))
        for width in (400, 1280):
            subprocess.run(["swaymsg", "-q", f"output HEADLESS-1 mode {width}x720"],
                           env=self.env, timeout=3, check=True)

            def resized():
                groups = self.expect()["layout"]["islands"]
                edge = groups[-1]["x"] + groups[-1]["width"]
                return groups if abs(edge - (width - 14)) < 0.5 else None

            left, clock, right = self.wait_for(resized)
            self.assertLess(left["x"] + left["width"], clock["x"])
            self.assertLess(clock["x"] + clock["width"], right["x"])
            self.assertAlmostEqual(clock["x"] + clock["width"] / 2, width / 2, delta=0.5)
            widget, digits = json.loads(self.drive("clockWidths"))
            expected = digits + 48 if width == 400 else widget + 80
            self.assertAlmostEqual(clock["width"] / self.expect()["layout"]["scale"], expected, delta=0.5)
            self.drive("compactWave" if width == 400 else "clock")
            self.assertEqual(self.expect()["popup"], "media")
            self.assertEqual(float(self.drive("panelTop")) == 0, width == 1280)
            self.drive("clock")

    def click_queue(self):
        self.wait_for(lambda: self.drive("queue open") == "clicked")

    def open_queue(self, remote=False, covers=(), island=False):
        command = self.home / "sonora"
        command.write_text("""#!/usr/bin/env python3
import json, sys
from pathlib import Path
path = Path.home() / "queue.json"
data = json.loads(path.read_text())
rows = data["upcoming"]
if sys.argv[2] == "--json":
    print(json.dumps(data))
else:
    (path.parent / "edit").write_text(" ".join(sys.argv[2:]))
    if (path.parent / "reject").exists() or (path.parent / ("reject-" + sys.argv[3])).exists():
        sys.exit(1)
    index = next(i for i, r in enumerate(rows) if r["uid"] == sys.argv[3])
    row = rows.pop(index)
    if sys.argv[2] == "move":
        gap = int(sys.argv[4])
        rows.insert(gap - (gap > index), row)
    path.write_text(json.dumps(data))
""")
        command.chmod(0o755)
        rows = [{"uid": None if remote else f"id-{i}", "track": {
            "title": f"Track {i}", "artists": ["June Lake"], "duration": 123
        }} for i in range(12)]
        for row, cover in zip(rows, covers):
            row["track"]["cover"] = cover
        (self.home / "queue.json").write_text(json.dumps({"upcoming": rows}))
        self.player("sonora", "Playing")
        self.expect(player="sonora")
        self.drive("clock" if island else "open")
        self.click_queue()

    def test_island_header_opens_queue_and_returns_to_playback(self):
        self.dynamic_layout()
        self.open_queue(island=True)
        self.wait_for(lambda: self.drive("queue visible") == "false")
        self.assertEqual(self.drive("escape"), "1")
        self.assertEqual(self.drive("queue visible"), "true")
        self.assertTrue(self.drive("toggleDuration").startswith("−"))
        self.assertEqual(self.drive("toggleDuration"), "4:00")
        self.assertEqual(self.drive("escape"), "0")

    def narrow_paired_layout(self):
        path = self.dynamic_layout()
        path.write_text(path.read_text().replace("duration: 0", "duration: 0, width: 240")
                        .replace("padding: 0", "padding: 8")
                        .replace("clock: {", 'clock: {format: "hh:mm:ss AP", font_size: 17, ')
                        .replace("[media]", "{left: [timer], right: [media]}"))
        self.wait_for(lambda: self.expect()["config"]["revision"] == 3)

    def test_paired_queue_falls_back_before_it_can_cover_clock_digits(self):
        self.narrow_paired_layout()
        self.open_queue(island=True)
        self.drive("queue scroll")
        position = self.drive("queue position")
        self.drive("startTimer")
        self.wait_for(lambda: self.expect()["activities"]["right"]["current"] == "timer")
        self.assertEqual(self.drive("queue position"), position)
        self.drive("queue delete")
        self.assertEqual(self.drive("queue state"), '[11,"Track 0",false,""]')
        self.drive("expireTimer")
        self.wait_for(lambda: self.expect()["activities"]["right"]["current"] is None)
        self.assertIn("Undo", json.loads(self.drive("queue labels")))
        self.drive("queue undo")
        self.assertEqual(self.drive("queue state"), '[12,"Track 0",true,""]')
        self.assertFalse((self.home / "edit").exists())
        self.assertEqual(self.drive("escape"), "1")
        self.drive("startTimer")
        self.wait_for(lambda: self.drive("queue visible") == "true")
        self.assertEqual(self.drive("joined"), "false")
        self.drive("clockEdge")
        self.assertIsNone(self.expect()["popup"])

    def test_paired_player_keeps_selector_focus_when_sonora_is_selected(self):
        self.narrow_paired_layout()
        self.drive("startTimer")
        self.player("Radio", "Playing")
        self.expect(player="Radio")
        self.player("sonora", "Paused")
        self.expect(players=2)
        self.drive("clock")
        self.drive("players")
        for _ in range(2):
            if self.drive("nextPlayer") == "sonora":
                break
        self.drive("confirm")
        self.expect(player="sonora")
        self.assertEqual(self.drive("focusedPlayer"), "selector")

    def test_narrow_island_keeps_timer_and_player_picker_beside_queue(self):
        path = self.dynamic_layout()
        path.write_text(path.read_text().replace("duration: 0", "duration: 0, width: 240")
                        .replace("[media]", "{left: [timer], right: [media]}"))
        self.wait_for(lambda: self.expect()["config"]["revision"] == 3)
        self.drive("startTimer")
        self.player("Radio", "Paused")
        self.expect(player="Radio")
        self.open_queue(island=True)
        self.assertEqual(self.drive("joined"), "true")
        self.assertEqual(self.drive("queue first visible"), "true")
        self.assertEqual(self.drive("escape"), "1")
        self.drive("playerClick")
        self.drive("choose Radio")
        self.expect(player="Radio")
        self.assertEqual(self.drive("queue visible"), "false")
        self.drive("at -65")
        self.wait_for(lambda: self.expect()["popup"] == "timer")

    def test_queue_prefers_cached_covers_and_retries_broken_files(self):
        images = self.home / ".cache/sonora/images"
        images.mkdir(parents=True, exist_ok=True)
        urls = [f"https://127.0.0.1:1/cover?id={i}" for i in range(3)]
        cached, broken = [images / hashlib.sha256(url.encode()).hexdigest() for url in urls[:2]]
        cached.write_bytes(b"P6\n2 2\n255\n" + b"\xff\x00\x00" * 4)
        broken.write_bytes(b"invalid image")
        self.open_queue(covers=urls)
        expected = [[cached.as_uri(), True], [urls[1], False], [urls[2], False]]
        self.wait_for(lambda: json.loads(self.drive("queue covers")) == expected)

    def check_queue_playback(self):
        self.assertEqual(self.drive("queue transport"), '["Pause"]')
        self.drive("queue pause")
        self.expect(playing=False)
        self.assertEqual(self.drive("queue transport"), '["Play"]')
        self.drive("queue play")
        self.expect(playing=True)
        self.assertEqual(self.drive("queue state"), '[12,"Track 0",true,""]')

    def test_queue_tint_and_playback_controls(self):
        (self.home / "cover.ppm").write_bytes(b"P6\n2 2\n255\n" + b"\xff\x00\x00" * 4)
        self.open_queue()
        self.wait_for(lambda: self.drive("popup red tint") == "true")
        self.check_queue_playback()
        self.drive("escape")
        self.wait_for(lambda: self.drive("popup red tint") == "false")

    def test_queue_text_totals_and_history_limit(self):
        self.open_queue()

        def load(rows, truncated=True):
            self.drive("escape")
            data = {"upcoming": [{"uid": str(i), "track": track} for i, track in enumerate(rows)],
                    "truncated": truncated}
            (self.home / "queue.json").write_text(json.dumps(data))
            self.click_queue()
            self.wait_for(lambda: json.loads(self.drive("queue state"))[0] == len(rows))
            return json.loads(self.drive("queue labels"))

        short = load([{"title": "   ", "artists": [], "duration": 12}])
        for label in ("Untitled", "Up next · 1", "<1 min"):
            self.assertIn(label, short)
        track = {"title": "Nocturnes\nOp. 9", "artists": ["  ", "June\nLake"], "duration": 0}
        unknown = load([track, track])
        self.assertIn("Nocturnes Op. 9", unknown)
        self.assertIn("June Lake", unknown)
        self.assertNotIn("0 min", unknown)
        long = load([dict(track, duration=4290)] * 100)
        self.assertIn("Up next · 100+", long)
        self.assertEqual(self.drive("queue permissions"), "[true,true,false,true]")
        self.assertNotIn("119h 10m", long)
        complete = load([dict(track, duration=4290)] * 99, truncated=False)
        self.assertIn("Up next · 99", complete)
        self.assertIn("117h 59m", complete)

    def check_compact_queue(self):
        self.assertEqual(self.drive("queue first visible"), "true")
        self.check_queue_playback()

    def test_compact_island_queue_keeps_playback(self):
        path = self.dynamic_layout()
        path.write_text(path.read_text().replace("duration: 0", "duration: 0, width: 240, height: 120"))
        self.wait_for(lambda: self.expect()["config"]["revision"] == 3)
        self.open_queue(island=True)
        self.check_compact_queue()

        (self.home / "queue.json").write_text("invalid")
        self.drive("queue refresh")
        self.wait_for(lambda: "Unavailable" in json.loads(self.drive("queue labels")))
        self.assertEqual(self.drive("queue drag"), '[12,"Track 0",false,""]')

    def test_minimum_popup_keeps_a_queue_row_and_undo_visible(self):
        path = self.home / "pleat.yaml"
        path.write_text(path.read_text().replace("width: 240", "width: 240, height: 120"))
        self.wait_for(lambda: self.expect()["config"]["revision"] == 2)
        self.open_queue()
        self.check_compact_queue()
        self.drive("queue swipe -100")
        self.wait_for(lambda: self.drive("queue state") == '[11,"Track 1",false,""]')
        self.drive("queue undo")
        self.assertEqual(self.drive("queue state"), '[12,"Track 0",true,""]')
        # Down then Ctrl+Up must work even when only one row fits.
        self.drive("queue up")
        self.wait_for(lambda: (self.home / "edit").exists())
        self.assertTrue((self.home / "edit").read_text().startswith("move "))

    def open_animated_queue(self):
        path = self.home / "pleat.yaml"
        path.write_text(path.read_text().replace("duration: 0", "duration: 150"))
        self.wait_for(lambda: self.expect()["config"]["revision"] == 2)
        self.open_queue()
        self.wait_for(lambda: float(self.drive("queue offset")) < -30)

    def test_grabbing_queue_hint_preserves_position_without_arming_removal(self):
        self.open_animated_queue()
        self.assertLess(float(self.drive("queue grab hint")), -50)
        self.wait_for(lambda: float(self.drive("queue offset")) == 0)
        self.assertEqual(self.drive("queue state"), '[12,"Track 0",true,""]')

    def test_queue_previews_removal_once_without_editing(self):
        self.open_animated_queue()
        self.wait_for(lambda: float(self.drive("queue offset")) == 0)
        hints = self.home / ".local/state/pleat/media-queue.ini"
        self.wait_for(lambda: hints.exists() and "swipeSeen=true" in hints.read_text())
        self.assertEqual(self.drive("queue state"), '[12,"Track 0",true,""]')
        self.drive("escape")
        self.click_queue()
        time.sleep(0.85)
        self.assertEqual(float(self.drive("queue offset")), 0)
        self.assertFalse((self.home / "edit").exists())

    def configure_swipes(self, settings):
        path = self.home / "pleat.yaml"
        path.write_text(path.read_text().replace("show_label: true", "queue: {" + settings + "}"))
        self.wait_for(lambda: self.expect()["config"]["revision"] == 2)

    def test_queue_right_swipe_plays_next_unless_already_first(self):
        self.open_queue()
        self.drive("queue swipe 100")
        self.assertFalse((self.home / "edit").exists())
        self.drive("queue swipe 100 2")
        self.wait_for(lambda: self.drive("queue state") == '[12,"Track 2",true,""]')
        self.assertEqual((self.home / "edit").read_text(), "move id-2 0")

    def test_queue_play_next_preserves_scrolled_rows(self):
        self.open_queue()
        self.drive("queue scroll")
        self.drive("queue swipe 100 2")
        self.wait_for(lambda: self.drive("queue state") == '[12,"Track 5",true,""]')
        self.assertEqual(self.drive("queue position"), '["id-3","id-5"]')

    def test_queue_swipes_can_be_reversed(self):
        self.configure_swipes("swipe_left: play_next, swipe_right: remove")
        self.open_queue()
        self.drive("queue swipe -100 1")
        self.wait_for(lambda: self.drive("queue state") == '[12,"Track 1",true,""]')
        self.drive("queue swipe 100")
        self.assertEqual(self.drive("queue state"), '[11,"Track 0",false,""]')
        self.drive("queue undo")

    def test_queue_play_last_and_disabled_direction(self):
        self.configure_swipes("swipe_left: none, swipe_right: play_last")
        self.open_queue()
        self.assertEqual(self.drive("queue swipe -100"), '[12,"Track 0",true,""]')
        self.drive("queue swipe 100")
        self.wait_for(lambda: self.drive("queue state") == '[12,"Track 1",true,""]')
        self.assertEqual((self.home / "edit").read_text(), "move id-0 12")

    def test_queue_swipe_threshold_and_batch_undo(self):
        self.open_queue()
        self.assertEqual(self.drive("queue swipe 15"), '[12,"Track 0",true,""]')
        self.drive("queue swipe -100")
        self.wait_for(lambda: self.drive("queue state") == '[11,"Track 1",false,""]')
        self.drive("queue undo")
        self.assertEqual(self.drive("queue state"), '[12,"Track 0",true,""]')

        for _ in range(3):
            self.drive("queue swipe -100")
        self.assertEqual(self.drive("queue permissions"), "[true,false,false,false]")
        self.assertIn("3 tracks removed", json.loads(self.drive("queue labels")))
        self.assertEqual(self.drive("queue state"), '[9,"Track 3",false,""]')
        self.drive("queue undo")
        self.assertEqual(self.drive("queue state"), '[12,"Track 0",true,""]')
        self.assertFalse((self.home / "edit").exists())

    def test_queue_batch_restarts_grace_and_recovers_partial_failure(self):
        self.open_queue()
        (self.home / "reject-id-1").touch()
        self.drive("queue swipe -100")
        time.sleep(2)
        self.drive("queue swipe -100")
        self.drive("queue swipe -100")
        time.sleep(2)
        self.assertFalse((self.home / "edit").exists())
        self.wait_for(lambda: self.drive("queue state") == '[10,"Track 1",true,"Queue change failed"]')
        rows = json.loads((self.home / "queue.json").read_text())["upcoming"]
        self.assertEqual([r["uid"] for r in rows], ["id-1"] + [f"id-{i}" for i in range(3, 12)])

    def test_queue_moves_occurrences_and_undoes_removal(self):
        self.open_queue()
        self.drive("queue drag")
        self.wait_for(lambda: self.drive("queue state") == '[12,"Track 1",true,""]')
        self.assertEqual((self.home / "edit").read_text(), "move id-0 3")
        self.drive("queue swipe -100")
        self.wait_for(lambda: self.drive("queue state") == '[11,"Track 2",false,""]')
        self.drive("queue undo")
        self.assertEqual(self.drive("queue state"), '[12,"Track 1",true,""]')
        self.drive("queue pause")
        self.expect(playing=False)
        self.drive("escape")
        self.assertEqual(self.drive("queue visible"), "true")

    def test_queue_refresh_preserves_visible_and_focused_occurrences(self):
        self.open_queue()
        self.drive("queue scroll")
        before = self.drive("queue position")
        self.assertEqual(before, '["id-3","id-5"]')
        path = self.home / "queue.json"
        data = json.loads(path.read_text())
        data["upcoming"].pop(0)
        path.write_text(json.dumps(data))
        self.drive("queue refresh")
        self.wait_for(lambda: self.drive("queue state").startswith("[11,"))
        self.assertEqual(self.drive("queue position"), before)

    def test_queue_consecutive_deletes_keep_selection_and_share_undo(self):
        self.open_queue()
        self.drive("queue scroll")
        for _ in range(3):
            self.drive("queue delete")
        self.assertEqual(self.drive("queue state"), '[9,"Track 0",false,""]')
        self.assertEqual(self.drive("queue position"), '["id-3","id-8"]')
        self.drive("queue undo")
        self.assertEqual(self.drive("queue state"), '[12,"Track 0",true,""]')
        self.assertFalse((self.home / "edit").exists())

    def test_queue_delete_requires_a_visible_selection_after_refresh(self):
        self.open_queue()
        self.drive("queue scroll")
        path = self.home / "queue.json"
        data = json.loads(path.read_text())
        data["upcoming"].pop(5)
        path.write_text(json.dumps(data))
        self.drive("queue refresh")
        self.wait_for(lambda: self.drive("queue state").startswith("[11,"))
        self.drive("queue delete")
        self.assertEqual(self.drive("queue state"), '[11,"Track 0",true,""]')
        self.drive("queue down")
        self.drive("queue delete")
        self.assertEqual(self.drive("queue state"), '[10,"Track 0",false,""]')
        self.drive("queue undo")

    def test_queue_failure_restores_order_and_removal_uses_uid(self):
        self.open_queue()
        (self.home / "reject").touch()
        self.drive("queue up")
        self.wait_for(lambda: self.drive("queue state") == '[12,"Track 0",true,"Queue change failed"]')
        self.drive("escape")
        self.click_queue()
        self.wait_for(lambda: self.drive("queue state") == '[12,"Track 0",true,""]')
        (self.home / "reject").unlink()
        self.drive("queue swipe -100")
        self.wait_for(lambda: self.drive("queue state") == '[11,"Track 1",true,""]')
        self.assertEqual((self.home / "edit").read_text(), "remove id-0")

    def test_switching_players_cancels_an_uncommitted_removal(self):
        self.open_queue()
        self.drive("queue swipe -100")
        self.assertEqual(self.drive("queue state"), '[11,"Track 1",false,""]')
        self.drive("queue pause")
        self.expect(playing=False)
        other = self.player("Chromium", "Playing")
        self.expect(player="Chromium")
        self.assertEqual(self.drive("queue state"), "closed")
        other.terminate()
        self.expect(player="sonora")
        self.click_queue()
        self.assertEqual(self.drive("queue state"), '[12,"Track 0",true,""]')
        self.assertFalse((self.home / "edit").exists())

    def test_remote_queue_and_player_switch(self):
        self.open_queue(remote=True)
        self.assertEqual(self.drive("queue swipe -100"), '[12,"Track 0",false,""]')
        self.assertEqual(self.drive("queue drag"), '[12,"Track 0",false,""]')
        self.assertFalse((self.home / "edit").exists())
        self.drive("queue pause")
        self.expect(playing=False)
        self.player("Chromium", "Playing")
        self.expect(player="Chromium")
        self.assertEqual(self.drive("queue state"), "closed")
        self.assertEqual(self.drive("queue visible"), "false")

    def test_transport_and_seek_follow_current_track(self):
        self.assertFalse(self.expect(players=0)["widgets"][0]["visible"])
        music = self.player("Music", "Playing")
        before = self.expect(player="Music", title="Night Drive", artist="June Lake", playing=True, canSeek=True)
        self.drive("open")
        self.drive("Pause")
        self.expect(playing=False)
        self.drive("seekStart")
        self.drive("seekEnd")
        self.drive("seekStart")
        self.drive("Next track")
        after = self.expect(title="Another Longer Song.wav")
        self.assertEqual(before["layout"], after["layout"])
        self.drive("seekEnd")
        self.drive("Previous track")
        self.expect(title="Night Drive")
        self.drive("right")
        self.assertEqual(self.expect(playing=True)["popup"], "media")
        self.assertEqual((self.home / "commands").read_text().splitlines(), [
            "Music Pause", "Music SetPosition /track/Night 120000000",
            "Music Next", "Music Previous", "Music Play",
        ])
        music.terminate()
        state = self.expect(players=0)
        self.assertFalse(state["widgets"][0]["visible"])
        self.assertIsNone(state["popup"])

    def test_compact_panel_shows_album_below_artist(self):
        self.player("Music", "Playing")
        self.expect(artist="June Lake", album="After Hours")
        self.drive("open")
        artist = float(self.drive("caption June Lake"))
        album = float(self.drive("caption After Hours"))
        self.assertGreater(album, artist)

    def test_player_picker_keeps_multiline_metadata_in_its_own_row(self):
        self.player("Chromium", "Paused", "   ", "Drake calls his Italian positivity\r\nLive in Rome\u2028Official clip")
        self.expect(player="Chromium")
        self.player("Music", "Playing", "Sonora\nDesktop", "Waltz for Zizi")
        self.expect(player="Sonora Desktop", players=2)
        self.drive("open")
        self.drive("players")
        title = "Drake calls his Italian positivity Live in Rome Official clip"
        self.assertEqual(self.drive("playerSubtitle " + title), "true")
        self.wait_for(lambda: title in self.drive("playerHint " + title))
        self.drive("choose Chromium")
        self.expect(player="Chromium", title=title)

    def test_track_update_preserves_focused_choice(self):
        self.player("Radio", "Paused")
        self.expect(player="Radio")
        self.player("Music", "Playing")
        self.expect(player="Music", players=2)
        self.drive("open")
        self.drive("players")
        self.assertEqual(self.drive("nextPlayer"), "Radio")
        self.drive("Next track")
        self.expect(title="Another Longer Song.wav")
        self.drive("caption Another Longer Song.wav")
        self.drive("confirm")
        self.expect(player="Radio")

    def test_automatic_and_manual_player_selection(self):
        radio = self.player("Radio", "Paused")
        self.expect(player="Radio", canSeek=False)
        self.player("Music", "Playing")
        self.expect(player="Music", players=2)
        self.drive("open")
        self.drive("Pause")
        self.expect(player="Music", playing=False)
        self.drive("Play")
        self.expect(player="Music", playing=True)
        self.drive("players")
        self.drive("choose Radio")
        self.expect(player="Radio", playing=False)
        self.drive("players")
        self.drive("choose Automatic")
        self.expect(player="Music", playing=True)
        self.drive("players")
        self.drive("choose Radio")
        self.expect(player="Radio", playing=False)
        self.assertEqual(self.drive("Next track"), "disabled")
        self.assertEqual(self.drive("seekStart"), "disabled")
        self.drive("right")
        self.expect(player="Radio", playing=True)
        self.assertEqual((self.home / "commands").read_text().splitlines(),
                         ["Music Pause", "Music Play", "Radio Play"])
        radio.terminate()
        self.assertEqual(self.expect(player="Music", players=1)["popup"], "media")

    def test_preview_fine_drag_and_keyboard_seek(self):
        self.player("Music", "Paused")
        self.expect(player="Music")
        self.drive("open")
        self.drive("seekPreview")
        self.drive("caption 2:00")
        self.assertFalse((self.home / "commands").exists())
        self.drive("seekFine")
        self.assertEqual(self.drive("seekRing"), "false")
        self.drive("seekKey")
        self.assertEqual(self.drive("seekRing"), "true")
        self.drive("seekPreview")
        self.assertEqual(self.drive("seekRing"), "true")
        # The pointer travelled half the track. Shift scales the change to a tenth.
        self.assertEqual((self.home / "commands").read_text().splitlines(), [
            "Music SetPosition /track/Night 107000000", "Music SetPosition /track/Night 102000000",
        ])

    def test_video_jumps_remaining_time_speed_and_raise(self):
        self.player("Chromium", "Paused")
        self.expect(player="Chromium")
        self.drive("open")
        self.drive("caption 1:01:34")
        self.drive("−11:41")
        self.drive("1:13:15")
        self.drive("Back 10 seconds")
        self.drive("Forward 10 seconds")
        self.assertEqual(self.drive("speed"), "0.75,1,1.25,1.5")
        self.drive("Open Chromium")
        self.assertEqual((self.home / "commands").read_text().splitlines(), [
            "Chromium SetPosition /track/How 3684000000", "Chromium SetPosition /track/How 3694000000",
            "Chromium Rate 1.5", "Chromium Raise",
        ])

    def open_sonora_modes(self):
        command = self.home / "sonora"
        command.write_text("""#!/bin/sh
[ "$1" = queue ] && exit 1
echo "$@" >> "$HOME/modes"
sleep 0.15
[ -e "$HOME/ignore" ] && exit 0
case "$*" in
  "shuffle on") set -- Shuffle b true ;;
  "shuffle off") set -- Shuffle b false ;;
  "repeat all") set -- LoopStatus s Playlist ;;
  "repeat one") set -- LoopStatus s Track ;;
  "repeat off") set -- LoopStatus s None ;;
  *) exit 1 ;;
esac
busctl --user set-property org.mpris.MediaPlayer2.sonora /org/mpris/MediaPlayer2 org.mpris.MediaPlayer2.Player "$@"
""")
        command.chmod(0o755)
        self.player("sonora", "Playing")
        self.expect(player="sonora")
        self.drive("open")

    def test_sonora_modes_follow_last_press_then_external_changes(self):
        self.open_sonora_modes()
        self.drive("Shuffle")
        self.assertEqual(json.loads(self.drive("modes")), [True, "Repeat off"])
        self.drive("Shuffle")
        self.drive("Repeat off")
        self.drive("Repeat all")
        self.assertEqual(json.loads(self.drive("modes")), [False, "Repeat one"])
        log = self.home / "commands"
        self.wait_for(lambda: log.exists() and len(log.read_text().splitlines()) == 4)
        requests = (self.home / "modes").read_text().splitlines()
        self.assertCountEqual(requests, ["shuffle on", "shuffle off", "repeat all", "repeat one"])
        self.assertEqual(json.loads(self.drive("modes")), [False, "Repeat one"])
        for prop, kind, value in [("Shuffle", "b", "true"), ("LoopStatus", "s", "None")]:
            subprocess.run(["busctl", "--user", "set-property", "org.mpris.MediaPlayer2.sonora",
                            "/org/mpris/MediaPlayer2", "org.mpris.MediaPlayer2.Player", prop, kind, value],
                           env=self.env, check=True)
        self.wait_for(lambda: json.loads(self.drive("modes")) == [True, "Repeat off"])

    def test_ignored_mode_expires_and_pending_mode_stays_with_player(self):
        self.open_sonora_modes()
        (self.home / "ignore").touch()
        self.drive("Shuffle")
        self.assertEqual(json.loads(self.drive("modes")), [True, "Repeat off"])
        self.wait_for(lambda: json.loads(self.drive("modes")) == [False, "Repeat off"])
        self.player("Music", "Paused")
        self.expect(players=2)
        self.drive("Repeat off")
        self.drive("players")
        self.drive("choose Music")
        self.expect(player="Music")
        self.assertEqual(json.loads(self.drive("modes")), [False, "Repeat off"])
        self.assertFalse((self.home / "commands").exists())

    def test_shuffle_and_repeat(self):
        self.player("Music", "Paused")
        self.expect(player="Music")
        self.drive("open")
        for action in ("Shuffle", "Shuffle", "Repeat off", "Repeat all", "Repeat one"):
            self.drive(action)
        self.assertEqual((self.home / "commands").read_text().splitlines(), [
            "Music Shuffle True", "Music Shuffle False", "Music LoopStatus Playlist",
            "Music LoopStatus Track", "Music LoopStatus None",
        ])
