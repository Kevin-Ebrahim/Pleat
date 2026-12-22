pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "../.."

QtObject {
    id: root
    property var reading: null
    property bool failed: false
    // Share the initial scan across instances and stop when the last one leaves.
    property Instantiator workers: Instantiator {
        model: [...LiveConfig.config.widgets, ...(LiveConfig.config.auxiliary ?? [])]
            .some(w => w.source === "ai-usage") ? 1 : 0
        onCountChanged: if (!count) {
            root.reading = null
            root.failed = false
        }
        delegate: Process {
            id: feed
            command: [Quickshell.env("PLEAT_EXECUTABLE") || Quickshell.shellDir + "/../pleat", "ai-usage-feed"]
            running: true
            stdout: SplitParser {
                onRead: line => {
                    root.reading = JSON.parse(line)
                    root.failed = false
                }
            }
            onRunningChanged: if (!running) {
                root.failed = true
                root.reading = null
                retry.start()
            }
            property Timer retry: Timer {
                interval: 5000
                onTriggered: feed.running = true
            }
        }
    }
}
