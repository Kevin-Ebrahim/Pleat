pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Services.Pipewire

QtObject {
    id: feed
    required property var routes
    required property var captures
    readonly property PwObjectTracker tracker: PwObjectTracker {
        objects: {
            const objects = new Set()
            for (const group of feed.routes) {
                objects.add(group)
                objects.add(group.source)
                objects.add(group.target)
            }
            return [...objects]
        }
    }

    readonly property var liveRoutes: routes.filter(group => group.state === PwLinkState.Active
        && group.source?.ready && group.target?.ready)

    function clients(input) {
        const names = captures.filter(group => group.source === input).map(group =>
            group.target.properties["application.name"] || group.target.description || group.target.name || "Unknown app")
        return [...new Set(names)].join(", ")
    }
}
