import QtQuick
import ".."

// Both widget buttons and the activity switcher use the same popup lifecycle.
Item {
    required property var spec
    required property WidgetState provider
    required property PopupPage page
    property PopupPage islandPage: page
}
