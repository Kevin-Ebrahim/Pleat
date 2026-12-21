pragma ComponentBehavior: Bound
import QtQuick
import qs

Column {
    id: picker
    required property var widget
    readonly property var variants: ["Inbox", "Review", "Repos"]
    spacing: 8

    SegmentedControl {
        id: tabs
        width: picker.width
        tones: picker.widget.tones
        labels: picker.variants
        selectedIndex: 0
        onChosen: index => {
            selectedIndex = index
            view.showVariant()
        }
    }

    Loader {
        id: view
        width: picker.width
        readonly property string file: picker.variants[tabs.selectedIndex] + ".qml"
        function showVariant() {
            setSource(Qt.resolvedUrl(file), {widget: picker.widget})
        }
        Component.onCompleted: showVariant()
    }

    PanelNote {
        visible: view.status === Loader.Error
        tones: picker.widget.tones
        text: "Could not load " + view.file + ". Check the preview log."
    }
}
