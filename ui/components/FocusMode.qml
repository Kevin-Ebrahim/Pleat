pragma Singleton
import QtQuick

QtObject {
    // Both popup hosts and the bar share one keyboard target.
    property bool keyboard: true
}
