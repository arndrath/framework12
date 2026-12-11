// Raster Left: the veil (setVeil, from the KWin script "rasterrooms").
//
// Shows the room a dock or a zoom would take: the rest of the screen lies half under paper
// (#f4f4f2 at 50 %), the room itself stays clear, with the active line round it: #111111,
// 2 device px, inside its edge. No shadow, no corners. The surface covers the whole screen and
// takes no input.
import QtQuick
import QtQuick.Window

Item {
    id: root
    readonly property rect r: rasterLeft.veil
    readonly property real px: 1 / (Window.window ? Window.window.devicePixelRatio : Screen.devicePixelRatio)
    readonly property color paper: "#f4f4f2"
    readonly property real cover: 0.5

    // the rest of the screen, in four pieces round the room
    Rectangle { x: 0; y: 0; width: root.width; height: root.r.y; color: root.paper; opacity: root.cover }
    Rectangle { x: 0; y: root.r.y + root.r.height; width: root.width; height: root.height - y; color: root.paper; opacity: root.cover }
    Rectangle { x: 0; y: root.r.y; width: root.r.x; height: root.r.height; color: root.paper; opacity: root.cover }
    Rectangle { x: root.r.x + root.r.width; y: root.r.y; width: root.width - x; height: root.r.height; color: root.paper; opacity: root.cover }

    // the active line round the room
    Rectangle {
        x: root.r.x; y: root.r.y; width: root.r.width; height: root.r.height
        color: "transparent"
        border.width: 2 * root.px
        border.color: "#111111"
        antialiasing: false
    }
}
