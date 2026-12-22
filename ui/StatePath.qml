pragma Singleton
import QtQuick
import Quickshell

QtObject {
    function location(source, widgetId) {
        const name = widgetId ? source + "/" + widgetId : source
        return fileUrl(Quickshell.statePath(name + ".ini"))
    }

    function fileUrl(path) {
        return "file://" + path.split("/").map(part => encodeURIComponent(part)).join("/")
    }
}
