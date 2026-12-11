// Raster Left: the veil (setVeil, from the KWin script "rasterrooms").
//
// Shows the room a dock or a zoom would take: the rest of the screen is dimmed a little (black
// at 28 %), the room itself stays clear. Round it a line that reads on any window: the active
// line (#111111, 2 device px) inside its edge, and paper (#f4f4f2, 2 device px) outside it, so
// it shows against light windows and against the dimmed rest alike. No shadow, no corners. The
// surface covers the whole screen and takes no input.
import QtQuick
import QtQuick.Window

Item {
    id: root
    readonly property rect r: rasterLeft.veil
    readonly property real px: 1 / (Window.window ? Window.window.devicePixelRatio : Screen.devicePixelRatio)
    readonly property color dim: Qt.rgba(0, 0, 0, 0.28)

    // the rest of the screen, in four pieces round the room
    Rectangle { x: 0; y: 0; width: root.width; height: root.r.y; color: root.dim }
    Rectangle { x: 0; y: root.r.y + root.r.height; width: root.width; height: root.height - y; color: root.dim }
    Rectangle { x: 0; y: root.r.y; width: root.r.x; height: root.r.height; color: root.dim }
    Rectangle { x: root.r.x + root.r.width; y: root.r.y; width: root.width - x; height: root.r.height; color: root.dim }

    // paper outside the edge, the active line inside it
    Rectangle {
        x: root.r.x - 2 * root.px; y: root.r.y - 2 * root.px
        width: root.r.width + 4 * root.px; height: root.r.height + 4 * root.px
        color: "transparent"
        border.width: 2 * root.px
        border.color: "#f4f4f2"
        antialiasing: false
    }
    Rectangle {
        x: root.r.x; y: root.r.y; width: root.r.width; height: root.r.height
        color: "transparent"
        border.width: 2 * root.px
        border.color: "#111111"
        antialiasing: false
    }
}
