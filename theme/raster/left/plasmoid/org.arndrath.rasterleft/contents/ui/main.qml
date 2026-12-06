// Raster Left – panel icon for the left bar, with the account's name next to it. Click opens or
// closes the bar. It replaces the application launcher.
//
// The icon is the usual sidebar icon without an arrow: a frame with a vertical line near its
// left side. Closed: only the outline and the line. Open: the strip left of the line is filled.
// One device pixel strokes, like the clock's Glass TTY, snapped to device pixels so they stay
// sharp at 125 %. At rest topmuted, on hover topink.
//
// The top left screen corner: the closer the pointer comes to it, the further the sidebar's
// edge wanders in the icon, from the left (not to be seen, on the frame) to its place, with the
// strip filled behind it; in the corner the icon is full and the bar opens. With the bar open
// the other way round: the edge wanders back and in the corner the bar closes.
// After that nothing happens until the pointer has left the corner's area. Reduced motion: only
// the two end states. The panel window starts at the screen's corner, so the pointer's position
// in it is its distance from the corner; this replaces a KWin screen edge, which would show
// KDE's glow in the corner. While a window is dragged or a full-screen window is up, the panel
// gets no pointer; in tablet mode raster-left stays closed.
//
// Texts: English, German from the translation (po/de/plasma_applet_org.arndrath.rasterleft.po),
// following System Settings → Region & Language.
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
    toolTipMainText: root.open ? i18n("Close sidebar") : i18n("Open sidebar")
    toolTipSubText: i18n("Meta+Backspace · 3 fingers right")

    // Raster tokens: topink for the name; the icon follows the colour scheme.
    readonly property color topink: "#f2f2f2"
    readonly property color topmuted: "#8a8a8a"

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

            // ---- the corner ----
            readonly property real reach: 40                        // logical px around the corner
            readonly property point origin: rep.mapToItem(null, 0, 0)   // where rep is in the panel window
            property bool armed: true                               // false after a toggle, until the pointer leaves
            readonly property real near: {
                if (!mouse.containsMouse || !armed) return 0
                const d = Math.hypot(mouse.mouseX - mouse.x0, mouse.mouseY - mouse.y0)
                const p = Math.max(0, Math.min(1, (reach - d) / (reach - 1)))
                return Kirigami.Units.longDuration > 1 ? p : 0     // reduced motion: end states only
            }
            // how much of the strip is filled, 0..1
            readonly property real fill: root.open ? 1 - near : near

            Row {
                id: row
                anchors.centerIn: parent
                spacing: Kirigami.Units.smallSpacing * 2

                // 16 logical px = 20 device px at 125 %. Coordinates below are device pixels:
                // frame 18×14, the line 6 px in from its left side.
                Item {
                    id: glyph
                    anchors.verticalCenter: parent.verticalCenter
                    width: 20 * rep.px; height: 20 * rep.px
                    readonly property color ink: mouse.overIcon ? root.topink : root.topmuted

                    component Bar: Rectangle {
                        property int dx; property int dy; property int dw; property int dh
                        x: dx * rep.px; y: dy * rep.px; width: dw * rep.px; height: dh * rep.px
                        color: glyph.ink
                        antialiasing: false
                    }
                    Bar { dx: 1;  dy: 3;  dw: 18; dh: 1 }        // top
                    Bar { dx: 1;  dy: 16; dw: 18; dh: 1 }        // bottom
                    Bar { dx: 1;  dy: 3;  dw: 1;  dh: 14 }       // left
                    Bar { dx: 18; dy: 3;  dw: 1;  dh: 14 }       // right
                    // The sidebar's edge wanders with rep.fill from the frame's left side (dx 1:
                    // on the frame, so not to be seen) to dx 7; the strip left of it is filled.
                    // fill 1 = the full icon (open). Whole device pixels.
                    readonly property int edge: 1 + Math.round(6 * rep.fill)
                    Bar { dx: glyph.edge; dy: 3; dw: 1; dh: 14 }
                    Bar { visible: dw > 0; dx: 2; dy: 4; dw: glyph.edge - 2; dh: 12 }
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: user.fullName || user.loginName
                    color: root.topink
                    font.family: "Glass TTY VT220"
                    font.pointSize: 10
                }
            }

            // From the panel window's corner (the screen's corner) to rep's right and bottom edge.
            MouseArea {
                id: mouse
                x: -rep.origin.x; y: -rep.origin.y
                width: rep.width + rep.origin.x
                height: rep.height + rep.origin.y
                readonly property real x0: 0               // the corner, in this area
                readonly property real y0: 0
                readonly property bool overIcon: containsMouse && mouseX >= rep.origin.x && mouseY >= rep.origin.y
                hoverEnabled: true
                cursorShape: overIcon ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: if (overIcon) root.toggleBar()
                onPositionChanged: {
                    const d = Math.hypot(mouseX - x0, mouseY - y0)
                    if (!rep.armed) { if (d > rep.reach) rep.armed = true; return }
                    if (mouseX < 1 && mouseY < 1) { rep.armed = false; root.toggleBar() }
                }
                onExited: rep.armed = true
            }
        }
    }
}
