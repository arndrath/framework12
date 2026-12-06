// Raster Left: live previews, right of the bar, one under the other (Nachtrag point 8).
//
// Its own layer-shell surface (overlay, clicks go through), flush with the bar's edge. It floats
// like a tooltip, the one allowed exception to "nothing floats over the paper": no corners, no
// shadow, a fine topline line around it. A stream runs only while its preview is shown:
// rasterLeft.previewItems empties before the surface is hidden, and the delegates go with it.
//
// rasterLeft.previewItems: [{id, width, height}], window id (KWin's internalId) and its size.
import QtQuick
import org.kde.taskmanager as TaskManager
import org.kde.pipewire as PipeWire

Rectangle {
    id: root
    color: "#000000"
    readonly property color line: "#262626"      // topline
    readonly property int pad: 8                 // keep in step with showPreview() in main.cpp

    // fine line on the three open sides; the left side is the bar's own edge line
    Rectangle { anchors { top: parent.top; left: parent.left; right: parent.right } height: 1; color: root.line }
    Rectangle { anchors { bottom: parent.bottom; left: parent.left; right: parent.right } height: 1; color: root.line }
    Rectangle { anchors { top: parent.top; bottom: parent.bottom; right: parent.right } width: 1; color: root.line }

    Column {
        x: root.pad; y: root.pad
        spacing: root.pad
        Repeater {
            model: rasterLeft.previewItems
            delegate: Item {
                required property var modelData
                readonly property real inner: root.width - 2 * root.pad
                width: inner
                height: Math.min(Math.floor(inner * Math.max(1, modelData.height) / Math.max(1, modelData.width)), 420)

                TaskManager.ScreencastingRequest { id: request; uuid: modelData.id }
                PipeWire.PipeWireSourceItem {
                    anchors.fill: parent
                    nodeId: request.nodeId
                    visible: nodeId > 0              // not "ready": it only gets ready while visible
                }
            }
        }
    }
}
