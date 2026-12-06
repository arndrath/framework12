// Raster Left: live previews, right of the bar and its ruler, one under the other (points 8, 22).
//
// Its own layer-shell surface (overlay, clicks go through), flush with the ruler's right edge,
// shown in place (no slide). Paper (#f4f4f2): together with the hovered row and the ruler's
// light section beside it, one sheet. No line, no shadow, no corners. A stream runs only while
// its preview is shown: rasterLeft.previewItems empties before the surface is hidden, and the
// delegates go with it.
//
// rasterLeft.previewItems: [{id, width, height}], window id (KWin's internalId) and its size.
import QtQuick
import org.kde.taskmanager as TaskManager
import org.kde.pipewire as PipeWire

Rectangle {
    id: root
    color: "#f4f4f2"                             // paper
    readonly property int pad: 8                 // keep in step with showPreview() in main.cpp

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
