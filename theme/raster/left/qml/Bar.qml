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
//             show only these), in stacking order, top = front. The active one rises to
//             the top, rows glide. Drag to restack, pin (on hover) to hold a layer in place.
//             A window dragged onto the bar is minimised: a line shows where it will go.
//             Groups (Groups.qml): a row with the group's name where its window in front is,
//             its windows indented under it. Click shows the group, again goes back.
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
    // desktops), under "Windows" and under the programs. wins keeps them all (groups, order).
    readonly property var shownWins: wins.filter(w => w.allDesktops || w.desktops.indexOf(groups.desktop) >= 0)
    readonly property var rankOf: {                  // window id -> place in shownWins
        const r = {}
        shownWins.forEach((w, n) => r[w.id] = n)
        return r
    }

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
                        w: g ? g.width : 16, h: g ? g.height : 10,
                        desktops: (tasks.data(idx, R.VirtualDesktops) || []).map(d => String(d)),
                        allDesktops: tasks.data(idx, R.IsOnAllVirtualDesktops) === true })
        }
        const stack = rasterLeft.stack
        // Minimised windows keep their place in KWin's stack (minimising does not lower them),
        // but nothing of them is in front: they come after the visible ones, in stack order.
        const place = w => { const p = stack.indexOf(w.id); return (p < 0 ? 1e4 : p) + (w.minimized ? 1e5 : 0) }
        list.sort((a, b) => place(a) - place(b) || a.row - b.row)
        wins = list
        groups.update()
    }

    // ---- groups (Groups.qml) ------------------------------------------------------------------

    Groups { id: groups; bar: root }

    // The rows under "Windows", top to bottom: a window alone where it is in the stack; a group
    // where its window in front is, with all its windows under it (front first, minimised last),
    // indented and tighter like a program's windows. [{group, win, y, h, indent, top}]; top: a
    // row that is not inside a group. byWin / byGroup: id -> row. visibleEnd: where the first
    // row of the minimised part starts (a group goes there when all its windows are minimised).
    readonly property var layout: {
        const rows = [], byWin = {}, byGroup = {}
        const of = groups.groupOf
        let y = 0, visibleEnd = -1
        const add = r => { r.y = y; y += r.h; rows.push(r); return r }
        for (const w of shownWins) {
            const gid = of[w.id]
            if (!gid) {
                if (visibleEnd < 0 && w.minimized) visibleEnd = y
                byWin[w.id] = add({ group: "", win: w.id, h: root.rowHeight, indent: 0, top: true })
                continue
            }
            if (byGroup[gid]) continue
            const own = shownWins.filter(o => of[o.id] === gid)
            if (visibleEnd < 0 && own.every(o => o.minimized)) visibleEnd = y
            byGroup[gid] = add({ group: gid, win: "", h: root.rowHeight, indent: 0, top: true })
            for (const o of own) byWin[o.id] = add({ group: gid, win: o.id, h: root.subHeight, indent: root.unit, top: false })
        }
        return { rows: rows, byWin: byWin, byGroup: byGroup, height: y, visibleEnd: visibleEnd < 0 ? y : visibleEnd }
    }

    // Renaming a group, in its row. Only then the bar takes the keyboard (rasterLeft.setTyping);
    // Enter keeps the name, Escape the old one, and both give the focus back to the window that
    // had it. A click elsewhere keeps the name; the window clicked has the focus then.
    property string renaming: ""
    property string focusBack: ""
    function startRename(gid) {
        if (!groups.find(gid)) return
        const a = wins.find(w => w.active)
        focusBack = a ? a.id : ""
        renaming = gid
        rasterLeft.setTyping(true)
    }
    function endRename(keep, text, giveBack) {
        if (renaming === "") return
        const gid = renaming
        renaming = ""
        if (keep) groups.rename(gid, text)
        rasterLeft.setTyping(false)
        const w = giveBack ? groups.win(focusBack) : null
        if (w) activate(w)
        focusBack = ""
    }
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

    function windowsOf(app) { return shownWins.filter(w => w.app === app) }
    function activate(w) { tasks.requestActivate(tasks.index(w.row, 0)) }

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

    property bool dragging: toolDrag.active || layerDrag.wid !== ""

    component Label: Text {
        color: root.quiet
        font.family: root.labelFont
        font.pixelSize: root.labelSize
        font.letterSpacing: 0.5
        font.capitalization: Font.AllUppercase
    }

    // One entry: optional icon, a word in Glass TTY, a hint that fades in on hover, and on the
    // right a reserved place for "+" or the pin, so nothing moves when they appear.
    component Entry: Item {
        id: entry
        property alias text: word.text
        property string icon: ""
        property string hint: ""
        property int indent: 0
        property bool minimized: false
        property bool bright: false
        property bool plus: false                // "+" on hover (programs at the top)
        property bool pinnable: false            // pin on hover (layers)
        property bool pinned: false
        readonly property bool hovered: mouse.containsMouse
        readonly property color inkHere: root.ink
        readonly property color quietHere: root.quiet
        // the row or one of its buttons (they take the hover from the row's own mouse area)
        readonly property bool rowHovered: mouse.containsMouse || plusMouse.containsMouse || pinMouse.containsMouse
        property alias mouseArea: mouse
        signal clicked(int button)
        signal plusClicked()
        signal pinClicked()
        width: parent ? parent.width : 0
        height: root.rowHeight

        // dotted = there but not visible (minimised)
        Column {
            visible: entry.minimized
            x: entry.indent; spacing: 2
            anchors.verticalCenter: parent.verticalCenter
            Repeater {
                model: Math.floor(entry.height / 4)
                Rectangle { width: 2; height: 2; color: entry.quietHere }
            }
        }
        Kirigami.Icon {
            id: glyph
            visible: entry.icon !== ""
            anchors { left: parent.left; leftMargin: root.pad + entry.indent; verticalCenter: parent.verticalCenter }
            width: visible ? root.iconSize : 0; height: root.iconSize
            source: entry.icon
            // YAMIS is monochrome (ColorScheme-Text). Outside Plasma's own theme it would take the
            // paper scheme's dark text colour, so it is coloured like the word next to it.
            isMask: true
            color: word.color
        }
        Text {
            id: word
            anchors { left: glyph.right; leftMargin: glyph.visible ? root.unit : 0
                      right: hintText.left; rightMargin: root.unit; verticalCenter: parent.verticalCenter }
            color: entry.hovered || entry.bright ? root.ink : root.quiet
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
            anchors { right: parent.right; rightMargin: root.pad; verticalCenter: parent.verticalCenter }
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
                            onHoveredChanged: hovered ? root.hovering(head, tool.own) : root.leaving(head)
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
                        // its windows, indented
                        Repeater {
                            model: tool.own
                            delegate: Entry {
                                id: sub
                                required property var modelData
                                height: root.subHeight
                                indent: root.iconSize + 2 * root.unit    // one step further in than the head's text
                                text: root.shortTitle(modelData.title, modelData.appName)
                                bright: modelData.active
                                minimized: modelData.minimized
                                onHoveredChanged: hovered ? root.hovering(sub, [modelData]) : root.leaving(sub)
                                onClicked: button => {
                                    const idx = tasks.index(modelData.row, 0)
                                    if (button === Qt.MiddleButton) tasks.requestClose(idx)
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

            // 2. Windows, as layers (only if there are any)
            Label { visible: root.shownWins.length > 0; x: root.pad; height: root.rowHeight; verticalAlignment: Text.AlignVCenter; text: i18n("Windows") }
            Item {
                id: layers
                visible: root.shownWins.length > 0
                width: parent.width
                height: root.layout.height

                // Groups: a row with the name; click shows the group (again: back to before),
                // right click renames or dissolves it. Shown here: a solid line where a
                // minimised window has its dotted one, and the name bright.
                Repeater {
                    model: groups.list
                    delegate: Item {
                        id: groupRow
                        required property var modelData
                        readonly property string gid: modelData.id
                        readonly property var place: root.layout.byGroup[gid] || null
                        readonly property bool isShown: groups.shown === gid
                        readonly property bool target: layerDrag.group === gid
                        readonly property bool editing: root.renaming === gid
                        visible: place !== null
                        width: layers.width
                        height: root.rowHeight
                        y: place ? layerDrag.shownY(place) : 0
                        z: 1
                        Behavior on y {
                            enabled: root.animate
                            NumberAnimation { duration: root.slideDuration; easing.type: Easing.OutCubic }
                        }
                        Entry {
                            id: head
                            text: groupRow.editing ? "" : groupRow.modelData.name
                            bright: groupRow.isShown || groupRow.target
                            onHoveredChanged: hovered ? root.hovering(head, groups.members(groupRow.modelData)) : root.leaving(head)
                            onClicked: button => {
                                if (groupRow.editing) return
                                if (button === Qt.RightButton) {
                                    const gid = groupRow.gid
                                    menu.openAt(head, [{ text: i18n("Rename"), run: () => root.startRename(gid) },
                                                       { text: i18n("Dissolve group"), run: () => groups.dissolve(gid) }])
                                } else if (button === Qt.LeftButton) groups.show(groupRow.gid)
                            }
                        }
                        // shown: solid, like the dotted line of a minimised window
                        Rectangle {
                            visible: groupRow.isShown
                            x: 0; width: 2
                            height: Math.floor(groupRow.height / 4) * 4 - 2
                            anchors.verticalCenter: parent.verticalCenter
                            color: root.ink
                        }
                        TextInput {
                            id: nameInput
                            visible: groupRow.editing
                            x: root.pad
                            width: groupRow.width - 2 * root.pad
                            anchors.verticalCenter: parent.verticalCenter
                            color: root.ink
                            selectionColor: root.quiet
                            selectedTextColor: "#000000"
                            font.family: root.entryFont
                            font.pixelSize: root.entrySize
                            clip: true
                            onVisibleChanged: if (visible) { text = groupRow.modelData.name; selectAll(); forceActiveFocus() }
                            Keys.onReturnPressed: root.endRename(true, text, true)
                            Keys.onEnterPressed: root.endRename(true, text, true)
                            Keys.onEscapePressed: root.endRename(false, "", true)
                            onActiveFocusChanged: if (!activeFocus && groupRow.editing) root.endRename(true, text, false)
                            // a fine line under the name while it is edited, no box
                            Rectangle {
                                anchors { left: parent.left; right: parent.right; top: parent.bottom; topMargin: 2 }
                                height: 1 / root.dpr
                                color: root.quiet
                            }
                        }
                    }
                }

                Repeater {
                    model: tasks
                    delegate: Item {
                        id: layer
                        required property var model
                        required property int index
                        readonly property string wid: model.WinIdList && model.WinIdList.length ? String(model.WinIdList[0]) : ""
                        readonly property int rank: root.rankOf[wid] !== undefined ? root.rankOf[wid] : -1
                        readonly property bool isActive: model.IsActive === true
                        readonly property bool pinned: rasterLeft.pins.indexOf(wid) >= 0
                        readonly property bool held: layerDrag.wid === wid
                        readonly property var place: root.layout.byWin[wid] || null
                        visible: rank >= 0 && place !== null
                        // dragged onto the bar: about to be minimised
                        opacity: rasterLeft.minimizeTarget === wid ? 0.5 : 1
                        width: layers.width
                        height: place ? place.h : root.rowHeight
                        z: held ? 2 : 1
                        // its place, or shifted to make room for a dragged layer
                        y: held ? layerDrag.y : place ? layerDrag.shownY(place) : 0
                        Behavior on y {
                            enabled: root.animate && !layer.held
                            NumberAnimation { duration: root.slideDuration; easing.type: Easing.OutCubic }
                        }

                        onIsActiveChanged: {
                            if (isActive) root.activeLayer = layer
                            else Qt.callLater(() => { if (root.activeLayer === layer && !layer.isActive) root.activeLayer = null })
                        }
                        Component.onCompleted: if (isActive) root.activeLayer = layer
                        Component.onDestruction: if (root.activeLayer === layer) root.activeLayer = null

                        Entry {
                            id: row
                            height: layer.height
                            indent: layer.place ? layer.place.indent : 0
                            text: root.shortTitle(layer.model.display, layer.model.AppName)
                            bright: layer.isActive
                            minimized: layer.model.IsMinimized === true
                            pinnable: true
                            pinned: layer.pinned
                            onHoveredChanged: {
                                const w = root.shownWins[layer.rank]
                                if (hovered && w) root.hovering(row, [w]); else if (!hovered) root.leaving(row)
                            }
                            onPinClicked: rasterLeft.setPinned(layer.wid, !layer.pinned)
                            onClicked: button => {
                                if (layerDrag.moved) return
                                const idx = tasks.index(layer.index, 0)
                                if (button === Qt.MiddleButton) tasks.requestClose(idx)
                                else if (button === Qt.RightButton) {
                                    const app = layer.model.AppId || ""
                                    const wid = layer.wid
                                    const own = groups.groupOf[wid] || ""
                                    const others = groups.list.filter(g => g.id !== own)
                                    const acts = []
                                    if (app && !rasterLeft.hasTool(app))
                                        acts.push({ text: i18n("Add to sidebar"), run: () => rasterLeft.addTool(app, -1) })
                                    acts.push({ text: i18n("New group"), run: () => groups.newGroup(wid) })
                                    if (others.length)
                                        acts.push({ text: i18n("Add to group ▸"), run: () => Qt.callLater(() => menu.openAt(row,
                                            others.map(g => ({ text: g.name, run: () => groups.addTo(wid, g.id) })))) })
                                    if (own) acts.push({ text: i18n("Remove from group"), run: () => groups.removeFrom(wid) })
                                    menu.openAt(row, acts)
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
                    visible: target !== ""
                    x: root.pad; width: layers.width - 2 * root.pad; height: 1
                    y: root.layout.visibleEnd
                    z: 3
                    color: root.ink
                }

                // The active line: solid, on the left edge of the active layer. When another
                // window becomes active, the line glides from where it is to that layer, while
                // the layer itself rises to the top: the line catches it on its way. It appears
                // in place when no window was active, and jumps under reduced motion.
                // Width: the active line of the design system (1.5 px on the website, --uline),
                // rounded to 2 whole device pixels here so it stays sharp at 125 %.
                Rectangle {
                    id: activeLine
                    x: 0; width: 2 / root.dpr; height: target ? target.height : root.rowHeight
                    z: 3
                    color: root.ink
                    property Item target: null
                    property real fromY: 0
                    property real p: 1
                    visible: target !== null
                    y: target ? fromY + (target.y - fromY) * p : 0
                    NumberAnimation on p { id: catchUp; running: false; from: 0; to: 1; duration: root.slideDuration; easing.type: Easing.OutCubic }
                }
            }

            Item { visible: root.shownWins.length > 0; width: 1; height: root.pad }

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

    property Item activeLayer: null
    onActiveLayerChanged: {
        const l = activeLine
        if (!activeLayer) { l.target = null; return }
        const wasShown = l.target !== null
        l.fromY = wasShown ? l.y : activeLayer.y
        l.target = activeLayer
        if (wasShown && root.animate) catchUp.restart()
        else { catchUp.stop(); l.p = 1 }
    }

    // ---- dragging -----------------------------------------------------------------------------

    // Layers: press and move vertically. The others make room; on release the new order goes to
    // KWin. Dragged to the very top, the window becomes active; elsewhere the focus stays.
    // Dragged onto a group's row (its middle), the window joins that group instead: the name
    // turns bright and the others do not move.
    QtObject {
        id: layerDrag
        property string wid: ""                 // the dragged window
        property Item item: null
        property real y: 0
        property real pressY: 0
        property real startY: 0
        property bool moved: false
        property real fromY: -1                 // the dragged row's place and height
        property real fromH: 0
        property real gapY: -1                  // where it goes, with the dragged row taken out
        property string group: ""               // or: the group it goes into
        // a row's y while a layer is dragged: taken out above, room made at the gap
        function shownY(place) {
            if (wid === "" || fromY < 0) return place.y
            let y = place.y > fromY ? place.y - fromH : place.y
            if (group === "" && gapY >= 0 && y >= gapY) y += fromH
            return y
        }
        function press(layer, mouse, e) {
            item = layer; moved = false
            pressY = mouse.mapToItem(layers, e.x, e.y).y
            startY = layer.y
        }
        function move(mouse, e) {
            if (!item) return
            const py = mouse.mapToItem(layers, e.x, e.y).y
            if (!moved && Math.abs(py - pressY) < 6) return
            if (!moved) {
                moved = true; root.noPreview()
                fromY = item.place.y; fromH = item.place.h; wid = item.wid
            }
            y = Math.max(0, Math.min(root.layout.height - fromH, startY + py - pressY))
            const p = y + fromH / 2
            // the rows without the dragged one: over the middle of a group's row, or between rows
            let gap = root.layout.height - fromH, into = ""
            for (const r of root.layout.rows) {
                if (r.win === wid) continue
                const ry = r.y > fromY ? r.y - fromH : r.y
                if (r.group && !r.win && p >= ry + r.h / 4 && p < ry + r.h * 3 / 4 && r.group !== (groups.groupOf[wid] || "")) { into = r.group; break }
                if (p < ry + r.h / 2) { gap = ry; break }
            }
            group = into
            gapY = into ? -1 : gap
        }
        function release() {
            if (moved && wid !== "") {
                const target = wid
                if (group) groups.addTo(target, group)
                else {
                    // in the stack: right above the window shown first under the gap
                    let below = ""
                    for (const r of root.layout.rows) {
                        if (!r.win || r.win === target) continue
                        const ry = r.y > fromY ? r.y - fromH : r.y
                        if (ry >= gapY) { below = r.win; break }
                    }
                    const order = root.wins.map(w => w.id).filter(w => w !== target)
                    const at = below ? order.indexOf(below) : order.length
                    order.splice(at, 0, target)
                    const old = root.wins.map(w => w.id)
                    if (order.join(" ") !== old.join(" ")) rasterLeft.requestOrder(order, at === 0 ? target : "")
                }
            }
            reset()
            Qt.callLater(() => layerDrag.moved = false)
        }
        function reset() { wid = ""; item = null; fromY = -1; fromH = 0; gapY = -1; group = "" }
        function cancel() { reset(); moved = false }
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
            text: i18n("Meta+Backspace · 3 fingers →")
            opacity: barHover.hovered && rasterLeft.minimizeTarget === "" && layerDrag.group === "" ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Kirigami.Units.shortDuration } }
        }
        Label {
            x: root.pad
            anchors.verticalCenter: parent.verticalCenter
            visible: rasterLeft.minimizeTarget !== ""
            text: i18n("Release to minimize")
            color: root.ink
        }
        Label {
            x: root.pad
            width: parent.width - 2 * root.pad
            elide: Text.ElideRight
            anchors.verticalCenter: parent.verticalCenter
            visible: layerDrag.group !== ""
            text: layerDrag.group ? i18n("Release to add to %1", (groups.find(layerDrag.group) || {}).name || "") : ""
            color: root.ink
        }
    }

    // The bar closes: no previews, no drags.
    Connections {
        target: rasterLeft
        function onOpenChanged() { if (!rasterLeft.open) { root.noPreview(); layerDrag.cancel(); toolDrag.cancel(); root.endRename(true, "", false) } }
    }
}
