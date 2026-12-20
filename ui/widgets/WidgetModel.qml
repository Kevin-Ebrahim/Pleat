import QtQuick

ListModel {
    // Preserve delegates through moves and visual edits. Replace just the
    // provider whose commands changed, so its old result cannot arrive late.
    function sync(widgets) {
        for (let i = 0; i < widgets.length; i++) {
            const spec = widgets[i]
            const identity = JSON.stringify([spec.id, spec.source, spec.status, spec.action, spec.metrics,
                                             spec.interval, spec.location, spec.helper_versions, spec.activity?.qml,
                                             spec.slider?.field, spec.slider?.set,
                                             spec.selection?.field, spec.selection?.set,
                                             spec.display_device, spec.keyboard_device, spec.omarchy_shell])
            // Keep argv arrays intact instead of converting them to nested ListModels.
            const definition = JSON.stringify(spec)
            let j = i
            while (j < count && get(j).identity !== identity) j++
            if (j === count) {
                insert(i, {identity, definition})
            } else {
                if (j !== i) move(j, i, 1)
                if (get(i).definition !== definition) setProperty(i, "definition", definition)
            }
        }
        if (count > widgets.length) remove(widgets.length, count - widgets.length)
    }
}
