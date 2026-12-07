// Raster Left: the top bar in tablet mode. It covers the Plasma panel exactly (same height; the
// panel is not touched): black like the frame, tabs as words on the left, battery and clock on
// the right. No search, no sidebar icon, no boxes, corners 0.
//
//   Desktop  the desktop: the mode apps are minimised (not closed)
//   Notes    Xournal++ (Flatpak com.github.xournalpp.xournalpp)
//   Draw     Krita (Flatpak org.kde.krita)
//   Present  for now: ~/Nextcloud/Präsentationen in the file manager
//
// Tabs switch: the solid line jumps under the tapped tab at once. Its window comes to the front,
// maximised, and the previous mode's app is minimised. If the app is not running yet, a fine
// line wanders under the word (topmuted; still with reduced motion) while it starts, and the
// switch happens when its window is there. Folded: the tab of the active window is marked, or
// Desktop. Xournal++ is started quietly in the background then (minimised) if it is not running;
// Krita is not.
//
// "rasterLeft" is the C++ object (main.cpp).
import QtQuick
import QtQuick.Window
import org.kde.kirigami as Kirigami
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
    readonly property bool animate: Kirigami.Units.longDuration > 1

    readonly property var tabs: [
        { id: "desktop", label: i18n("Desktop") },
        { id: "notes", label: i18n("Notes"), app: "com.github.xournalpp.xournalpp" },
        { id: "draw", label: i18n("Draw"), app: "org.kde.krita" },
        { id: "present", label: i18n("Present"), app: "org.kde.dolphin", title: "Präsentationen" },
    ]
    function tabOf(id) { return tabs.find(t => t.id === id) }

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
        // programs started from here: the one being switched to gets its turn, any other
        // (started quietly, or left behind by a later tap) is minimised as it comes
        for (const id of Object.keys(launched)) {
            const w = list.find(w => owns(tabOf(id), w))
            if (!w) continue
            delete launched[id]
            if (id === starting) { starting = ""; switchTo(id, w, launchedFrom) }
            else if (!w.minimized) tasks.requestToggleMinimized(tasks.index(w.row, 0))
        }
        // the active window is a mode's app (also when activated some other way): its tab
        if (!starting) {
            const a = list.find(w => w.active && !w.minimized)
            const t = a ? tabs.find(t => t.app && owns(t, a)) : null
            if (t) selected = t.id
        }
    }
    Connections {
        target: tasks
        function onDataChanged() { Qt.callLater(root.refresh) }
        function onRowsInserted() { Qt.callLater(root.refresh) }
        function onRowsRemoved() { Qt.callLater(root.refresh) }
        function onModelReset() { Qt.callLater(root.refresh) }
    }

    function owns(tab, w) {
        return !!tab && !!tab.app && w.app === tab.app && (!tab.title || w.title.indexOf(tab.title) >= 0)
    }
    function windowsOf(id) { return wins.filter(w => owns(tabOf(id), w)) }

    property string selected: "desktop"           // the tab with the line
    property string starting: ""                  // its app is starting; the switch waits for it
    property string launchedFrom: ""              // the tab before that start
    property var launched: ({})                   // tab id -> true: started from here, window not yet seen

    function launch(id) {
        launched[id] = true
        if (id === "present") rasterLeft.openPresentations()
        else rasterLeft.launch(tabOf(id).app)
    }

    // to the tab's window: in front and maximised; the previous mode's app minimised
    function switchTo(id, w, prev) {
        const idx = tasks.index(w.row, 0)
        tasks.requestActivate(idx)
        if (!w.maximized) tasks.requestToggleMaximized(idx)
        if (prev && prev !== id && prev !== "desktop") minimizeAll(prev)
    }
    function minimizeAll(id) {
        for (const w of windowsOf(id)) if (!w.minimized) tasks.requestToggleMinimized(tasks.index(w.row, 0))
    }

    function tap(id) {
        const prev = selected
        selected = id                             // the line jumps at once
        starting = ""
        if (id === "desktop") {
            for (const t of tabs) if (t.app) minimizeAll(t.id)
            rasterLeft.showDesktop()
            return
        }
        const w = windowsOf(id)[0]
        if (w) { switchTo(id, w, prev); return }
        starting = id
        launchedFrom = prev
        if (!launched[id]) launch(id)
    }

    // Folded: the active window's tab, or Desktop; Xournal++ quietly in the background.
    function folded() {
        refresh()
        starting = ""
        const a = wins.find(w => w.active && !w.minimized)
        const t = a ? tabs.find(t => t.app && owns(t, a)) : null
        selected = t ? t.id : "desktop"
        if (!windowsOf("notes").length && !launched.notes) launch("notes")
    }
    property bool wasTablet: false
    Connections {
        target: rasterLeft
        function onRulersChanged() {
            if (rasterLeft.tablet && !root.wasTablet) root.folded()
            root.wasTablet = rasterLeft.tablet
        }
        function onTabletTapRequested(tab) { root.tap(tab) }
    }
    Component.onCompleted: { wasTablet = rasterLeft.tablet; if (wasTablet) folded() }

    // ---- tabs, left -------------------------------------------------------------------------------
    Row {
        id: tabRow
        x: root.pad
        height: parent.height
        Repeater {
            model: root.tabs
            delegate: Item {
                id: tab
                required property var modelData
                readonly property bool on: root.selected === modelData.id
                readonly property bool waiting: on && root.starting === modelData.id
                // the whole height is the touch target
                width: word.implicitWidth + 2 * root.pad
                height: tabRow.height
                Text {
                    id: word
                    anchors.centerIn: parent
                    text: tab.modelData.label
                    color: tab.on || area.pressed || area.containsMouse ? root.ink : root.quiet
                    font.family: root.entryFont
                    font.pixelSize: 16
                }
                // selected: a solid line under the word
                Rectangle {
                    visible: tab.on && !tab.waiting
                    anchors { left: word.left; right: word.right; top: word.bottom; topMargin: 3 }
                    height: 2 * root.px          // active line: 1.5 px, rounded to 2 device px
                    color: root.ink
                }
                // starting: a fine line wandering under the word (still with reduced motion)
                Item {
                    visible: tab.waiting
                    clip: true
                    anchors { left: word.left; right: word.right; top: word.bottom; topMargin: 3 }
                    height: root.px
                    Rectangle {
                        id: runner
                        width: root.animate ? parent.width / 3 : parent.width
                        height: root.px
                        color: root.quiet
                        NumberAnimation on x {
                            running: tab.waiting && root.animate
                            from: -runner.width; to: runner.parent.width
                            duration: 900; loops: Animation.Infinite
                        }
                    }
                }
                MouseArea {
                    id: area
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: root.tap(tab.modelData.id)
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
