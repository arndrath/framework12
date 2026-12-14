// Raster Left: content of the left bar. It is frame (black); entries in Glass TTY, labels in
// IBM Plex Mono capitals. No boxes, corners 0, hints only on hover. Texts in English,
// translated with KI18n (po/).
//
//   top       the user's programs (Files, Internet, Mail, Passwords to start with), each with
//             its open windows as indented rows under it; "+" on hover opens a new window
//             (only for programs where more than one window makes sense; right click switches).
//             Add (right click on a window, or drop a .desktop file / launcher entry), remove
//             (drag it out of the bar, or right click), reorder (drag).
//   Windows   the windows of the current virtual desktop as layers (the programs at the top too
//             show only these), in stacking order, top = front; rows glide. All titles look
//             the same, the active one too; under the pointer a title takes its window's
//             colour, in the list and in the minimap at once. Minimised windows are at the
//             bottom, under one dotted line. Drag to restack, pin (on hover) to hold a layer
//             in place, x (on hover) or middle click to close.
//             A window dragged onto the bar is minimised: a line shows where it will go.
//             With the rooms (rasterrooms) "Windows" starts with the minimap of the docked
//             windows (Minimap.qml).
//   Widgets   simple functions under the windows: media (Widgets.qml).
//   Only what is there shows: no windows, no "Windows"; no widget with something to show, no
//   "Widgets". Right click on the free part of the bar: the widget menu (show / hide).
//   preview   live previews of the hovered entry float right of the bar (Preview.qml).
//
// "rasterLeft" is the C++ object (main.cpp).
import QtQuick
import QtQuick.Window
import QtQuick.Controls as QQC
import org.kde.kirigami as Kirigami
import org.kde.taskmanager as TaskManager

Rectangle {
    id: root
    color: "#000000"

    // Raster tokens
    readonly property color ink: "#f2f2f2"       // text in the frame (topink)
    readonly property color quiet: "#8a8a8a"     // topmuted
    readonly property color quieter: "#5a5a5a"
    readonly property color line: "#262626"     // topline
    readonly property int pad: 16
    // Type scale: two sizes in the bar. Entries Glass TTY 16 px (its pixel grid is 20 per em:
    // sharp at 20 device px = 16 logical px at 125 %), the label IBM Plex Mono 10 px capitals.
    // Heights and gaps are multiples of 16 logical px.
    readonly property int unit: 16
    readonly property int rowHeight: 2 * unit
    readonly property int subHeight: 20          // a program's windows: tighter, indented, they belong to it
    readonly property int groupGap: 8            // between program groups; none inside one
    readonly property int entrySize: 16
    readonly property int labelSize: 10
    readonly property string entryFont: "Glass TTY VT220"
    readonly property string labelFont: "IBM Plex Mono"
    readonly property int iconSize: 16
    readonly property real dpr: Window.window ? Window.window.devicePixelRatio : Screen.devicePixelRatio

    // Reduced motion: Kirigami's durations follow the global animation speed (0 at "Instant").
    readonly property int slideDuration: Kirigami.Units.longDuration
    readonly property bool animate: slideDuration > 1

    // Fine line on the right edge, towards the paper.
    Rectangle {
        anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
        width: 1
        color: root.line
        z: 10
    }

    // A window's title without the program's name at its end ("Downloads — Dolphin" ->
    // "Downloads"; separators — – -). If nothing is left: the program's name.
    function shortTitle(title, appName) {
        const m = /^(.*\S)\s+[\u2014\u2013-]\s+[^\u2014\u2013]*$/.exec(title || "")
        const t = m ? m[1].trim() : (title || "").trim()
        return t || appName || title || ""
    }

    // ---- windows ------------------------------------------------------------------------------

    TaskManager.TasksModel {
        id: tasks
        groupMode: TaskManager.TasksModel.GroupDisabled
        sortMode: TaskManager.TasksModel.SortManual
        filterByScreen: false
        filterByVirtualDesktop: false
        filterByActivity: false
    }

    // All windows, front first: [{row, id, app, title, appName, active, minimized, w, h,
    // desktops, allDesktops}].
    // The order is KWin's stacking order (rasterLeft.stack, from the KWin script), minimised
    // windows after the visible ones; windows it has not reported yet go to the end.
    property var wins: []
    // What the bar shows: only the windows of the current virtual desktop (and those on all
    // desktops), under "Windows" and under the programs. wins keeps them all (the order).
    readonly property var shownWins: wins.filter(w => w.allDesktops || w.desktops.indexOf(root.desktop) >= 0)
    // With the rooms (KWin script rasterrooms) the minimap shows where the windows are: the
    // programs at the top show no window rows then. Rooms off (Meta+Alt+F): they do.
    readonly property bool roomsHere: rasterLeft.rooms.enabled === true && rasterLeft.rooms.desktop === desktop
    // "Windows" lists all windows of the desktop, docked ones too (the minimap shows where)
    readonly property var layerWins: shownWins
    readonly property var rankOf: {                  // window id -> place in layerWins
        const r = {}
        layerWins.forEach((w, n) => r[w.id] = n)
        return r
    }
    property string hoveredApp: ""                   // a program at the top under the pointer: its fields light up
    property string hoveredWin: ""                   // a window under the pointer (list row or minimap): its other place lights up

    readonly property int shownCount: layerWins.filter(w => !w.minimized).length    // the minimised ones come after
    readonly property int minGap: unit               // the place of the dotted line over the minimised ones
    function rowY(rank) { return rank * rowHeight + (rank >= shownCount ? minGap : 0) }

    // Window colours (design system, "Fensterfarben", win-*; all 8.5:1 on black): each window
    // gets the next free one when it opens; when it closes, its colour is free again. Only as
    // the colour of its title and of its outline in the minimap, while the pointer is on its row
    // or its minimap field: never a fill or a stripe, not round its row or the window itself. Each virtual desktop has its own seven (a window on all
    // desktops: those of the first). More windows on a desktop than colours: the newest go
    // without (topink) until one is free.
    readonly property var windowColours: ["#c6a100", "#ee8d3b", "#f67fa4", "#be90f6", "#929dff", "#6ea5ff", "#00bb88"]
    property var colourSlots: ({})                   // desktop -> [slot -> window id ("" = free)]
    function colourOf(id) {
        for (const d in colourSlots) { const i = colourSlots[d].indexOf(id); if (i >= 0) return windowColours[i] }
        return ink
    }
    // the window is under the pointer: its row, its place in the minimap, or its program at the top
    function isLit(id, app) { return (id !== "" && id === hoveredWin) || (app !== "" && app === hoveredApp) }
    readonly property int colourDuration: animate ? 240 : 0

    function refresh() {
        const R = TaskManager.AbstractTasksModel
        const list = []
        for (let i = 0; i < tasks.count; ++i) {
            const idx = tasks.index(i, 0)
            const ids = tasks.data(idx, R.WinIdList)
            if (!ids || !ids.length) continue
            const g = tasks.data(idx, R.Geometry)
            list.push({ row: i, id: String(ids[0]), app: tasks.data(idx, R.AppId) || "",
                        title: tasks.data(idx, Qt.DisplayRole) || "", appName: tasks.data(idx, R.AppName) || "",
                        active: tasks.data(idx, R.IsActive) === true, minimized: tasks.data(idx, R.IsMinimized) === true,
                        w: g ? g.width : 16, h: g ? g.height : 10, icon: root.iconOf(tasks.data(idx, R.AppId) || ""),
                        desktops: (tasks.data(idx, R.VirtualDesktops) || []).map(d => String(d)),
                        allDesktops: tasks.data(idx, R.IsOnAllVirtualDesktops) === true })
        }
        const stack = rasterLeft.stack
        // Minimised windows keep their place in KWin's stack (minimising does not lower them),
        // but nothing of them is in front: they come after the visible ones, in stack order.
        const place = w => { const p = stack.indexOf(w.id); return (p < 0 ? 1e4 : p) + (w.minimized ? 1e5 : 0) }
        list.sort((a, b) => place(a) - place(b) || a.row - b.row)
        // colours: closed windows free theirs, new ones (in the order they opened) take the next
        const deskOf = w => w.allDesktops || !w.desktops.length ? "all" : w.desktops[0]
        const slots = {}
        for (const w of list.slice().sort((a, b) => a.row - b.row)) {
            const d = deskOf(w)
            if (!slots[d]) {
                const old = colourSlots[d] || []
                slots[d] = windowColours.map((c, i) => old[i] && list.some(o => o.id === old[i] && deskOf(o) === d) ? old[i] : "")
            }
        }
        for (const w of list.slice().sort((a, b) => a.row - b.row)) {
            const s = slots[deskOf(w)]
            if (s.indexOf(w.id) >= 0) continue
            const free = s.indexOf("")
            if (free >= 0) s[free] = w.id
        }
        if (JSON.stringify(slots) !== JSON.stringify(colourSlots)) colourSlots = slots
        const ids = {}
        for (const w of list) ids[w.row] = w.id
        idOfRow = ids
        wins = list
    }
    property var idOfRow: ({})                       // task row -> window id

    // The current virtual desktop: the bar shows only its windows (and those on all desktops).
    property TaskManager.VirtualDesktopInfo desks: TaskManager.VirtualDesktopInfo {}
    readonly property string desktop: String(desks.currentDesktop || "")
    Connections {
        target: tasks
        function onDataChanged() { Qt.callLater(root.refresh) }
        function onRowsInserted() { Qt.callLater(root.refresh) }
        function onRowsRemoved() { Qt.callLater(root.refresh) }
        function onModelReset() { Qt.callLater(root.refresh) }
        function onRowsMoved() { Qt.callLater(root.refresh) }
    }
    Connections {
        target: rasterLeft
        function onStackChanged() { root.refresh() }
    }
    Component.onCompleted: refresh()

    // a window's icon: its program's at the top if it is there (same theme, same size)
    function toolIcon(app) { const t = rasterLeft.tools.find(t => t.app === app); return t ? t.icon : "" }
    // a window's icon by name (so the theme's monochrome one, drawn as a mask like the others):
    // its program's at the top, or the one its desktop file names
    function iconOf(app) { return app ? (toolIcon(app) || rasterLeft.appIcon(app)) : "" }
    function windowsOf(app) { return shownWins.filter(w => w.app === app) }
    function activate(w) { tasks.requestActivate(tasks.index(w.row, 0)) }
    // Close as the title bar does. The script brings what the program asks then ("Save?") to the front.
    function closeWindow(w) {
        tasks.requestClose(tasks.index(w.row, 0))
        rasterLeft.roomsRequest({ op: "closing", win: w.id })
    }
    function minimizeWindow(w) { if (!w.minimized) tasks.requestToggleMinimized(tasks.index(w.row, 0)) }

    // ---- hover previews -----------------------------------------------------------------------

    // One owner at a time: the entry under the pointer. After a short rest its previews show;
    // leaving all entries hides them (and ends the streams).
    property Item previewOwner: null
    property var previewItems: []
    function hovering(entry, items) {
        if (dragging) return
        previewOwner = entry
        previewItems = items
        previewLeave.stop()
        previewRest.restart()
    }
    function leaving(entry) {
        if (previewOwner === entry) previewLeave.restart()
    }
    Timer {
        id: previewRest
        interval: 400
        onTriggered: {
            if (!root.previewOwner || !rasterLeft.open || root.dragging) return
            const p = root.previewOwner.mapToItem(root, 0, 0)
            rasterLeft.showPreview(root.previewItems.map(w => ({ id: w.id, width: w.w, height: w.h })), p.y)
        }
    }
    Timer {
        id: previewLeave
        interval: 120
        onTriggered: { root.previewOwner = null; previewRest.stop(); rasterLeft.hidePreview() }
    }
    // RASTER_LEFT_PREVIEW_TEST=n: the previews of the first n windows, without hovering.
    Timer {
        running: previewTest > 0 && rasterLeft.open
        interval: 1500
        onTriggered: rasterLeft.showPreview(root.wins.slice(0, previewTest).map(w => ({ id: w.id, width: w.w, height: w.h })), root.rowHeight)
    }
    function noPreview() { previewOwner = null; previewRest.stop(); previewLeave.stop(); rasterLeft.hidePreview() }

    // ---- pieces -------------------------------------------------------------------------------

    property bool dragging: toolDrag.active || layerDrag.wid !== "" || minimap.dragging

    component Label: Text {
        color: root.quiet
        font.family: root.labelFont
        font.pixelSize: root.labelSize
        font.letterSpacing: 0.5
        font.capitalization: Font.AllUppercase
    }

    // One entry: optional icon, a word in Glass TTY, a hint that fades in on hover, and on the
    // right reserved places for "+", the pin and the x, so nothing moves when they appear.
    component Entry: Item {
        id: entry
        property alias text: word.text
        property var icon: ""
        property bool windowRow: false           // a window (the layers): calm, coloured under the pointer
        property color colour: root.ink          // the window's colour
        property bool lit: false                 // its place elsewhere (minimap) is under the pointer
        property string hint: ""
        property int indent: 0
        property bool minimized: false
        property bool bright: false
        property bool plus: false                // "+" on hover (programs at the top)
        property bool pinnable: false            // pin on hover (layers)
        property bool pinned: false
        property bool closable: false            // x on hover (windows)
        readonly property bool hovered: mouse.containsMouse
        readonly property color inkHere: root.ink
        readonly property color quietHere: root.quiet
        // the row or one of its buttons (they take the hover from the row's own mouse area)
        readonly property bool rowHovered: mouse.containsMouse || plusMouse.containsMouse || pinMouse.containsMouse || closeMouse.containsMouse
        property alias mouseArea: mouse
        signal clicked(int button)
        signal plusClicked()
        signal pinClicked()
        signal closeClicked()
        width: parent ? parent.width : 0
        height: root.rowHeight

        // a program's minimised window: dots before it
        Column {
            visible: entry.minimized && !entry.windowRow
            x: entry.indent
            spacing: 2
            anchors.verticalCenter: parent.verticalCenter
            Repeater {
                model: Math.floor(entry.height / 4)
                Rectangle { width: 2; height: 2; color: entry.quietHere }
            }
        }
        Kirigami.Icon {
            id: glyph
            visible: !!entry.icon && entry.icon !== ""
            anchors { left: parent.left; leftMargin: root.pad + entry.indent; verticalCenter: parent.verticalCenter }
            width: visible ? root.iconSize : 0; height: root.iconSize
            source: entry.icon
            // YAMIS is monochrome (ColorScheme-Text). Outside Plasma's own theme it would take the
            // paper scheme's dark text colour, so it is coloured like the word next to it.
            isMask: true
            color: entry.windowRow ? root.quiet : word.color
        }
        Text {
            id: word
            anchors { left: glyph.right; leftMargin: glyph.visible ? root.unit : 0
                      right: hintText.left; rightMargin: root.unit; verticalCenter: parent.verticalCenter }
            color: entry.windowRow ? (entry.rowHovered || entry.lit ? entry.colour : root.quiet)
                                   : entry.rowHovered || entry.bright ? root.ink : root.quiet
            Behavior on color { enabled: entry.windowRow; ColorAnimation { duration: root.colourDuration } }
            font.family: root.entryFont
            font.pixelSize: root.entrySize
            elide: Text.ElideMiddle          // long names: shortened in the middle, the end stays
        }
        Label {
            id: hintText
            anchors { right: side.left; rightMargin: 4; verticalCenter: parent.verticalCenter }
            text: entry.hint
            width: entry.hovered && text ? implicitWidth : 0
            opacity: entry.hovered ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Kirigami.Units.shortDuration } }
        }
        // reserved place on the right: "+" or the pin
        Item {
            id: side
            anchors { right: cross.left; rightMargin: entry.closable && width ? root.unit / 2 : 0; verticalCenter: parent.verticalCenter }
            width: entry.plus || entry.pinnable ? root.unit : 0
            height: root.unit
            // "+": the icon theme's list-add (YAMIS), 16 px like the program icons, coloured like
            // them: topmuted, topink on the + itself.
            Kirigami.Icon {
                visible: entry.plus
                anchors.centerIn: parent
                width: root.iconSize; height: root.iconSize
                source: "list-add"
                isMask: true
                color: plusMouse.containsMouse ? entry.inkHere : entry.quietHere
                opacity: entry.rowHovered ? 1 : 0
            }
            // Pin. Not pinned: only while the row is hovered, topquiet; on the pin itself topink.
            // Pinned: filled, topink, always there. After a click the new state shows at once and
            // stays until the pointer leaves the pin (KWin's answer comes a moment later); no
            // outline that would show the old state.
            // Drawn from whole device pixels (sharp at 125 %): a push pin on a 17 px grid, needle
            // on the middle column. Filled = the whole mask; outline = its pixels at an edge.
            Item {
                id: pinShape
                visible: entry.pinnable
                anchors.centerIn: parent
                readonly property real px: 1 / root.dpr
                width: 17 * px; height: 17 * px
                property var clicked: undefined          // the state just chosen, until the pointer leaves
                readonly property bool on: clicked !== undefined ? clicked : entry.pinned
                opacity: on || entry.rowHovered ? 1 : 0
                readonly property color ink: on || pinMouse.containsMouse ? entry.inkHere
                                                   : root.quieter
                // rows: [first, last] column of the mask
                readonly property var mask: [[5, 11], [5, 11], [6, 10], [6, 10], [6, 10], [6, 10], [6, 10],
                                             [5, 11], [4, 12], [3, 13], [3, 13], [8, 8], [8, 8], [8, 8], [8, 8], [8, 8]]
                function inMask(r, c) { return r >= 0 && r < mask.length && c >= mask[r][0] && c <= mask[r][1] }
                // runs of pixels to draw: [row, first, last]
                readonly property var runs: {
                    const out = []
                    for (let r = 0; r < mask.length; ++r) {
                        let start = -1
                        for (let c = mask[r][0]; c <= mask[r][1] + 1; ++c) {
                            const edge = c <= mask[r][1] && (on || !inMask(r - 1, c) || !inMask(r + 1, c) || !inMask(r, c - 1) || !inMask(r, c + 1))
                            if (edge && start < 0) start = c
                            if (!edge && start >= 0) { out.push([r, start, c - 1]); start = -1 }
                        }
                    }
                    return out
                }
                Repeater {
                    model: pinShape.runs
                    Rectangle {
                        required property var modelData
                        x: modelData[1] * pinShape.px; y: (modelData[0] + 1) * pinShape.px
                        width: (modelData[2] - modelData[1] + 1) * pinShape.px; height: pinShape.px
                        color: pinShape.ink
                        antialiasing: false
                    }
                }
            }
        }
        // x: close. Its place is kept free.
        Item {
            id: cross
            anchors { right: parent.right; rightMargin: root.pad; verticalCenter: parent.verticalCenter }
            width: entry.closable ? root.unit : 0; height: root.unit
            Cross { visible: entry.closable && entry.rowHovered; hot: closeMouse.containsMouse }
        }
        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
            onClicked: e => entry.clicked(e.button)
        }
        // above the entry's own mouse area, so "+" and the pin take their clicks
        MouseArea {
            id: plusMouse
            enabled: entry.plus
            anchors.fill: side
            hoverEnabled: true
            onClicked: entry.plusClicked()
        }
        MouseArea {
            id: pinMouse
            enabled: entry.pinnable
            anchors.fill: side
            hoverEnabled: true
            onClicked: { pinShape.clicked = !pinShape.on; entry.pinClicked() }
            onExited: pinShape.clicked = undefined
        }
        MouseArea {
            id: closeMouse
            enabled: entry.closable
            anchors.fill: cross
            hoverEnabled: true
            onClicked: entry.closeClicked()
        }
    }

    // Context menu: floats like a tooltip (allowed), black, a fine line around it, no corners.
    QQC.Popup {
        id: menu
        property var actions: []                 // [{text, run}]
        padding: 1
        background: Rectangle { color: "#000000"; border.color: root.line; border.width: 1 }
        contentItem: Column {
            Repeater {
                model: menu.actions
                delegate: Item {
                    required property var modelData
                    width: Math.max(180, label.implicitWidth + 2 * root.pad)
                    height: root.rowHeight
                    Text {
                        id: label
                        x: root.pad
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData.text
                        color: area.containsMouse ? root.ink : root.quiet
                        font.family: root.entryFont
                        font.pixelSize: root.entrySize
                    }
                    MouseArea {
                        id: area
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: { menu.close(); modelData.run() }
                    }
                }
            }
        }
        function openAt(item, actions) {
            if (!actions.length) return
            root.noPreview()
            menu.actions = actions
            const p = item.mapToItem(root, item.mouseArea.mouseX, item.mouseArea.mouseY)
            menu.x = Math.min(p.x, root.width - 182)
            menu.y = Math.min(p.y, root.height - actions.length * root.rowHeight - 2)
            menu.open()
        }
    }

    // ---- content ------------------------------------------------------------------------------

    Flickable {
        id: flick
        anchors { fill: parent; topMargin: root.pad; bottomMargin: footer.height }
        contentHeight: column.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: !root.dragging

        Column {
            id: column
            width: flick.width
            spacing: 0

            // 1. Programs at the top, without a label (like the top entries in Claude's sidebar)
            Item {
              id: toolBox
              width: parent.width
              height: toolColumn.height
              Column {
                id: toolColumn
                width: parent.width
                spacing: root.groupGap

                Repeater {
                    id: toolRepeater
                    model: rasterLeft.tools
                    delegate: Column {
                        id: tool
                        required property var modelData
                        required property int index
                        readonly property var own: root.windowsOf(modelData.app)
                        width: toolColumn.width
                        opacity: toolDrag.app === modelData.app && toolDrag.active ? (toolDrag.outside ? 0.25 : 0.5) : 1

                        Entry {
                            id: head
                            text: tool.modelData.label
                            icon: tool.modelData.icon || ""
                            plus: tool.modelData.plus === true
                            bright: tool.own.some(w => w.active)
                            onHoveredChanged: {
                                if (hovered) { root.hovering(head, tool.own); root.hoveredApp = tool.modelData.app }
                                else { root.leaving(head); if (root.hoveredApp === tool.modelData.app) root.hoveredApp = "" }
                            }
                            onPlusClicked: rasterLeft.launchNew(tool.modelData.app)
                            onClicked: button => {
                                if (button === Qt.RightButton) {
                                    const app = tool.modelData.app
                                    menu.openAt(head, [
                                        tool.modelData.plus ? { text: i18n("Hide + for new windows"), run: () => rasterLeft.setToolPlus(app, false) }
                                                            : { text: i18n("Show + for new windows"), run: () => rasterLeft.setToolPlus(app, true) },
                                        { text: i18n("Remove from sidebar"), run: () => rasterLeft.removeTool(app) }])
                                } else if (button === Qt.LeftButton && !toolDrag.moved) {
                                    if (tool.own.length) root.activate(tool.own[0])   // the one in front
                                    else rasterLeft.launch(tool.modelData.app)
                                }
                            }
                            // drag: reorder within the top, or out of the bar to remove
                            Connections {
                                target: head.mouseArea
                                function onPressed(e) { if (e.button === Qt.LeftButton) toolDrag.press(tool, head.mouseArea, e) }
                                function onPositionChanged(e) { if (head.mouseArea.pressed) toolDrag.move(head.mouseArea, e) }
                                function onReleased(e) { if (e.button === Qt.LeftButton) toolDrag.release() }
                                function onCanceled() { toolDrag.cancel() }
                            }
                        }
                        // its windows, indented (not with the rooms: the minimap shows them)
                        Repeater {
                            model: root.roomsHere ? [] : tool.own
                            delegate: Entry {
                                id: sub
                                required property var modelData
                                height: root.subHeight
                                indent: root.iconSize + 2 * root.unit    // one step further in than the head's text
                                text: root.shortTitle(modelData.title, modelData.appName)
                                bright: modelData.active
                                minimized: modelData.minimized
                                closable: true
                                onHoveredChanged: hovered ? root.hovering(sub, [modelData]) : root.leaving(sub)
                                onCloseClicked: root.closeWindow(modelData)
                                onClicked: button => {
                                    const idx = tasks.index(modelData.row, 0)
                                    if (button === Qt.MiddleButton) root.closeWindow(modelData)
                                    else if (button === Qt.LeftButton) tasks.requestActivate(idx)
                                }
                            }
                        }
                    }
                }

              }
                // A program dropped here from KRunner, the application menu or Dolphin (.desktop)
                DropArea {
                    id: dropper
                    anchors.fill: parent
                    property int at: -1
                    onPositionChanged: drag => at = toolDrag.indexAt(drag.y)
                    onEntered: drag => { at = toolDrag.indexAt(drag.y); drag.accept(Qt.CopyAction) }
                    onExited: at = -1
                    onDropped: drop => {
                        const candidates = (drop.urls || []).map(u => String(u))
                        if (drop.hasText) candidates.push(drop.text)
                        for (const c of candidates) if (rasterLeft.addTool(c, at)) break
                        at = -1
                        drop.accept(Qt.CopyAction)
                    }
                }
            }

            Item { width: 1; height: root.pad }

            // 2. Windows: with the rooms the minimap of the docked windows (Minimap.qml), then,
            //    after a fine line, all windows as layers. Rooms off: only the layers.
            Label { visible: minimap.shown || root.layerWins.length > 0; x: root.pad; height: root.rowHeight; verticalAlignment: Text.AlignVCenter; text: i18n("Windows") }
            Minimap { id: minimap; bar: root }
            Item {
                visible: minimap.shown && root.layerWins.length > 0
                width: parent.width; height: root.unit
                Rectangle {
                    x: root.pad; width: parent.width - 2 * root.pad; height: 1 / root.dpr
                    anchors.verticalCenter: parent.verticalCenter
                    color: root.line
                }
            }
            Item {
                id: layers
                visible: root.layerWins.length > 0
                width: parent.width
                readonly property int minimizedCount: root.layerWins.length - root.shownCount
                height: root.layerWins.length * root.rowHeight + (minimizedCount > 0 ? root.minGap : 0)

                // one dotted line over the minimised windows
                Row {
                    visible: layers.minimizedCount > 0
                    x: root.pad
                    y: root.shownCount * root.rowHeight + Math.round(root.minGap / 2)
                    spacing: 4 / root.dpr
                    Repeater {
                        model: layers.minimizedCount > 0 ? Math.ceil((layers.width - 2 * root.pad) * root.dpr / 6) : 0
                        Rectangle { width: 2 / root.dpr; height: width; color: root.line }
                    }
                }

                Repeater {
                    model: tasks
                    delegate: Item {
                        id: layer
                        required property var model
                        required property int index
                        // from the list read anew at every change: a row made for a new window
                        // before it had its id would otherwise keep none and stay hidden
                        readonly property string wid: root.idOfRow[index] || ""
                        readonly property int rank: root.rankOf[wid] !== undefined ? root.rankOf[wid] : -1
                        readonly property bool isActive: model.IsActive === true
                        readonly property string app: model.AppId || ""
                        readonly property bool pinned: rasterLeft.pins.indexOf(wid) >= 0
                        readonly property bool held: layerDrag.wid === wid
                        // where it is shown: its place, or shifted to make room for a dragged layer
                        readonly property int shown: {
                            if (layerDrag.wid === "" || held) return rank
                            let r = rank
                            if (r > layerDrag.from) r -= 1
                            if (r >= layerDrag.to) r += 1
                            return r
                        }
                        visible: rank >= 0
                        // dragged onto the bar: about to be minimised
                        opacity: rasterLeft.minimizeTarget === wid ? 0.5 : 1
                        width: layers.width
                        height: root.rowHeight
                        z: held ? 2 : 1
                        y: held ? layerDrag.y : root.rowY(shown)
                        Behavior on y {
                            enabled: root.animate && !layer.held
                            NumberAnimation { duration: root.slideDuration; easing.type: Easing.OutCubic }
                        }

                        Entry {
                            id: row
                            text: root.shortTitle(layer.model.display, layer.model.AppName)
                            icon: root.iconOf(layer.model.AppId || "")
                            windowRow: true
                            colour: root.colourOf(layer.wid)
                            lit: root.isLit(layer.wid, layer.app)
                            minimized: layer.model.IsMinimized === true
                            closable: true
                            pinnable: true
                            pinned: layer.pinned
                            onHoveredChanged: {
                                const w = root.layerWins[layer.rank]
                                if (hovered && w) root.hovering(row, [w]); else if (!hovered) root.leaving(row)
                            }
                            onRowHoveredChanged: {
                                if (rowHovered) root.hoveredWin = layer.wid
                                else if (root.hoveredWin === layer.wid) root.hoveredWin = ""
                            }
                            onCloseClicked: { const w = root.layerWins[layer.rank]; if (w) root.closeWindow(w) }
                            onPinClicked: rasterLeft.setPinned(layer.wid, !layer.pinned)
                            onClicked: button => {
                                if (layerDrag.moved) return
                                const idx = tasks.index(layer.index, 0)
                                if (button === Qt.MiddleButton) row.closeClicked()
                                else if (button === Qt.RightButton) {
                                    const app = layer.model.AppId || ""
                                    if (app && !rasterLeft.hasTool(app))
                                        menu.openAt(row, [{ text: i18n("Add to sidebar"), run: () => rasterLeft.addTool(app, -1) }])
                                }
                                else if (layer.isActive && !layer.model.IsMinimized) tasks.requestToggleMinimized(idx)
                                else tasks.requestActivate(idx)
                            }
                            Connections {
                                target: row.mouseArea
                                function onPressed(e) { if (e.button === Qt.LeftButton && !layer.pinned) layerDrag.press(layer, row.mouseArea, e) }
                                function onPositionChanged(e) { if (row.mouseArea.pressed) layerDrag.move(row.mouseArea, e) }
                                function onReleased(e) { if (e.button === Qt.LeftButton) layerDrag.release() }
                                function onCanceled() { layerDrag.cancel() }
                            }
                        }
                    }
                }

                // A window dragged onto the bar (KWin moves it, the script reports it): a solid
                // line where it will go when it is released, after the last visible window,
                // in front of the minimised ones. No card, no box.
                Rectangle {
                    readonly property string target: rasterLeft.minimizeTarget
                    // the dragged window is still in the list (visible): after all visible rows
                    readonly property int at: target === "" ? -1 : root.shownCount
                    visible: at >= 0
                    x: root.pad; width: layers.width - 2 * root.pad; height: 1
                    y: Math.max(0, at) * root.rowHeight + (layers.minimizedCount > 0 ? Math.round(root.minGap / 2) : 0)
                    z: 3
                    color: root.ink
                }
            }

            Item { visible: minimap.shown || root.layerWins.length > 0; width: 1; height: root.pad }

            // 3. Widgets (Widgets.qml), only those with something to show
            Widgets { id: widgetSection; bar: root }
        }

        // Right click on the free part of the bar: show or hide widgets (their label may be
        // gone when none has anything to show).
        MouseArea {
            id: freeArea
            property alias mouseArea: freeArea
            y: column.height
            width: flick.width
            height: Math.max(0, flick.height - column.height)
            acceptedButtons: Qt.RightButton
            onClicked: widgetSection.menuFor(freeArea)
        }
    }

    // ---- dragging -----------------------------------------------------------------------------

    // Layers: press and move vertically. The others make room; on release the new order goes to
    // KWin. Dragged to the very top, the window becomes active; elsewhere the focus stays.
    QtObject {
        id: layerDrag
        property string wid: ""                 // the dragged window
        property Item item: null
        property int from: -1
        property int to: -1
        property real y: 0
        property real pressY: 0
        property real startY: 0
        property bool moved: false
        function press(layer, mouse, e) {
            item = layer; moved = false
            pressY = mouse.mapToItem(layers, e.x, e.y).y
            startY = layer.y
        }
        function move(mouse, e) {
            if (!item) return
            const py = mouse.mapToItem(layers, e.x, e.y).y
            if (!moved && Math.abs(py - pressY) < 6) return
            if (!moved) { moved = true; root.noPreview(); from = item.rank; wid = item.wid }
            // within its part of the list: the shown windows, or the minimised ones under the line
            const below = from >= root.shownCount
            const first = below ? root.shownCount : 0, last = below ? root.layerWins.length - 1 : root.shownCount - 1
            y = Math.max(root.rowY(first), Math.min(root.rowY(last), startY + py - pressY))
            to = first + Math.round((y - root.rowY(first)) / root.rowHeight)
        }
        function release() {
            if (moved && wid !== "") {
                const target = wid
                // this desktop's windows in their new order, then the others as they are
                const order = root.layerWins.map(w => w.id).filter(w => w !== target)
                order.splice(to, 0, target)
                for (const w of root.wins) if (order.indexOf(w.id) < 0) order.push(w.id)
                const top = to === 0
                wid = ""                                // back to its place; it glides from here
                if (to !== from) rasterLeft.requestOrder(order, top ? target : "")
            }
            item = null
            Qt.callLater(() => layerDrag.moved = false)
        }
        function cancel() { wid = ""; item = null; moved = false }
    }

    // Programs at the top: drag to reorder (a line shows where it goes), or out of the bar to
    // remove it. The pointer stays with the bar while the button is held, also outside it.
    QtObject {
        id: toolDrag
        property string app: ""
        property Item mouseArea: null
        property real pressY: 0
        property bool active: false
        property bool moved: false
        property bool outside: false
        property int at: -1
        function indexAt(y) {               // y in toolColumn
            for (let i = 0; i < toolRepeater.count; ++i) {
                const t = toolRepeater.itemAt(i)
                if (t && y < t.y + root.rowHeight / 2) return i
            }
            return toolRepeater.count
        }
        function press(tool, mouse, e) {
            app = tool.modelData.app; mouseArea = mouse; moved = false; outside = false
            pressY = mouse.mapToItem(toolColumn, e.x, e.y).y
        }
        function move(mouse, e) {
            if (app === "") return
            const p = mouse.mapToItem(root, e.x, e.y)
            const py = mouse.mapToItem(toolColumn, e.x, e.y).y
            if (!moved && Math.abs(py - pressY) < 6 && p.x >= 0 && p.x <= root.width) return
            if (!moved) { moved = true; active = true; root.noPreview() }
            outside = p.x < 0 || p.x > root.width
            at = outside ? -1 : indexAt(py)
        }
        function release() {
            if (active) {
                const own = rasterLeft.tools.findIndex(t => t.app === app)
                if (outside) rasterLeft.removeTool(app)
                else if (at >= 0 && own >= 0) rasterLeft.moveTool(app, at > own ? at - 1 : at)
            }
            app = ""; active = false; outside = false; at = -1
            Qt.callLater(() => toolDrag.moved = false)
        }
        function cancel() { app = ""; active = false; moved = false; outside = false; at = -1 }
    }

    // Where a program goes: a solid line between the entries (drag within the top or drop).
    Rectangle {
        readonly property int at: toolDrag.active ? toolDrag.at : dropper.at
        visible: at >= 0
        x: root.pad; width: root.width - 2 * root.pad; height: 1
        color: root.ink
        y: {
            if (at < 0) return 0
            const t = toolRepeater.itemAt(Math.min(at, toolRepeater.count - 1))
            const ty = !t ? 0 : at < toolRepeater.count ? t.y : t.y + t.height
            return toolColumn.mapToItem(root, 0, ty).y
        }
    }
    // Dragged out of the bar: what will happen, shown where the pointer left it.
    Label {
        visible: toolDrag.outside
        x: root.pad
        y: toolColumn.mapToItem(root, 0, toolColumn.height).y
        text: i18n("Release to remove")
        color: root.ink
    }

    function openMenu(item, actions) { menu.openAt(item, actions) }

    // Hint at the bottom, only while the pointer is over the bar.
    HoverHandler { id: barHover }
    Item {
        id: footer
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: root.rowHeight
        Label {
            x: root.pad
            anchors.verticalCenter: parent.verticalCenter
            text: i18n("Meta+Backspace · top left corner")
            opacity: barHover.hovered && rasterLeft.minimizeTarget === "" ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Kirigami.Units.shortDuration } }
        }
        Label {
            x: root.pad
            anchors.verticalCenter: parent.verticalCenter
            visible: rasterLeft.minimizeTarget !== ""
            text: i18n("Release to minimize")
            color: root.ink
        }
    }

    // The bar closes: no previews, no drags.
    Connections {
        target: rasterLeft
        function onOpenChanged() { if (!rasterLeft.open) { root.noPreview(); layerDrag.cancel(); toolDrag.cancel() } }
    }
}
