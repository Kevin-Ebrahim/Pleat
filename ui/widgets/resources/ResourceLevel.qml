import QtQuick
import "../.."

ControlSlide {
    required property real targetValue
    destination: targetValue
    // Negative values mark gaps. The first real sample should appear immediately.
    shouldAnimate: (start, end) => start >= 0 && end >= 0
}
