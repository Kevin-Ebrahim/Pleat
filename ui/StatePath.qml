pragma Singleton
import QtQuick
import Quickshell

QtObject {
    function location(source, widgetId) {
        const name = widgetId ? source + "/" + widgetId : source
        const path = Quickshell.statePath(name + ".ini")
        return "file://" + path.split("/").map(part => encodeURIComponent(part)).join("/")
    }
}
