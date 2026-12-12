// Raster Left: the minimap of the rooms (KWin script "rasterrooms", the fractal window manager).
//
// A miniature to scale of how the free paper of the rooms desktop is divided: each docked
// window is a field with its program's icon and its title, the rest is free paper. Only on the
// rooms desktop, only when something is docked. Where you are: the room that is zoomed into
// has a bright finder frame, the rest of the minimap is dimmed (it follows keys and pinch, the
// script reports every change). The active window's title is bright.
//   hover a field            the window's live preview right of the bar; minimise and close
//                            symbols at its top right (their place is kept free, nothing moves)
//   click on a field         one level in toward that window (like Meta+Shift+Down over it),
//                            once the time for a double click is over
//   double click             that window alone (like Meta+Z); on the field shown alone: one
//                            level out
//   shift+click              marks a field (again: unmarks it); marked fields have a bright line
//                            inside. A click on a marked one shows them together: they become
//                            one room (where the first of them was) and the zoom goes there.
//                            Dragging a marked one moves them all, as one room, to where it is
//                            dropped (an edge of a field, or of the whole); they stay a room.
//                            A plain click elsewhere, or on free paper, unmarks them all.
//   a free-floating maximised window lies over the fields, half see-through; a click on it
//                            restores it
//   middle click, or the close symbol: close the window; the minimise symbol: minimise it (its
//                            place goes to its neighbours, it is listed under the minimap)
//   hover a program at the top: its fields light up
//   click on free paper      everything (like Meta+Shift+Z)
//   drag a field onto the middle of another: the two change places; onto its edge: docks it
//                            there, on that side (a light half shows which side)
//   drag a field to the outer edge of the fields: it docks next to everything on that side
//   drag a field out of the minimap: it floats again, where it was before it docked
//   drag a divider (the line between two fields): both sides change, live
// The right side (terminal), when it is open, is a field of its own at the right: only to keep
// the scale, nothing to do with it.
// The script sends the layout (rasterLeft.rooms) after every change; requests go back through
// rasterLeft.roomsRequest. The fields are kept while only their places change (the repeater
// counts them), so a drag that is going on is not cut off by the live updates.
import QtQuick
import org.kde.kirigami as Kirigami

Item {
    id: map
    required property Item bar

    readonly property var rooms: rasterLeft.rooms
    readonly property var fields: rooms.fields || []
    readonly property var dividers: rooms.dividers || []
    readonly property bool shown: rooms.enabled === true && rooms.desktop === bar.desktop && fields.length > 0
    readonly property real ratio: rooms.area && rooms.area.width > 0 ? rooms.area.height / rooms.area.width : 0.75
    readonly property int grip: 4                // px either side of a divider that take it

    visible: shown
    width: parent ? parent.width : 0
    height: shown ? paper.height : 0

    function winOf(id) { return bar.shownWins.find(w => w.id === id) || null }
    // the divider at a point of the paper (px), or null
    function dividerAt(x, y) {
        for (const d of dividers) {
            const dx = d.x * paper.width, dy = d.y * paper.height
            if (d.dir === "h" && Math.abs(x - dx) <= grip && y >= dy && y <= dy + d.height * paper.height) return d
            if (d.dir === "v" && Math.abs(y - dy) <= grip && x >= dx && x <= dx + d.width * paper.width) return d
        }
        return null
    }
    property var hoverDivider: null

    // marked fields (window ids); fields that went are unmarked
    property var marked: []
    function isMarked(id) { return marked.indexOf(id) >= 0 }
    function toggleMark(id) { marked = isMarked(id) ? marked.filter(m => m !== id) : marked.concat([id]) }
    onFieldsChanged: if (marked.length) marked = marked.filter(id => fields.some(f => f.id === id))
    readonly property bool group: marked.length >= 2
    // the outer edge of all fields (paper parts): docking next to everything
    readonly property var whole: {
        if (!fields.length) return null
        const x0 = Math.min(...fields.map(f => f.x)), y0 = Math.min(...fields.map(f => f.y))
        const x1 = Math.max(...fields.map(f => f.x + f.width)), y1 = Math.max(...fields.map(f => f.y + f.height))
        return { x: x0, y: y0, width: x1 - x0, height: y1 - y0 }
    }

    // the paper, to scale
    Rectangle {
        id: paper
        x: bar.pad; y: 0
        width: map.width - 2 * bar.pad
        height: Math.round(width * map.ratio)
        color: "#1a1a1a"

        // free paper: everything
        MouseArea {
            anchors.fill: parent
            onClicked: { map.marked = []; rasterLeft.roomsRequest({ op: "all" }) }
        }

        Repeater {
            model: map.fields.length
            delegate: Item {
                id: field
                required property int index
                readonly property var f: map.fields[index] || ({ id: "", x: 0, y: 0, width: 0, height: 0 })
                readonly property var win: map.winOf(f.id)
                readonly property bool marked: map.isMarked(f.id)
                readonly property bool held: drag.moved && (drag.id === f.id || (drag.group && marked))
                readonly property bool hovered: area.containsMouse || closeArea.containsMouse || minArea.containsMouse
                // the fields of the program under the pointer at the top: the line bright
                readonly property bool lit: hovered || (win !== null && win.app !== "" && win.app === bar.hoveredApp)
                readonly property bool roomy: width >= 3 * bar.iconSize + 16 && height >= bar.iconSize + 8
                x: f.x * paper.width; y: f.y * paper.height
                width: f.width * paper.width; height: f.height * paper.height
                opacity: held ? 0.4 : 1

                // the field: black, divided from its neighbours by a fine line
                Rectangle {
                    anchors.fill: parent
                    color: "#000000"
                    border.width: (field.lit ? 2 : 1) / bar.dpr
                    border.color: field.lit ? bar.ink : bar.quieter
                }
                // marked: a bright line inside
                Rectangle {
                    anchors { fill: parent; margins: 3 }
                    visible: field.marked
                    color: "transparent"
                    border.width: 2 / bar.dpr
                    border.color: bar.ink
                }
                // a row with the program's icon (YAMIS, monochrome like the programs at the top)
                // and, on the right, the place of the close symbol; the title under it
                Kirigami.Icon {
                    id: fieldIcon
                    x: 4; y: 4
                    width: bar.iconSize; height: bar.iconSize
                    visible: field.roomy && field.win !== null
                    source: field.win ? field.win.icon : ""
                    isMask: true
                    color: title.color
                }
                Item {
                    id: minBox
                    anchors { right: closeBox.left; rightMargin: 4; top: parent.top; topMargin: 4 }
                    width: field.roomy ? bar.iconSize : 0; height: bar.iconSize
                    Kirigami.Icon {
                        anchors.fill: parent
                        source: "window-minimize"
                        isMask: true
                        color: minArea.containsMouse ? bar.ink : bar.quiet
                        opacity: field.hovered ? 1 : 0
                    }
                }
                Item {
                    id: closeBox
                    anchors { right: parent.right; top: parent.top; margins: 4 }
                    width: field.roomy ? bar.iconSize : 0; height: bar.iconSize
                    Kirigami.Icon {
                        anchors.fill: parent
                        source: "window-close"
                        isMask: true
                        color: closeArea.containsMouse ? bar.ink : bar.quiet
                        opacity: field.hovered ? 1 : 0
                    }
                }
                Text {
                    id: title
                    anchors { left: parent.left; right: parent.right; top: field.roomy ? fieldIcon.bottom : parent.top
                              bottom: parent.bottom; margins: 4 }
                    text: field.win ? bar.shortTitle(field.win.title, field.win.appName) : ""
                    color: field.lit || (field.win && field.win.active) ? bar.ink : bar.quiet
                    font.family: bar.labelFont
                    font.pixelSize: bar.labelSize
                    wrapMode: Text.Wrap
                    elide: Text.ElideRight
                    maximumLineCount: Math.max(1, Math.floor(height / (bar.labelSize + 3)))
                    verticalAlignment: Text.AlignTop
                }
                MouseArea {
                    id: area
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                    cursorShape: !map.hoverDivider ? Qt.ArrowCursor : map.hoverDivider.dir === "h" ? Qt.SplitHCursor : Qt.SplitVCursor
                    function paperPoint(e) { return area.mapToItem(paper, e.x, e.y) }
                    // hover: the window's live preview right of the bar
                    onContainsMouseChanged: {
                        if (containsMouse && field.win && !drag.moved && !divide.active) bar.hovering(field, [field.win])
                        else if (!containsMouse) { bar.leaving(field); if (!divide.active) map.hoverDivider = null }
                    }
                    onPositionChanged: e => {
                        const p = paperPoint(e)
                        if (divide.active) { divide.move(p); return }
                        if (pressed) { drag.move(p); return }
                        map.hoverDivider = map.dividerAt(p.x, p.y)
                    }
                    onPressed: e => {
                        if (e.button !== Qt.LeftButton) return
                        const p = paperPoint(e)
                        const d = map.dividerAt(p.x, p.y)
                        if (d) { bar.noPreview(); divide.start(d); return }
                        if (e.modifiers & Qt.ShiftModifier) { map.toggleMark(field.f.id); return }
                        drag.press(field.f.id, p)
                    }
                    onReleased: e => {
                        if (e.button !== Qt.LeftButton) return
                        if (divide.active) divide.stop(); else drag.release()
                    }
                    onCanceled: { divide.stop(); drag.cancel() }
                    onClicked: e => { if (e.button === Qt.MiddleButton && field.win) bar.closeWindow(field.win) }
                    onDoubleClicked: e => {
                        if (e.button !== Qt.LeftButton || map.hoverDivider || (e.modifiers & Qt.ShiftModifier)) return
                        clickLater.stop()
                        map.marked = []
                        rasterLeft.roomsRequest({ op: "alone", win: field.f.id })
                    }
                }
                // minimise and close take their own clicks (above the field's mouse area);
                // a minimised window gives its place to its neighbours, as in the rooms
                MouseArea {
                    id: minArea
                    anchors.fill: minBox
                    enabled: field.roomy
                    hoverEnabled: true
                    onClicked: if (field.win) bar.minimizeWindow(field.win)
                }
                MouseArea {
                    id: closeArea
                    anchors.fill: closeBox
                    enabled: field.roomy
                    hoverEnabled: true
                    onClicked: if (field.win) bar.closeWindow(field.win)
                }
            }
        }

        // The right side (the terminal), when it is open: it takes its part of the screen, so
        // it shows to scale; only a measure, nothing to do with it.
        Repeater {
            model: map.rooms.sides || []
            delegate: Rectangle {
                required property var modelData
                x: modelData.x * paper.width; y: modelData.y * paper.height
                width: modelData.width * paper.width; height: modelData.height * paper.height
                color: "#0d0d0d"
                border.width: 1 / bar.dpr
                border.color: bar.line
                Text {
                    anchors { fill: parent; margins: 4 }
                    text: i18n("Terminal")
                    color: bar.quieter
                    font.family: bar.labelFont
                    font.pixelSize: bar.labelSize
                    elide: Text.ElideRight
                }
            }
        }

        // Free-floating maximised windows: over everything, half see-through; a click restores.
        Repeater {
            model: map.rooms.over || []
            delegate: Rectangle {
                id: over
                required property var modelData
                readonly property var win: map.winOf(modelData.id)
                x: modelData.x * paper.width; y: modelData.y * paper.height
                width: modelData.width * paper.width; height: modelData.height * paper.height
                z: 2
                color: Qt.rgba(0, 0, 0, 0.55)
                border.width: (overArea.containsMouse ? 2 : 1) / bar.dpr
                border.color: overArea.containsMouse ? bar.ink : bar.quiet
                Kirigami.Icon {
                    id: overIcon
                    x: 4; y: 4
                    width: bar.iconSize; height: bar.iconSize
                    visible: over.win !== null
                    source: over.win ? over.win.icon : ""
                    isMask: true
                    color: bar.ink
                }
                Text {
                    anchors { left: parent.left; right: parent.right; top: overIcon.bottom; margins: 4 }
                    text: over.win ? bar.shortTitle(over.win.title, over.win.appName) : ""
                    color: bar.ink
                    font.family: bar.labelFont
                    font.pixelSize: bar.labelSize
                    elide: Text.ElideRight
                }
                MouseArea {
                    id: overArea
                    anchors.fill: parent
                    hoverEnabled: true
                    onContainsMouseChanged: {
                        if (containsMouse && over.win) bar.hovering(over, [over.win])
                        else if (!containsMouse) bar.leaving(over)
                    }
                    onClicked: rasterLeft.roomsRequest({ op: "restore", win: over.modelData.id })
                }
            }
        }

        // Where you are: the rest of the minimap dimmed, a bright finder frame round the zoom.
        Item {
            id: finder
            z: 1
            readonly property var zr: map.rooms.zoom || null
            anchors.fill: parent
            visible: zr !== null
            readonly property real zx: zr ? zr.x * paper.width : 0
            readonly property real zy: zr ? zr.y * paper.height : 0
            readonly property real zw: zr ? zr.width * paper.width : 0
            readonly property real zh: zr ? zr.height * paper.height : 0
            readonly property color dim: Qt.rgba(0, 0, 0, 0.6)
            Rectangle { x: 0; y: 0; width: paper.width; height: finder.zy; color: finder.dim }
            Rectangle { x: 0; y: finder.zy + finder.zh; width: paper.width; height: paper.height - y; color: finder.dim }
            Rectangle { x: 0; y: finder.zy; width: finder.zx; height: finder.zh; color: finder.dim }
            Rectangle { x: finder.zx + finder.zw; y: finder.zy; width: paper.width - x; height: finder.zh; color: finder.dim }
            Rectangle {
                x: finder.zx; y: finder.zy; width: finder.zw; height: finder.zh
                color: "transparent"
                border.width: 2 / bar.dpr
                border.color: bar.ink
            }
        }

        // the divider under the pointer or being dragged: bright
        Rectangle {
            readonly property var d: divide.active ? divide.current : map.hoverDivider
            visible: d !== null
            color: bar.ink
            x: !d ? 0 : d.x * paper.width - (d.dir === "h" ? 1 / bar.dpr : 0)
            y: !d ? 0 : d.y * paper.height - (d.dir === "v" ? 1 / bar.dpr : 0)
            width: !d ? 0 : d.dir === "h" ? 2 / bar.dpr : d.width * paper.width
            height: !d ? 0 : d.dir === "v" ? 2 / bar.dpr : d.height * paper.height
        }

        // where a dragged field goes: the whole target (change places) or its half on that side
        Rectangle {
            readonly property var t: drag.target
            readonly property bool full: t !== null && (t.side === "middle" || t.strip === true)
            visible: t !== null
            z: 3
            color: bar.ink
            opacity: 0.35
            x: !t ? 0 : t.x * paper.width + (!full && t.side === "right" ? t.width * paper.width / 2 : 0)
            y: !t ? 0 : t.y * paper.height + (!full && t.side === "bottom" ? t.height * paper.height / 2 : 0)
            width: !t ? 0 : t.width * paper.width / (!full && (t.side === "left" || t.side === "right") ? 2 : 1)
            height: !t ? 0 : t.height * paper.height / (!full && (t.side === "top" || t.side === "bottom") ? 2 : 1)
        }
    }

    // Dragged out of the minimap: what will happen.
    Text {
        visible: drag.outside
        x: bar.pad
        anchors.top: paper.bottom
        text: i18n("Release to float")
        color: bar.ink
        font.family: bar.labelFont
        font.pixelSize: bar.labelSize
        font.letterSpacing: 0.5
        font.capitalization: Font.AllUppercase
    }

    // Fields: press, move, release (points in the paper's px).
    QtObject {
        id: drag
        property string id: ""
        property real pressX: 0
        property real pressY: 0
        property bool moved: false
        property bool outside: false
        property var target: null            // {id ("": the edge of everything), side ("middle": change
                                             // places), x, y, width, height, strip (edge: the band)}
        property bool group: false           // a marked field: all marked ones go
        readonly property int edge: 6        // px inside the outer edge of the fields: next to everything
        function press(id, p) {
            drag.id = id; moved = false; outside = false; target = null
            group = map.group && map.isMarked(id)
            pressX = p.x; pressY = p.y
        }
        function move(p) {
            if (id === "") return
            if (!moved && Math.hypot(p.x - pressX, p.y - pressY) < 6) return
            if (!moved) { moved = true; bar.noPreview() }
            outside = p.x < 0 || p.y < 0 || p.x > paper.width || p.y > paper.height
            target = null
            if (outside) return
            const fx = p.x / paper.width, fy = p.y / paper.height
            // the outer edge of all fields: a band a quarter deep shows where
            const u = map.whole
            if (u) {
                const ux = u.x * paper.width, uy = u.y * paper.height, uw = u.width * paper.width, uh = u.height * paper.height
                const side = p.x < ux + edge ? "left" : p.x > ux + uw - edge ? "right"
                           : p.y < uy + edge ? "top" : p.y > uy + uh - edge ? "bottom" : ""
                if (side !== "") {
                    const q = 0.25
                    target = { id: "", side: side, strip: true,
                               x: side === "right" ? u.x + u.width * (1 - q) : u.x, y: side === "bottom" ? u.y + u.height * (1 - q) : u.y,
                               width: side === "left" || side === "right" ? u.width * q : u.width,
                               height: side === "top" || side === "bottom" ? u.height * q : u.height }
                    return
                }
            }
            const f = map.fields.find(f => f.id !== id && !(group && map.isMarked(f.id))
                                           && fx >= f.x && fx < f.x + f.width && fy >= f.y && fy < f.y + f.height)
            if (!f) return
            const d = { left: (fx - f.x) / f.width, right: 1 - (fx - f.x) / f.width,
                        top: (fy - f.y) / f.height, bottom: 1 - (fy - f.y) / f.height }
            const side = Object.keys(d).reduce((a, b) => d[a] <= d[b] ? a : b)
            // the middle (more than a quarter from every edge): change places; several marked
            // ones only dock, at the nearest edge
            target = { id: f.id, side: d[side] > 0.25 && !group ? "middle" : side, x: f.x, y: f.y, width: f.width, height: f.height }
        }
        function release() {
            if (id !== "" && group && moved) {
                if (outside) rasterLeft.roomsRequest({ op: "undock", wins: map.marked })
                else if (target) rasterLeft.roomsRequest({ op: "group", wins: map.marked, target: target.id, side: target.side })
            } else if (id !== "") {
                if (!moved && group) clickLater.req = { op: "together", wins: map.marked }
                else if (!moved) { map.marked = []; clickLater.req = { op: "in", win: id } }
                if (!moved) clickLater.restart()
                else if (outside) rasterLeft.roomsRequest({ op: "undock", win: id })
                else if (target && target.side === "middle") rasterLeft.roomsRequest({ op: "swap", win: id, target: target.id })
                else if (target) rasterLeft.roomsRequest({ op: "dock", win: id, target: target.id, side: target.side })
            }
            cancel()
        }
        function cancel() { id = ""; moved = false; outside = false; target = null; group = false }
    }

    // Dividers: dragged, the new place goes to the script at most every 40 ms; it builds the
    // tiles at once and reports back, so both sides change while the pointer moves.
    QtObject {
        id: divide
        property bool active: false
        property var current: null           // the divider, as the script reported it at the start
        property real at: -1
        property real sent: -1
        function start(d) { current = d; active = true; at = d.dir === "h" ? d.x : d.y; sent = at; pump.start() }
        function move(p) {
            if (!active) return
            at = current.dir === "h" ? Math.max(0, Math.min(1, p.x / paper.width)) : Math.max(0, Math.min(1, p.y / paper.height))
            current = Object.assign({}, current, current.dir === "h" ? { x: at } : { y: at })
        }
        function send() {
            if (!active || at === sent) return
            sent = at
            rasterLeft.roomsRequest({ op: "divide", path: current.path, index: current.index, at: at })
        }
        function stop() { if (!active) return; send(); active = false; current = null; pump.stop(); map.hoverDivider = null }
    }
    Timer { id: pump; interval: 40; repeat: true; onTriggered: divide.send() }

    // A click zooms in once the time for a double click is over; a double click: the window alone.
    Timer {
        id: clickLater
        property var req: null
        interval: Qt.styleHints.mouseDoubleClickInterval
        onTriggered: if (req) rasterLeft.roomsRequest(req)
    }

    readonly property bool dragging: drag.moved || divide.active
    Connections {
        target: rasterLeft
        function onOpenChanged() { if (!rasterLeft.open) { drag.cancel(); divide.stop() } }
    }
}
