// Raster Left – panel icon for the left bar. Click opens or closes it; a fine line under the
// icon shows that it is open (solid line = active). It replaces the application launcher.
import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.kirigami as Kirigami
import org.kde.plasma.plasma5support as P5Support
import org.kde.plasma.workspace.dbus as DBus

PlasmoidItem {
    id: root
    preferredRepresentation: compactRepresentation
    compactRepresentation: toggle
    fullRepresentation: toggle
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    toolTipMainText: "Linke Leiste"
    toolTipSubText: "Meta+Backspace · 3 Finger nach rechts"

    // Raster tokens
    readonly property color cMuted: "#8a8a8a"
    readonly property color cInk: "#f2f2f2"

    // State of the bar: property "open" of org.raster.Left, updated by PropertiesChanged.
    // Reading it starts raster-left (D-Bus activation) if it is not running yet.
    DBus.Properties {
        id: bar
        busType: DBus.BusType.Session
        service: "org.raster.Left"
        path: "/left"
        iface: "org.raster.Left"
    }
    readonly property bool open: bar.properties.open === true

    P5Support.DataSource {
        id: exec
        engine: "executable"
        onNewData: (source, data) => disconnectSource(source)
    }
    function toggleBar() {
        exec.connectSource("busctl --user call org.raster.Left /left org.raster.Left toggle")
    }

    Component {
        id: toggle
        Item {
            Layout.preferredWidth: 36
            Layout.minimumWidth: 36
            Layout.fillHeight: true

            Kirigami.Icon {
                id: icon
                anchors.centerIn: parent
                width: 16; height: 16
                source: "sidebar-expand-left"
                isMask: true
                color: mouse.containsMouse || root.open ? root.cInk : root.cMuted
            }
            // Open: a fine solid line under the icon, one device pixel high.
            Rectangle {
                visible: root.open
                anchors.horizontalCenter: icon.horizontalCenter
                anchors.top: icon.bottom
                anchors.topMargin: 4
                width: icon.width
                height: 1 / Screen.devicePixelRatio
                color: root.cInk
            }
            MouseArea {
                id: mouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.toggleBar()
            }
        }
    }
}
