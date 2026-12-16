// Wayland also supplies pixels for wheel notches. Only phased gestures
// and pixel-only events should follow the trackpad speed setting.
function precise(angle, phase) {
    return phase !== Qt.NoScrollPhase || !angle
}

function distance(angle, pixels, phase, speed) {
    return precise(angle, phase) ? -pixels * speed : -angle / 120 * 60
}

// Keep sub-notch input in integer angle units until the control can step.
function steps(control, angle) {
    const total = control.wheelRemainder + angle
    control.wheelRemainder = total % 120
    return Math.trunc(total / 120)
}
