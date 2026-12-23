pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "../.."

QtObject {
    id: root
    readonly property var command: [Quickshell.env("PLEAT_EXECUTABLE") || Quickshell.shellDir + "/../pleat", "recording-feed"]
    property var reading: null
    property bool failed: false
    property bool stopFailed: false
    readonly property bool stopping: request.running
    signal stopped(int seconds)

    function stop() {
        if (!reading || stopping) return
        stopFailed = false
        request.command = command.concat(["--stop", reading.session])
        request.running = true
    }

    readonly property Process request: Process {
        onExited: code => {
            if (code && root.reading?.session === command[command.length - 1])
                root.stopFailed = true
        }
    }

    readonly property Instantiator workers: Instantiator {
        model: [...LiveConfig.config.widgets, ...(LiveConfig.config.auxiliary ?? [])]
            .some(w => w.source === "recording") ? 1 : 0
        onCountChanged: if (!count) root.reading = null
        delegate: Process {
            id: feed
            command: root.command
            running: true
            stdout: SplitParser {
                onRead: line => {
                    const next = JSON.parse(line)
                    const previous = root.reading
                    root.failed = false
                    if (next?.session !== previous?.session) root.stopFailed = false
                    root.reading = next
                    if (previous && !next) root.stopped(previous.seconds)
                }
            }
            onExited: {
                root.failed = true
                root.reading = null
                retry.start()
            }
            property Timer retry: Timer {
                interval: 3000
                onTriggered: feed.running = true
            }
        }
    }
}
