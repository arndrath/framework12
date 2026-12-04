// Raster Search – a quiet search field in the panel. Click opens KRunner.
import QtQuick
import QtQuick.Layouts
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
            readonly property int gap: 16
            Layout.preferredWidth: row.implicitWidth + 2 * (hint.implicitWidth + gap) + 16
            Layout.minimumWidth: Layout.preferredWidth
            Layout.fillHeight: true

            RowLayout {
                id: row
                anchors.centerIn: parent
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
