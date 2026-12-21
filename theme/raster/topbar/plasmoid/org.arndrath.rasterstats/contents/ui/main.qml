// Raster Stats – CPU, RAM and battery in the top bar, left of the tray's arrow.
//
// CPU and RAM: the last minute as 12 columns, one per 5 s, the newest on the right. A column is
// the mean of its 5 s, so a short peak does not warn. It keeps the colour of its own value:
// topink, warn from 75 %, sig from 90 %, so a tight moment can still be seen a little later.
// Battery: a level line, its rest in topline; warn at 20 %, sig at 10 %, on the mains always
// topink. The thresholds are in the widget's settings.
// The word (CPU, RAM, BAT) turns into the percentage, in the same place, while the pointer is on
// that display or while its value is in the warning range. The number is the newest column's.
// Nothing blinks, nothing moves. Click: System Monitor.
//
// Sizes are whole device pixels, and the whole drawing is shifted by less than one pixel so it
// starts on one, wherever the panel puts the widget. The panel is redrawn once per 5 s.
//
// In tablet mode raster-left's tablet bar covers the panel: nothing is drawn, the columns go on.
//
// Test mode (settings key testValues, JSON): fixed values, no load needed. See the README.
import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.coreaddons as KCoreAddons
import org.kde.ksysguard.sensors as Sensors
import org.kde.plasma.plasma5support as P5Support
import org.kde.plasma.private.battery
import org.kde.plasma.workspace.dbus as DBus

PlasmoidItem {
    id: root
    preferredRepresentation: fullRepresentation
    fullRepresentation: display
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    toolTipMainText: ""                              // own tooltip (Tip.qml)
    toolTipSubText: ""

    // Raster tokens
    readonly property color topink: "#f2f2f2"
    readonly property color topmuted: "#8a8a8a"
    readonly property color topline: "#262626"
    readonly property color warn: "#c6a100"
    readonly property color sig: "#d71921"

    readonly property int columns: 12
    readonly property int step: 5000                 // ms per column

    // {"cpu": [12 values], "ram": [...], "bat": 15, "plugged": false, "hover": "cpu"}, each optional
    readonly property var test: {
        const t = Plasmoid.configuration.testValues
        if (!t) return null
        try { return JSON.parse(t) } catch (e) { console.warn("rasterstats: testValues:", e); return null }
    }

    // ---- CPU, RAM -----------------------------------------------------------------------------

    // Collects a sensor's values into means over one step, weighted by how long each one stood
    // (ksystemstats reports only changes).
    component Sampler: Item {
        id: sampler
        property alias sensorId: sensor.sensorId
        property var history: []                     // percent, newest last
        readonly property real now: Number(sensor.value)
        property real value: NaN
        property real sum: 0
        property real span: 0
        property real at: 0
        function add() {
            const t = Date.now()
            const dt = t - at
            at = t
            if (isNaN(value) || dt <= 0) return
            sum += value * dt
            span += dt
        }
        function close() {
            add()
            if (span <= 0) return
            history = history.concat([Math.max(0, Math.min(100, sum / span))]).slice(-root.columns)
            sum = 0
            span = 0
        }
        Sensors.Sensor {
            id: sensor
            onValueChanged: {
                const v = Number(value)
                if (value === undefined || isNaN(v)) return
                sampler.add()
                sampler.value = v
            }
        }
    }
    Sampler { id: cpu; sensorId: "cpu/all/usage" }
    Sampler { id: ram; sensorId: "memory/physical/usedPercent" }
    Timer {
        interval: root.step
        running: true
        repeat: true
        onTriggered: { cpu.close(); ram.close() }
    }
    readonly property var cpuHistory: test && test.cpu ? test.cpu : cpu.history
    readonly property var ramHistory: test && test.ram ? test.ram : ram.history

    function loadLevel(v) {
        return v >= Plasmoid.configuration.loadCritical ? 2 : v >= Plasmoid.configuration.loadWarn ? 1 : 0
    }
    readonly property var levelColours: [topink, warn, sig]

    // ---- battery ------------------------------------------------------------------------------

    BatteryControlModel { id: battery }              // the one behind Plasma's battery widget
    readonly property bool hasBattery: (test && test.bat !== undefined) || battery.hasInternalBatteries
    readonly property int batPercent: test && test.bat !== undefined ? test.bat : battery.percent
    readonly property bool plugged: test && test.plugged !== undefined ? test.plugged : battery.pluggedIn
    readonly property int batLevel: plugged ? 0
        : batPercent <= Plasmoid.configuration.batteryCritical ? 2
        : batPercent <= Plasmoid.configuration.batteryWarn ? 1 : 0

    // ---- tooltip ------------------------------------------------------------------------------

    // The amounts for the tooltip are asked for only while it is up.
    property bool tipUp: false
    Sensors.Sensor { id: ramUsed; sensorId: "memory/physical/used"; enabled: root.tipUp }
    Sensors.Sensor { id: ramTotal; sensorId: "memory/physical/total"; enabled: root.tipUp }
    function duration(ms) {
        return KCoreAddons.Format.formatDuration(ms, KCoreAddons.FormatTypes.HideSeconds)
    }
    function percent(v) { return isNaN(v) ? "–" : i18nc("a percentage", "%1%", Math.round(v)) }
    readonly property string tipText: {
        if (!tipUp) return ""
        const lines = [i18n("CPU %1", percent(test && test.cpu ? test.cpu[test.cpu.length - 1] : cpu.now)),
                       i18n("RAM %1 of %2", ramUsed.formattedValue, ramTotal.formattedValue)]
        if (hasBattery) {
            const left = battery.smoothedRemainingMsec
            const p = percent(batPercent)
            if (plugged) {
                const charging = test ? true : battery.state === BatteryControlModel.Charging
                lines.push(charging ? (left > 0 ? i18n("Battery %1, charging, full in %2", p, duration(left)) : i18n("Battery %1, charging", p))
                                    : i18n("Battery %1, plugged in", p))
            } else {
                lines.push(left > 0 ? i18n("Battery %1, %2 left", p, duration(left)) : i18n("Battery %1", p))
            }
        }
        return lines.join("\n")
    }

    // ---- tablet mode, System Monitor ----------------------------------------------------------

    DBus.Properties {
        id: bar
        busType: DBus.BusType.Session
        service: "org.raster.Left"
        path: "/left"
        iface: "org.raster.Left"
    }
    DBus.DBusServiceWatcher {                        // raster-left started again: read it again
        busType: DBus.BusType.Session
        watchedService: "org.raster.Left"
        onRegisteredChanged: if (registered) bar.updateAll()
    }
    readonly property bool tablet: bar.properties.tablet === true

    P5Support.DataSource {
        id: exec
        engine: "executable"
        onNewData: (source, data) => disconnectSource(source)
    }
    function openMonitor() { exec.connectSource("kstart --application org.kde.plasma-systemmonitor") }

    // ---- drawing ------------------------------------------------------------------------------

    Component {
        id: display
        Item {
            id: rep
            // one device pixel, from the window's ratio (Screen reports 2 at 125 %)
            readonly property real px: 1 / (Window.window ? Window.window.devicePixelRatio : Screen.devicePixelRatio)
            function whole(logical) { return Math.round(logical / px) }        // logical -> device px
            readonly property int wordW: whole(30)
            readonly property int wordGap: whole(6)
            readonly property int gaugeW: columns * 4                          // 38.4 at 125 %
            readonly property int gaugeH: whole(20)
            readonly property int between: whole(16)
            readonly property int columns: root.columns

            Layout.preferredWidth: row.width + 16
            Layout.minimumWidth: Layout.preferredWidth
            Layout.maximumWidth: Layout.preferredWidth
            Layout.fillHeight: true

            // the shift to the next whole device pixel, again whenever something above moves
            property point shift: Qt.point(0, 0)
            function align() {
                listen()
                const p = rep.mapToItem(null, 0, 0)
                const s = Qt.point(Math.round(p.x / px) * px - p.x, Math.round(p.y / px) * px - p.y)
                if (Math.abs(s.x - shift.x) > 0.001 || Math.abs(s.y - shift.y) > 0.001) shift = s
            }
            onPxChanged: Qt.callLater(align)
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
                    rep.align()
                    const now = String(rep.mapToItem(null, 0, 0))
                    if (now !== last) { last = now; restart() }
                }
            }
            function listen() {
                for (let p = rep; p; p = p.parent) {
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

            component Display: Item {
                id: gauge
                property string word
                property real value                  // percent for the number
                property bool alert: false           // in the warning range
                property string testName
                default property alias picture: holder.data
                readonly property bool lit: area.containsMouse || (root.test && root.test.hover === testName) || false
                readonly property bool number: (lit || alert) && !isNaN(value)
                width: (rep.wordW + rep.wordGap + rep.gaugeW) * rep.px
                height: rep.height

                Text {
                    // right-aligned, on a whole device pixel
                    x: Math.floor(rep.wordW - implicitWidth / rep.px) * rep.px
                    y: Math.round((gauge.height - implicitHeight) / 2 / rep.px) * rep.px
                    text: gauge.number ? i18nc("a percentage", "%1%", Math.round(gauge.value)) : gauge.word
                    color: gauge.number ? root.topink : root.topmuted
                    font.family: gauge.number ? "Glass TTY VT220" : "IBM Plex Mono"
                    // the number like the clock: its 7 pt come out as 14 px on this screen (Plasma's
                    // clock counts with the screen's real density); "100%" is 28 px wide
                    font.pixelSize: gauge.number ? 14 : 11
                    font.weight: gauge.number ? Font.Medium : Font.Normal
                }
                Item {
                    id: holder
                    x: (rep.wordW + rep.wordGap) * rep.px
                    y: Math.round((gauge.height / rep.px - rep.gaugeH) / 2) * rep.px
                    width: rep.gaugeW * rep.px
                    height: rep.gaugeH * rep.px
                }
                MouseArea {
                    id: area
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.openMonitor()
                }
            }
            component Columns: Item {
                id: cols
                property var history
                anchors.fill: parent
                Repeater {
                    model: rep.columns
                    Rectangle {
                        required property int index
                        readonly property int at: index - rep.columns + cols.history.length
                        readonly property real value: at >= 0 ? cols.history[at] : NaN
                        readonly property int h: Math.max(2, Math.round(rep.gaugeH * value / 100))
                        visible: at >= 0
                        x: (index * 4 + 2) * rep.px
                        y: (rep.gaugeH - h) * rep.px
                        width: 2 * rep.px
                        height: h * rep.px
                        color: root.levelColours[root.loadLevel(value)]
                        antialiasing: false
                    }
                }
            }

            Row {
                id: row
                visible: !root.tablet
                x: Math.round((rep.width - width) / 2 / rep.px) * rep.px + rep.shift.x
                y: rep.shift.y
                spacing: rep.between * rep.px

                Display {
                    word: "CPU"; testName: "cpu"
                    value: root.cpuHistory.length ? root.cpuHistory[root.cpuHistory.length - 1] : NaN
                    alert: root.loadLevel(value) > 0
                    Columns { history: root.cpuHistory }
                }
                Display {
                    word: "RAM"; testName: "ram"
                    value: root.ramHistory.length ? root.ramHistory[root.ramHistory.length - 1] : NaN
                    alert: root.loadLevel(value) > 0
                    Columns { history: root.ramHistory }
                }
                Display {
                    visible: root.hasBattery
                    word: "BAT"; testName: "bat"
                    value: root.batPercent
                    alert: root.batLevel > 0
                    // on the columns' ground line
                    Rectangle {
                        y: (rep.gaugeH - 2) * rep.px
                        width: rep.gaugeW * rep.px; height: 2 * rep.px
                        color: root.topline
                        antialiasing: false
                    }
                    Rectangle {
                        y: (rep.gaugeH - 2) * rep.px
                        width: Math.round(rep.gaugeW * Math.max(0, Math.min(100, root.batPercent)) / 100) * rep.px
                        height: 2 * rep.px
                        color: root.levelColours[root.batLevel]
                        antialiasing: false
                    }
                }
            }

            HoverHandler {
                id: over
                enabled: !root.tablet
                onHoveredChanged: hovered ? tip.rest(rep) : tip.leave(rep)
            }
            Binding { target: root; property: "tipUp"; value: over.hovered }
            Tip { id: tip; head: root.tipText }
        }
    }
}
