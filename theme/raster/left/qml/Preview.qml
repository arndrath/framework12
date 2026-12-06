// Raster Left: live previews, right of the bar, one under the other (points 8, 22).
//
// Its own layer-shell surface (overlay, clicks go through), flush with the bar's edge: on its
// height it covers the left ruler. Shown in place (no slide). Only the pictures: no margin,
// no line, no shadow, no corners. A stream runs only while its preview is shown: rasterLeft.previewItems
// empties before the surface is hidden, and the delegates go with it.
//
// rasterLeft.previewItems: [{id, width, height}], window id (KWin's internalId) and its size.
import QtQuick
import org.kde.taskmanager as TaskManager
import org.kde.pipewire as PipeWire

Rectangle {
    id: root
    color: "#000000"                             // only seen if a picture has not come yet
    readonly property int pad: 0                 // keep in step with showPreview() in main.cpp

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
                clip: true
                // The stream's own size can differ a little from the window's (shadows, scale):
                // the picture fills the cell and is cut at its edges, so no bars show.
                PipeWire.PipeWireSourceItem {
                    readonly property real ratio: streamSize.width > 0 && streamSize.height > 0
                                                  ? streamSize.width / streamSize.height : parent.width / Math.max(1, parent.height)
                    anchors.centerIn: parent
                    width: Math.max(parent.width, parent.height * ratio)
                    height: width / ratio
                    nodeId: request.nodeId
                    visible: nodeId > 0              // not "ready": it only gets ready while visible
                }
            }
        }
    }
}
