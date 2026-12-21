// Raster Left – panel icon for the left bar. Click opens or closes the bar. It replaces the
// application launcher. Next to it the account's name, unless the top bar's program icons stand
// there (../topbar: its installer sets showName to false, --remove sets it back).
//
// The icon is the usual sidebar icon without an arrow: a frame with a vertical line near its
// left side. Closed: only the outline and the line. Open: the strip left of the line is filled.
// One device pixel strokes, like the clock's Glass TTY, snapped to device pixels so they stay
// sharp at 125 %. At rest topmuted, on hover topink.
//
// The top left screen corner: the closer the pointer comes to it, the further the sidebar's
// edge wanders in the icon, from the left (not to be seen, on the frame) to its place, with the
// strip filled behind it; in the corner the icon is full and the bar opens. With the bar open
// the other way round. The panel has a margin (7 px left, 4 px top at 125 %) where the icon gets
// no pointer, so the position comes from KWin: its script reports the pointer near the corner to
// raster-left, which toggles the bar and publishes "approach" for this icon. No KWin screen
// edge, so no glow. While a window is dragged or a full-screen window is up, nothing; in tablet
// mode raster-left stays closed.
//
// Transfers: KDE's jobs (copies in Dolphin, KIO downloads, KDE Connect files) are known only
// inside plasmashell, which owns org.kde.JobViewServer. This plasmoid lives there, reads them
// with Plasma's own model (NotificationManager, the one behind Plasma's progress popups) and
// hands them to raster-left (setTransfers, JSON) for its Transfers widget: on every change, at
// most twice a second, and again whenever raster-left (re)starts. No panel icon: no transfers
// in the bar, nothing else.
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
import org.kde.notificationmanager as NotificationManager

PlasmoidItem {
    id: root
    preferredRepresentation: compactRepresentation
    compactRepresentation: toggle
    fullRepresentation: toggle
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    toolTipMainText: root.open ? i18n("Close sidebar") : i18n("Open sidebar")
    toolTipSubText: i18n("Meta+Backspace · top left corner")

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
    readonly property real approach: Number(bar.properties.approach) || 0

    KCoreAddons.KUser { id: user }

    // ---- transfers --------------------------------------------------------------------------

    NotificationManager.Notifications {
        id: jobs
        showNotifications: false
        showJobs: true
        showExpired: true
        showDismissed: true
        groupMode: NotificationManager.Notifications.GroupDisabled
    }
    // one object per job, read with the model's roles
    Instantiator {
        id: jobItems
        model: jobs
        delegate: QtObject {
            required property var model
            readonly property var job: model.jobDetails
            readonly property var snapshot: job ? {
                id: String(model.id !== undefined ? model.id : model.notificationId),
                app: model.applicationName || "",
                icon: model.applicationIconName || "",
                summary: model.summary || "",
                state: model.jobState,                      // 0 stopped, 1 running, 2 suspended
                error: model.jobError || 0,
                percent: model.percentage || 0,
                processed: job.processedBytes || 0,
                total: job.totalBytes || 0,
                speed: job.speed || 0,
                files: job.totalFiles || 0,
                source: job.descriptionValue1 || "",
                dest: String(job.effectiveDestUrl || job.destUrl || ""),
                done: !!(model.expired || model.dismissed)
            } : null
            onSnapshotChanged: sendLater.start()
        }
        onObjectAdded: sendLater.start()
        onObjectRemoved: sendLater.start()
    }
    Timer {
        id: sendLater
        interval: 500                                 // at most twice a second
        onTriggered: root.sendTransfers()
    }
    property string lastTransfers: ""
    function sendTransfers(force) {
        const list = []
        for (let i = 0; i < jobItems.count; ++i) {
            const o = jobItems.objectAt(i)
            if (o && o.snapshot) list.push(o.snapshot)
        }
        const json = JSON.stringify(list)
        if (json === lastTransfers && !force) return
        lastTransfers = json
        DBus.SessionBus.asyncCall({ service: "org.raster.Left", path: "/left", iface: "org.raster.Left",
                                    member: "setTransfers", arguments: [new DBus.string(json)] })
    }
    // raster-left started (again): it knows nothing yet
    DBus.DBusServiceWatcher {
        busType: DBus.BusType.Session
        watchedService: "org.raster.Left"
        onRegisteredChanged: if (registered) root.sendTransfers(true)
    }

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
            // raster-left's "approach" (0..1, from the KWin script's pointer reports): how near
            // the pointer is to the screen's top left corner. Reduced motion: end states only.
            readonly property real near: Kirigami.Units.longDuration > 1 ? root.approach : 0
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
                    readonly property color ink: mouse.containsMouse ? root.topink : root.topmuted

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
                    visible: Plasmoid.configuration.showName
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
