// Raster – tooltip of the top bar's widgets: black, corners 0, a fine line, no shadow (Plasma's
// own is drawn by the Plasma Style, round and with a shadow). The same file in rasterapps and
// rasterstats: a plasmoid package cannot use another one's files.
import QtQuick
import QtQuick.Window
import org.kde.plasma.core as PlasmaCore

PlasmaCore.Dialog {
    id: tip
    property string head: ""
    property string body: ""
    type: PlasmaCore.Dialog.Tooltip
    flags: Qt.ToolTip | Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus | Qt.WindowTransparentForInput
    location: PlasmaCore.Types.TopEdge
    backgroundHints: PlasmaCore.Types.NoBackground
    outputOnly: true

    // Show at an item after a short rest; hide at once.
    function rest(item) { visualParent = item; if (!visible) wait.restart() }
    function leave(item) { if (visualParent === item) { wait.stop(); visible = false } }

    mainItem: Rectangle {
        width: Math.ceil(Math.max(headText.width, bodyText.width)) + 24
        height: Math.ceil(texts.height) + 16
        color: "#000000"
        border { color: "#262626"; width: 1 }
        Timer { id: wait; interval: 500; onTriggered: tip.visible = tip.head !== "" }
        Column {
            id: texts
            x: 12; y: 8
            spacing: 4
            Text {
                id: headText
                visible: text !== ""
                width: Math.min(implicitWidth, 420)
                text: tip.head
                textFormat: Text.PlainText
                color: "#f2f2f2"
                font { family: "IBM Plex Sans"; pixelSize: 13 }
                elide: Text.ElideMiddle
            }
            Text {
                id: bodyText
                visible: text !== ""
                width: Math.min(implicitWidth, 420)
                text: tip.body
                textFormat: Text.PlainText
                color: "#8a8a8a"
                font { family: "IBM Plex Sans"; pixelSize: 13 }
                elide: Text.ElideRight
            }
        }
    }
}
