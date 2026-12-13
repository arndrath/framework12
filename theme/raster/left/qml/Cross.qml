// Raster Left: the x to close a window (rows in Bar.qml, fields in Minimap.qml). Two lines,
// topquiet, topink while the pointer is on it (hot). No box.
import QtQuick
import QtQuick.Window

Item {
    id: cross
    property bool hot: false
    anchors.centerIn: parent
    width: 8; height: 8
    Repeater {
        model: [45, -45]
        Rectangle {
            required property int modelData
            anchors.centerIn: parent
            width: 11; height: 1.5 / (Window.window ? Window.window.devicePixelRatio : Screen.devicePixelRatio)
            rotation: modelData
            antialiasing: true
            color: cross.hot ? "#f2f2f2" : "#5a5a5a"
        }
    }
}
