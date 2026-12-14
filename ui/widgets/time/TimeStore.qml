import QtCore
import Quickshell

Settings {
    required property var spec
    location: "file:" + Quickshell.statePath("time-" + spec.source + "-" + spec.id + ".ini")

    function load(fallback) {
        try {
            return JSON.parse(value("session", "null")) ?? fallback
        } catch (error) {
            return fallback
        }
    }

    function save(session) {
        setValue("session", JSON.stringify(session))
        sync()
    }
}
