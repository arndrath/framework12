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
    readonly property color top: "#000000"
    readonly property color topline: "#262626"
    readonly property color topmuted: "#8a8a8a"
    readonly property color topink: "#f2f2f2"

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
    Item {
        Layout.preferredWidth: Kirigami.Units.gridUnit * 16
        Layout.minimumWidth: Kirigami.Units.gridUnit * 10
        Layout.fillHeight: true

        Rectangle {
            id: field
            anchors.fill: parent
            anchors.topMargin: 6
            anchors.bottomMargin: 6
            color: root.top
            radius: 0
            border.width: 1
            border.color: mouse.containsMouse ? root.topmuted : root.topline

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                spacing: 6

                Kirigami.Icon {
                    source: "search"
                    isMask: true
                    color: mouse.containsMouse ? root.topink : root.topmuted
                    Layout.preferredWidth: 14
                    Layout.preferredHeight: 14
                }
                Text {
                    text: "Search"
                    color: mouse.containsMouse ? root.topink : root.topmuted
                    font.family: "IBM Plex Sans"
                    font.pixelSize: 13
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                }
                Text {
                    text: "ALT+SPACE"
                    color: root.topmuted
                    font.family: "IBM Plex Mono"
                    font.pixelSize: 10
                    font.letterSpacing: 0.5
                }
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
}
