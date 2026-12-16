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

// Navigation starts fresh on reversal. Convert trackpad distances to the
// same units as the wheel while preserving each control's gesture threshold.
function navigationSteps(control, angle, pixels, phase, pixelsPerStep) {
    if (phase === Qt.ScrollBegin) control.wheelRemainder = 0
    if (phase === Qt.ScrollMomentum) return 0
    const delta = precise(angle, phase) ? pixels * 120 / pixelsPerStep : angle
    if (delta * control.wheelRemainder < 0) control.wheelRemainder = 0
    return -steps(control, delta)
}
