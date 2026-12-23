import Quickshell.Services.Pipewire
import "../.."

CaptureFeed {
    routes: Pipewire.linkGroups.values.filter(group => group.source?.type === PwNodeType.VideoSource)
    // Screen shares are video sources too. Require camera metadata before
    // showing a privacy indicator, even when the consumer is a browser.
    captures: liveRoutes.filter(group => {
        const source = group.source.properties
        return (source["device.api"] === "v4l2" || source["device.api"] === "libcamera"
            || source["media.role"] === "Camera" || !!source["api.v4l2.path"])
            && group.target.properties["media.class"] === "Stream/Input/Video"
    })
    readonly property var inputs: [...new Set(captures.map(group => group.source))]
}
