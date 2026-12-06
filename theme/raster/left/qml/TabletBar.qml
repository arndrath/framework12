// Raster Left: the top bar in tablet mode. It covers the Plasma panel (which is not touched):
// 56 px, black like the frame, the three modes as words on the left, battery and clock on the
// right. No search, no sidebar icon, no boxes, corners 0.
//
//   Notes    Xournal++ (Flatpak com.github.xournalpp.xournalpp)
//   Draw     Krita (Flatpak org.kde.krita)
//   Present  for now: ~/Nextcloud/Präsentationen in the file manager
//
// Tap a mode: its window to the front, maximised, or the program starts (and its window is
// maximised when it comes). Tap the marked mode again: back to the desktop. The marked mode is
// the one whose window is active, so it is right at once after folding, too.
//
// "rasterLeft" is the C++ object (main.cpp).
import QtQuick
import QtQuick.Window
import org.kde.taskmanager as TaskManager

Rectangle {
    id: root
    color: "#000000"

    readonly property color ink: "#f2f2f2"
    readonly property color quiet: "#8a8a8a"
    readonly property color quieter: "#5a5a5a"
    readonly property color line: "#262626"
    readonly property color alarm: "#d71921"
    readonly property int pad: 16
    readonly property string entryFont: "Glass TTY VT220"
    readonly property string labelFont: "IBM Plex Mono"
    readonly property real px: 1 / (Window.window ? Window.window.devicePixelRatio : Screen.devicePixelRatio)

    readonly property var modes: [
        { id: "notes", label: i18n("Notes"), app: "com.github.xournalpp.xournalpp" },
        { id: "draw", label: i18n("Draw"), app: "org.kde.krita" },
        { id: "present", label: i18n("Present"), app: "org.kde.dolphin", title: "Präsentationen" },
    ]

    // ---- windows --------------------------------------------------------------------------------
    TaskManager.TasksModel {
        id: tasks
        groupMode: TaskManager.TasksModel.GroupDisabled
        filterByScreen: false
        filterByVirtualDesktop: false
        filterByActivity: false
    }
    property var wins: []                         // [{row, app, title, active, minimized, maximized}]
    function refresh() {
        const R = TaskManager.AbstractTasksModel
        const list = []
        for (let i = 0; i < tasks.count; ++i) {
            const idx = tasks.index(i, 0)
            list.push({ row: i, app: tasks.data(idx, R.AppId) || "", title: tasks.data(idx, Qt.DisplayRole) || "",
                        active: tasks.data(idx, R.IsActive) === true, minimized: tasks.data(idx, R.IsMinimized) === true,
                        maximized: tasks.data(idx, R.IsMaximized) === true })
        }
        wins = list
        // a program started from here: maximise its window when it comes
        if (pending) {
            const w = list.find(w => root.owns(pending, w))
            if (w) { pending = null; if (!w.maximized) tasks.requestToggleMaximized(tasks.index(w.row, 0)) }
        }
    }
    Connections {
        target: tasks
        function onDataChanged() { Qt.callLater(root.refresh) }
        function onRowsInserted() { Qt.callLater(root.refresh) }
        function onRowsRemoved() { Qt.callLater(root.refresh) }
        function onModelReset() { Qt.callLater(root.refresh) }
    }
    Component.onCompleted: refresh()

    function owns(mode, w) {
        return w.app === mode.app && (!mode.title || w.title.indexOf(mode.title) >= 0)
    }
    readonly property string marked: {
        const a = wins.find(w => w.active && !w.minimized)
        const m = a ? modes.find(m => owns(m, a)) : null
        return m ? m.id : ""
    }
    property var pending: null                    // a mode whose program was just started

    function tap(mode) {
        if (marked === mode.id) { rasterLeft.showDesktop(); return }
        const w = wins.find(w => owns(mode, w))
        if (w) {
            const idx = tasks.index(w.row, 0)
            tasks.requestActivate(idx)
            if (!w.maximized) tasks.requestToggleMaximized(idx)
            return
        }
        pending = mode
        if (mode.id === "present") rasterLeft.openPresentations()
        else rasterLeft.launch(mode.app)
    }

    // ---- modes, left ------------------------------------------------------------------------------
    Row {
        id: modeRow
        x: root.pad
        height: parent.height
        Repeater {
            model: root.modes
            delegate: Item {
                id: mode
                required property var modelData
                readonly property bool on: root.marked === modelData.id
                // the whole height is the touch target
                width: word.implicitWidth + 2 * root.pad
                height: modeRow.height
                Text {
                    id: word
                    anchors.centerIn: parent
                    text: mode.modelData.label
                    color: mode.on || area.pressed || area.containsMouse ? root.ink : root.quiet
                    font.family: root.entryFont
                    font.pixelSize: 16
                }
                // marked: a solid line under the word, like the active line in the bar
                Rectangle {
                    visible: mode.on
                    anchors { left: word.left; right: word.right; top: word.bottom; topMargin: 4 }
                    height: 2
                    color: root.ink
                }
                MouseArea {
                    id: area
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: root.tap(mode.modelData)
                }
            }
        }
    }

    // ---- battery and clock, right ------------------------------------------------------------------
    Row {
        anchors { right: parent.right; rightMargin: root.pad; verticalCenter: parent.verticalCenter }
        spacing: root.pad

        // battery: an outline from whole device pixels, filled to the level; the percent next to it.
        // Red only when it is low and not charging.
        Item {
            id: battery
            visible: rasterLeft.battery >= 0
            readonly property bool low: rasterLeft.battery < 10 && !rasterLeft.charging
            readonly property color ink: low ? root.alarm : root.quiet
            width: glyph.width + 8 + percent.implicitWidth
            height: 20
            anchors.verticalCenter: parent.verticalCenter
            Item {
                id: glyph
                anchors.verticalCenter: parent.verticalCenter
                width: 24 * root.px; height: 12 * root.px
                component Px: Rectangle {
                    property int dx; property int dy; property int dw; property int dh
                    x: dx * root.px; y: dy * root.px; width: dw * root.px; height: dh * root.px
                    color: battery.ink
                    antialiasing: false
                }
                Px { dx: 0; dy: 0; dw: 22; dh: 1 }
                Px { dx: 0; dy: 11; dw: 22; dh: 1 }
                Px { dx: 0; dy: 0; dw: 1; dh: 12 }
                Px { dx: 21; dy: 0; dw: 1; dh: 12 }
                Px { dx: 22; dy: 4; dw: 2; dh: 4 }                       // the knob
                Px { dx: 2; dy: 2; dh: 8; dw: Math.round(18 * Math.max(0, rasterLeft.battery) / 100) }
            }
            Text {
                id: percent
                anchors { left: glyph.right; leftMargin: 8; verticalCenter: parent.verticalCenter }
                text: rasterLeft.battery + " %" + (rasterLeft.charging ? " +" : "")
                color: battery.ink
                font.family: root.entryFont
                font.pixelSize: 16
            }
        }

        Text {
            id: clock
            anchors.verticalCenter: parent.verticalCenter
            color: root.ink
            font.family: root.entryFont
            font.pixelSize: 16
            function tick() { text = Qt.formatDateTime(new Date(), "dd/MM/yyyy HH:mm") }
            Component.onCompleted: tick()
            Timer {
                // checked every second, so the minute changes on time
                running: true; repeat: true
                interval: 1000
                onTriggered: clock.tick()
            }
        }
    }

    // a fine line at the bottom edge, towards the paper (like the bar's edge)
    Rectangle {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: root.px
        color: root.line
    }
}
