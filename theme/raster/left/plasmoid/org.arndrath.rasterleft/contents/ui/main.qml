// Raster Left – panel icon for the left bar, with the account's name next to it. Click opens or
// closes the bar. It replaces the application launcher.
//
// The icon is drawn here, from lines only (no outline, corners 0), in the colour scheme's text
// colour, and it shows the state by its shape:
//   closed  |=    the screen edge, the entries waiting to the right of it
//   open    =|    the same shape mirrored: the entries are in the bar, the line is its edge
// Lines are snapped to device pixels, so they stay sharp at 125 %.
import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.kirigami as Kirigami
import org.kde.coreaddons as KCoreAddons
import org.kde.plasma.plasma5support as P5Support
import org.kde.plasma.workspace.dbus as DBus

PlasmoidItem {
    id: root
    preferredRepresentation: compactRepresentation
    compactRepresentation: toggle
    fullRepresentation: toggle
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    toolTipMainText: root.open ? "Linke Leiste schließen" : "Linke Leiste öffnen"
    toolTipSubText: "Meta+Backspace · 3 Finger nach rechts"

    // Raster tokens: topink for the name; the icon follows the colour scheme.
    readonly property color topink: "#f2f2f2"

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

    KCoreAddons.KUser { id: user }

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
            id: rep
            // One device pixel. The window's ratio, not Screen's: with fractional scaling the
            // screen reports 2 while the panel is drawn at 1.25.
            readonly property real px: 1 / (Window.window ? Window.window.devicePixelRatio : Screen.devicePixelRatio)
            Layout.preferredWidth: row.implicitWidth + 2 * Kirigami.Units.smallSpacing
            Layout.minimumWidth: Layout.preferredWidth
            Layout.fillHeight: true

            Row {
                id: row
                anchors.centerIn: parent
                spacing: Kirigami.Units.smallSpacing * 2

                // 16 logical px = 20 device px at 125 %. Coordinates below are device pixels.
                Item {
                    id: glyph
                    anchors.verticalCenter: parent.verticalCenter
                    width: 20 * rep.px; height: 20 * rep.px
                    readonly property color ink: Kirigami.Theme.textColor

                    component Bar: Rectangle {
                        property int dx; property int dy; property int dw; property int dh
                        x: dx * rep.px; y: dy * rep.px; width: dw * rep.px; height: dh * rep.px
                        color: glyph.ink
                        antialiasing: false
                    }
                    // edge: left when closed, right when open
                    Bar { dx: root.open ? 15 : 3; dy: 2; dw: 2; dh: 16 }
                    // two short lines on the other side of it
                    Bar { dx: root.open ? 4 : 8; dy: 7;  dw: 8; dh: 2 }
                    Bar { dx: root.open ? 4 : 8; dy: 11; dw: 8; dh: 2 }
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: user.fullName || user.loginName
                    color: root.topink
                    font.family: "Glass TTY VT220"
                    font.pointSize: 10
                }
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
