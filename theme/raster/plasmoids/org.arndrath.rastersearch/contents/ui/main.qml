// Raster Search – a quiet search field in the panel. Click opens KRunner.
import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.kirigami as Kirigami
import org.kde.plasma.plasma5support as P5Support

PlasmoidItem {
    id: root
    // Same field in panel (compact) and elsewhere (full), so Plasma never shows a plain icon
    preferredRepresentation: compactRepresentation
    compactRepresentation: searchField
    fullRepresentation: searchField
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground

    // Raster tokens
    readonly property color cBg: "#000000"
    readonly property color cLine: "#262626"
    readonly property color cMuted: "#8a8a8a"
    readonly property color cInk: "#f2f2f2"
    readonly property color cLine2: "#5a5a5a" // shortcut hint, quieter than muted

    P5Support.DataSource {
        id: exec
        engine: "executable"
        onNewData: (source, data) => disconnectSource(source)
    }
    function openSearch() {
        exec.connectSource("busctl --user call org.kde.krunner /App org.kde.krunner.App toggleDisplay")
    }

    Component {
        id: searchField
        // No box, no outline (lines mean "active" in Raster).
        // Icon + word sit exactly in the centre; the shortcut fades in on hover
        // to the right of it without moving anything.
        Item {
            id: field
            readonly property int gap: 16
            Layout.preferredWidth: row.implicitWidth + 2 * (hint.implicitWidth + gap) + 16
            Layout.minimumWidth: Layout.preferredWidth
            Layout.fillHeight: true

            // Exactly the middle of the panel: the two spacers left and right only come near it
            // (3 to 9 px off, more the more the two sides differ), so the rest is made up here,
            // on a whole device pixel. Again whenever something above moves.
            property real rowX: (width - row.width) / 2
            function align() {
                listen()
                const w = Window.window
                if (!w) return
                const px = 1 / w.devicePixelRatio
                const x = Math.round((w.width - row.width) / 2 / px) * px - field.mapToItem(null, 0, 0).x
                // never out of the field (a panel without spacers, a vertical one)
                rowX = Math.abs(x - (width - row.width) / 2) <= hint.implicitWidth ? x : (width - row.width) / 2
            }
            onWidthChanged: Qt.callLater(align)
            Connections {
                target: field.Window.window
                function onWidthChanged() { Qt.callLater(field.align) }
            }
            // Listens to everything above in the panel. The chain is not complete when this is
            // created, so each align() looks again; cut on removal, the panel lives on.
            property var above: []
            function later() { Qt.callLater(align); settle.restart() }
            // Plasma glides widgets to a new place without telling: look again until all is still.
            Timer {
                id: settle
                interval: 300
                property string last: ""
                onTriggered: {
                    field.align()
                    const now = String(field.mapToItem(null, 0, 0))
                    if (now !== last) { last = now; restart() }
                }
            }
            function listen() {
                for (let p = field; p; p = p.parent) {
                    if (above.includes(p)) continue
                    above.push(p)
                    for (const s of [p.xChanged, p.yChanged, p.parentChanged]) s.connect(later)
                }
            }
            Component.onDestruction: {
                for (const p of above)
                    if (p) for (const s of [p.xChanged, p.yChanged, p.parentChanged]) s.disconnect(later)
            }
            Window.onWindowChanged: later()
            Component.onCompleted: later()

            RowLayout {
                id: row
                x: field.rowX
                anchors.verticalCenter: parent.verticalCenter
                onWidthChanged: Qt.callLater(field.align)
                spacing: 8

                Kirigami.Icon {
                    source: "search"
                    isMask: true
                    color: mouse.containsMouse ? root.cInk : root.cMuted
                    Layout.preferredWidth: 14
                    Layout.preferredHeight: 14
                }
                Text {
                    text: "Search"
                    color: mouse.containsMouse ? root.cInk : root.cMuted
                    font.family: "IBM Plex Sans"
                    font.pixelSize: 13
                }
            }

            Text {
                id: hint
                anchors.left: row.right
                anchors.leftMargin: parent.gap
                anchors.verticalCenter: row.verticalCenter
                text: "ALT+SPACE"
                color: root.cLine2
                font.family: "IBM Plex Mono"
                font.pixelSize: 10
                font.letterSpacing: 0.5
                opacity: mouse.containsMouse ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 120 } }
            }

            MouseArea {
                id: mouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.openSearch()
            }
        }
    }
}
