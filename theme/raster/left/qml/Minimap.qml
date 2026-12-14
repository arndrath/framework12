// Raster Left: the minimap of the rooms (KWin script "rasterrooms", the fractal window manager).
//
// A miniature to scale of how the free paper of this desktop is divided: each docked window is a
// field with its program's icon and its title, the rest is free paper. There when there is a
// window on the desktop. Where you are: the room that is zoomed into has a bright finder frame,
// the rest of the minimap is dimmed (it follows keys and pinch, the script reports every change).
//   hover a field            its title takes the window's colour, here and in the list below, and
//                            so does its outline here (design system, "Fensterfarben"; never a
//                            fill); the same with the pointer on its row in the list. Where other
//                            windows lie on it, the outline is dashed then (dashed = covered,
//                            dotted = minimised). The live preview right of the bar; minimise and x
//                            (close) at its top right, their place is kept free
//   click on a field         one level in toward that window (like Meta+Shift+Down over it),
//                            once the time for a double click is over
//   double click             that window alone (like Meta+Z); on the field shown alone: one
//                            level out
//   middle click             closes the window
//   right click (touch: long press): selects a field, again: unselects it (a bright line
//                            inside). "Show selection (n)" under the minimap: only the selected
//                            windows, in the arrangement they have among each other; nothing in
//                            the rooms changes (out: everything as before; the other fields dim).
//                            Dragging a selected field moves them all, as one room, to the edge
//                            of another field; they stay a room. A plain click elsewhere, or on
//                            free paper, unselects them all.
//   free-floating windows lie over the fields where they are, as layers. At rest only
//                            the part of an outline that is seen is drawn. A click brings one to the front (a maximised one: restores it)
//   hover a program at the top: the titles of its fields light up
//   click on free paper      everything (like Meta+Shift+Z)
//   drag a field onto the middle of another: the two change places; onto its edge: docks it
//                            there, on that side; out of the minimap: it floats again, where it
//                            was before it docked. While it is dragged, the minimap shows exactly
//                            what comes out (the script works it out with the same code that
//                            does it); what does not fit says so, and nothing happens
//   drag a divider (the line between two fields): both sides change, live
// The right side (terminal), when it is open, is a field of its own at the right: only to keep
// the scale, nothing to do with it.
// The script sends the layout (rasterLeft.rooms) after every change; requests go back through
// rasterLeft.roomsRequest. Each field belongs to a window and stays while that is docked, so it
// can glide to its new place, and a drag that is going on is not cut off by the live updates.
import QtQuick
import QtQuick.Shapes
import org.kde.kirigami as Kirigami

Item {
    id: map
    required property Item bar

    readonly property var rooms: rasterLeft.rooms
    readonly property var fields: rooms.fields || []
    readonly property var dividers: rooms.dividers || []
    // as soon as there is a window on the desktop, docked or floating
    readonly property bool shown: rooms.enabled === true && rooms.desktop === bar.desktop
                                  && (fields.length > 0 || (rooms.floating || []).length > 0)
    readonly property real ratio: rooms.area && rooms.area.width > 0 ? rooms.area.height / rooms.area.width : 0.75
    readonly property int grip: 4                // px either side of a divider that take it

    visible: shown
    width: parent ? parent.width : 0
    height: shown ? paper.height + (map.marked.length > 0 || fieldDrag.hint !== "" ? bar.rowHeight : 0) : 0

    // An outline, drawn where it is seen; where other windows lie on it: not at all, or dashed
    // (dashes: the window under the pointer).
    // covers: rects of the windows above, in parts of the paper; ox, oy: its place on the paper.
    component Outline: Shape {
        id: ol
        property var covers: []
        property real ox: 0
        property real oy: 0
        property color colour: "#5a5a5a"
        property real lineWidth: 1
        property bool dashes: false
        readonly property real pw: paper.width
        readonly property real ph: paper.height
        readonly property var paths: {
            const w = width, h = height, i = lineWidth / 2
            const cs = (covers || []).map(c => ({ x0: c.x * pw - ox, y0: c.y * ph - oy,
                                                 x1: (c.x + c.width) * pw - ox, y1: (c.y + c.height) * ph - oy }))
            let solid = "", dashed = ""
            // one edge: at (across), along 0..len, the parts a cover hides are dashed
            function edge(horizontal, at, len) {
                const iv = []
                for (const c of cs) {
                    const a0 = horizontal ? c.y0 : c.x0, a1 = horizontal ? c.y1 : c.x1
                    if (at <= a0 || at >= a1) continue
                    const a = Math.max(0, horizontal ? c.x0 : c.y0), b = Math.min(len, horizontal ? c.x1 : c.y1)
                    if (b > a) iv.push([a, b])
                }
                iv.sort((p, q) => p[0] - q[0])
                const merged = []
                for (const v of iv) {
                    if (merged.length && v[0] <= merged[merged.length - 1][1]) merged[merged.length - 1][1] = Math.max(merged[merged.length - 1][1], v[1])
                    else merged.push(v.slice())
                }
                const seg = (a, b) => horizontal ? "M " + a + " " + at + " L " + b + " " + at + " "
                                                 : "M " + at + " " + a + " L " + at + " " + b + " "
                let pos = 0
                for (const [a, b] of merged) { if (a > pos) solid += seg(pos, a); dashed += seg(a, b); pos = b }
                if (pos < len) solid += seg(pos, len)
            }
            if (w > 0 && h > 0) { edge(true, i, w); edge(true, h - i, w); edge(false, i, h); edge(false, w - i, h) }
            return { solid: solid, dashed: dashed }
        }
        ShapePath {
            strokeColor: ol.colour; strokeWidth: ol.lineWidth; fillColor: "transparent"
            capStyle: ShapePath.FlatCap
            PathSvg { path: ol.paths.solid }
        }
        ShapePath {
            strokeColor: ol.dashes ? ol.colour : "transparent"; strokeWidth: ol.lineWidth; fillColor: "transparent"
            capStyle: ShapePath.FlatCap
            strokeStyle: ShapePath.DashLine
            dashPattern: [3, 3]
            PathSvg { path: ol.dashes ? ol.paths.dashed : "" }
        }
    }
    // The same outline in the window's colour, over everything else in the minimap, while the
    // pointer is on the window's field or its row in the list. It fades in over the quiet one.
    // of: the field or layer it belongs to (it goes where that goes)
    component HoverOutline: Outline {
        property Item of
        property string wid
        parent: hoverOutlines
        x: of.x; y: of.y; width: of.width; height: of.height
        ox: of.x; oy: of.y
        lineWidth: 1 / bar.dpr
        colour: bar.colourOf(wid)
        dashes: true
        opacity: wid !== "" && wid === bar.hoveredWin && !fieldDrag.moved ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: bar.colourDuration } }
    }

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
    readonly property bool group: marked.length >= 2
    readonly property var only: rooms.only || []        // a selection shown: the other fields dim
    function toggleMark(id) { marked = isMarked(id) ? marked.filter(m => m !== id) : marked.concat([id]) }
    onFieldsChanged: {
        if (marked.length) marked = marked.filter(id => fields.some(f => f.id === id))
        sync()
    }
    Component.onCompleted: sync()
    // one row per docked window, kept as long as it is docked
    ListModel { id: fieldIds }
    function sync() {
        for (let i = fieldIds.count - 1; i >= 0; --i) if (!fields.some(f => f.id === fieldIds.get(i).wid)) fieldIds.remove(i)
        for (const f of fields) {
            let there = false
            for (let i = 0; i < fieldIds.count && !there; ++i) there = fieldIds.get(i).wid === f.id
            if (!there) fieldIds.append({ wid: f.id })
        }
    }

    // the paper, to scale
    Rectangle {
        id: paper
        x: bar.pad; y: 0
        width: map.width - 2 * bar.pad
        height: Math.round(width * map.ratio)
        color: "#1a1a1a"

        // free paper: everything
        clip: true
        MouseArea {
            anchors.fill: parent
            onClicked: { map.marked = []; rasterLeft.roomsRequest({ op: "all" }) }
        }

        Repeater {
            model: fieldIds
            delegate: Item {
                id: field
                required property string wid
                readonly property var f: map.fields.find(f => f.id === wid) || ({ id: "", x: 0, y: 0, width: 0, height: 0 })
                readonly property var win: map.winOf(f.id)
                readonly property bool marked: map.isMarked(f.id)
                readonly property bool held: fieldDrag.moved && (fieldDrag.id === f.id || (fieldDrag.group && marked))
                readonly property bool hovered: area.containsMouse || closeArea.containsMouse || minArea.containsMouse
                onHoveredChanged: {
                    if (hovered) bar.hoveredWin = f.id
                    else if (bar.hoveredWin === f.id) bar.hoveredWin = ""
                }
                readonly property bool lit: hovered || bar.isLit(f.id, win ? win.app : "")
                readonly property bool roomy: width >= 3 * bar.iconSize + 16 && height >= bar.iconSize + 8
                readonly property bool closable: width >= 2 * bar.iconSize + 12 && height >= bar.iconSize + 8
                // to its new place, like the windows themselves; a divider moves it live
                readonly property bool gliding: bar.animate && f.id !== "" && !divide.active && !fieldDrag.moved
                Behavior on x { enabled: field.gliding; NumberAnimation { duration: 340; easing.type: Easing.OutCubic } }
                Behavior on y { enabled: field.gliding; NumberAnimation { duration: 340; easing.type: Easing.OutCubic } }
                Behavior on width { enabled: field.gliding; NumberAnimation { duration: 340; easing.type: Easing.OutCubic } }
                Behavior on height { enabled: field.gliding; NumberAnimation { duration: 340; easing.type: Easing.OutCubic } }
                x: f.x * paper.width; y: f.y * paper.height
                width: f.width * paper.width; height: f.height * paper.height
                opacity: held ? 0.4 : 1

                // the field: black, divided from its neighbours by a fine line
                Rectangle {
                    anchors.fill: parent
                    color: "#000000"
                }
                Outline {
                    anchors.fill: parent
                    covers: field.f.covers || []
                    ox: field.x; oy: field.y
                    lineWidth: 1 / bar.dpr
                    colour: bar.quieter
                }
                HoverOutline { of: field; wid: field.f.id; covers: field.f.covers || [] }
                // a selection shown and this one not in it: dim
                Rectangle {
                    anchors.fill: parent
                    z: 1
                    visible: map.only.length > 0 && map.only.indexOf(field.f.id) < 0
                    color: Qt.rgba(0, 0, 0, 0.6)
                }
                // selected: a bright line inside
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
                    color: bar.quiet
                }
                Item {
                    id: minBox
                    anchors { right: closeBox.left; rightMargin: 4; top: parent.top; topMargin: 4 }
                    width: field.roomy ? bar.iconSize : 0; height: bar.iconSize
                    Kirigami.Icon {
                        anchors.fill: parent
                        source: "window-minimize"
                        isMask: true
                        color: minArea.containsMouse ? bar.ink : bar.quieter
                        opacity: field.hovered ? 1 : 0
                    }
                }
                Item {
                    id: closeBox
                    anchors { right: parent.right; top: parent.top; margins: 4 }
                    width: field.closable ? bar.iconSize : 0; height: bar.iconSize
                    Cross { visible: field.closable && field.hovered; hot: closeArea.containsMouse }
                }
                Text {
                    id: title
                    anchors { left: parent.left; right: parent.right; top: field.roomy ? fieldIcon.bottom : parent.top
                              bottom: parent.bottom; margins: 4 }
                    text: field.win ? bar.shortTitle(field.win.title, field.win.appName) : ""
                    color: field.lit ? bar.colourOf(field.f.id) : bar.quiet
                    Behavior on color { ColorAnimation { duration: bar.colourDuration } }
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
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                    preventStealing: true                // the bar's scrolling must not take the drag
                    // touch: a long press selects (the press is not a drag or a click then). Not
                    // with the mouse: who holds a field a moment before dragging wants to drag
                    TapHandler {
                        acceptedDevices: PointerDevice.TouchScreen | PointerDevice.Stylus
                        gesturePolicy: TapHandler.DragThreshold
                        longPressThreshold: 0.5
                        onLongPressed: {
                            if (fieldDrag.moved || divide.active) return
                            fieldDrag.cancel()
                            map.toggleMark(field.f.id)
                        }
                    }
                    cursorShape: !map.hoverDivider ? Qt.ArrowCursor : map.hoverDivider.dir === "h" ? Qt.SplitHCursor : Qt.SplitVCursor
                    function paperPoint(e) { return area.mapToItem(paper, e.x, e.y) }
                    // hover: the window's live preview right of the bar
                    onContainsMouseChanged: {
                        if (containsMouse && field.win && !fieldDrag.moved && !divide.active) bar.hovering(field, [field.win])
                        else if (!containsMouse) { bar.leaving(field); if (!divide.active) map.hoverDivider = null }
                    }
                    onPositionChanged: e => {
                        const p = paperPoint(e)
                        if (divide.active) { divide.move(p); return }
                        if (pressed) { fieldDrag.move(p); return }
                        map.hoverDivider = map.dividerAt(p.x, p.y)
                    }
                    onPressed: e => {
                        if (e.button !== Qt.LeftButton) return
                        const p = paperPoint(e)
                        const d = map.dividerAt(p.x, p.y)
                        if (d) { bar.noPreview(); divide.start(d); return }

                        fieldDrag.press(field.f.id, p)
                    }
                    onReleased: e => {
                        if (e.button !== Qt.LeftButton) return
                        if (divide.active) divide.stop(); else fieldDrag.release()
                    }
                    onCanceled: { divide.stop(); fieldDrag.cancel() }
                    onClicked: e => {
                        if (e.button === Qt.MiddleButton && field.win) bar.closeWindow(field.win)
                        else if (e.button === Qt.RightButton) map.toggleMark(field.f.id)
                    }
                    onDoubleClicked: e => {
                        if (e.button !== Qt.LeftButton || map.hoverDivider) return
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
                    enabled: field.closable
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

        // Free-floating windows, in KWin's stacking order: an outline where it is seen, no fill.
        // In front of the docked windows it overlaps: its icon and title on a small black label
        // at its top left (as a design tool names a frame); it can be clicked and dragged. Behind
        // one: no label, it takes no clicks, the fields under it stay usable.
        // (counted: a report must not remake the one being dragged)
        Repeater {
            model: (map.rooms.floating || []).length
            delegate: Item {
                id: layer
                required property int index
                readonly property var modelData: (map.rooms.floating || [])[index] || ({ id: "", x: 0, y: 0, width: 0, height: 0, front: false })
                readonly property var win: map.winOf(modelData.id)
                readonly property bool front: modelData.front !== false
                readonly property bool hovered: layerArea.containsMouse || layerClose.containsMouse
                onHoveredChanged: {
                    if (hovered) bar.hoveredWin = modelData.id
                    else if (bar.hoveredWin === modelData.id) bar.hoveredWin = ""
                }
                readonly property bool lit: hovered || bar.isLit(modelData.id, win ? win.app : "")
                readonly property bool closable: front && width >= 2 * bar.iconSize + 12
                readonly property bool held: fieldDrag.moved && fieldDrag.id === modelData.id
                x: modelData.x * paper.width; y: modelData.y * paper.height
                width: modelData.width * paper.width; height: modelData.height * paper.height
                z: 2
                opacity: held ? 0.4 : 1
                Outline {
                    anchors.fill: parent
                    covers: layer.modelData.covers || []
                    ox: layer.x; oy: layer.y
                    lineWidth: 1 / bar.dpr
                    colour: bar.quieter
                }
                HoverOutline { of: layer; wid: layer.modelData.id; covers: layer.modelData.covers || [] }
                // the label: black under icon and title, as wide as they need
                Rectangle {
                    visible: layer.front && layer.win !== null
                    x: 1 / bar.dpr; y: 1 / bar.dpr
                    width: Math.min(layer.width - 2 / bar.dpr, layerTitle.x + layerTitle.implicitWidth + 4 + (layer.closable ? bar.iconSize + 4 : 0))
                    height: bar.iconSize + 8
                    color: "#000000"
                }
                Kirigami.Icon {
                    id: layerIcon
                    x: 4; y: 4
                    width: bar.iconSize; height: bar.iconSize
                    visible: layer.front && layer.win !== null && layer.width >= bar.iconSize + 8
                    source: layer.win ? layer.win.icon : ""
                    isMask: true
                    color: bar.quiet
                }
                Text {
                    id: layerTitle
                    visible: layer.front
                    x: layerIcon.visible ? layerIcon.x + layerIcon.width + 4 : 4
                    width: Math.max(0, Math.min(implicitWidth, layer.width - x - 4 - (layer.closable ? bar.iconSize + 4 : 0)))
                    height: bar.iconSize + 8
                    verticalAlignment: Text.AlignVCenter
                    text: layer.win ? bar.shortTitle(layer.win.title, layer.win.appName) : ""
                    color: layer.lit ? bar.colourOf(layer.modelData.id) : bar.quiet
                    Behavior on color { ColorAnimation { duration: bar.colourDuration } }
                    font.family: bar.labelFont
                    font.pixelSize: bar.labelSize
                    elide: Text.ElideRight
                }
                MouseArea {
                    id: layerArea
                    anchors.fill: parent
                    enabled: layer.front
                    hoverEnabled: true
                    preventStealing: true
                    function paperPoint(e) { return layerArea.mapToItem(paper, e.x, e.y) }
                    onContainsMouseChanged: {
                        if (containsMouse) { if (layer.win && !fieldDrag.moved) bar.hovering(layer, [layer.win]) }
                        else bar.leaving(layer)
                    }
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                    onPressed: e => { if (e.button === Qt.LeftButton) fieldDrag.press(layer.modelData.id, paperPoint(e), true) }
                    onPositionChanged: e => { if (pressed) fieldDrag.move(paperPoint(e)) }
                    onReleased: e => { if (e.button === Qt.LeftButton) fieldDrag.release() }
                    onCanceled: fieldDrag.cancel()
                    onClicked: e => { if (e.button === Qt.MiddleButton && layer.win) bar.closeWindow(layer.win) }
                }
                // x: at the end of the label, its place is kept free
                Item {
                    id: layerCross
                    x: layerTitle.x + layerTitle.width + 4; y: 4
                    width: layer.closable ? bar.iconSize : 0; height: bar.iconSize
                    Cross { visible: layer.closable && layer.hovered; hot: layerClose.containsMouse }
                }
                MouseArea {
                    id: layerClose
                    anchors.fill: layerCross
                    enabled: layer.closable
                    hoverEnabled: true
                    onClicked: if (layer.win) bar.closeWindow(layer.win)
                }
            }
        }

        // the outline of the window under the pointer, over fields, layers and the dimming
        Item { id: hoverOutlines; anchors.fill: parent; z: 3 }

        // What a drop would give, before it is done: the layout as the script works it out
        // (rooms.preview), over the minimap: the docked windows, over them what floats then. The
        // moved windows have the bright line.
        Rectangle {
            id: previewLayer
            readonly property var p: map.rooms.preview || null
            readonly property bool on: fieldDrag.moved && p !== null && p.ok === true && p.key === fieldDrag.key && fieldDrag.key !== ""
            anchors.fill: parent
            visible: on
            z: 4
            color: paper.color
            Repeater {
                model: previewLayer.on ? previewLayer.p.fields.concat(previewLayer.p.loose || []) : []
                delegate: Rectangle {
                    required property var modelData
                    readonly property var win: map.winOf(modelData.id)
                    readonly property bool moving: fieldDrag.moving().indexOf(modelData.id) >= 0
                    x: modelData.x * paper.width; y: modelData.y * paper.height
                    width: modelData.width * paper.width; height: modelData.height * paper.height
                    color: "#000000"
                    border.width: (moving ? 2 : 1) / bar.dpr
                    border.color: moving ? bar.ink : bar.quieter
                    Text {
                        anchors { fill: parent; margins: 4 }
                        text: parent.win ? bar.shortTitle(parent.win.title, parent.win.appName) : ""
                        color: parent.moving ? bar.colourOf(parent.modelData.id) : bar.quiet
                        font.family: bar.labelFont
                        font.pixelSize: bar.labelSize
                        wrapMode: Text.Wrap
                        elide: Text.ElideRight
                        maximumLineCount: Math.max(1, Math.floor(height / (bar.labelSize + 3)))
                    }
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

    }

    // A selection: show only it.
    Text {
        id: showSelection
        visible: map.marked.length > 0 && fieldDrag.hint === ""
        x: bar.pad
        anchors.top: paper.bottom
        height: bar.rowHeight
        verticalAlignment: Text.AlignVCenter
        text: i18n("Show selection (%1)", map.marked.length)
        color: showArea.containsMouse ? bar.ink : bar.quiet
        font.family: bar.labelFont
        font.pixelSize: bar.labelSize
        font.letterSpacing: 0.5
        font.capitalization: Font.AllUppercase
        MouseArea {
            id: showArea
            anchors.fill: parent
            hoverEnabled: true
            onClicked: rasterLeft.roomsRequest({ op: "show", wins: map.marked })
        }
    }

    // Dragged out of the minimap: what will happen; or why nothing will.
    Text {
        visible: fieldDrag.hint !== ""
        x: bar.pad
        anchors.top: paper.bottom
        text: fieldDrag.hint
        color: bar.ink
        font.family: bar.labelFont
        font.pixelSize: bar.labelSize
        font.letterSpacing: 0.5
        font.capitalization: Font.AllUppercase
    }

    // Fields: press, move, release (points in the paper's px).
    QtObject {
        id: fieldDrag
        property string id: ""
        property real pressX: 0
        property real pressY: 0
        property bool moved: false
        property bool outside: false
        property bool floating: false        // a free-floating window (layer), not a field
        property var target: null            // {id, side ("middle": change places), x, y, width, height}
        property bool group: false           // a selected field: all selected ones go
        property string key: ""              // the drop asked about for a preview
        readonly property bool refused: { const p = map.rooms.preview; return key !== "" && p !== undefined && p !== null && p.key === key && p.ok !== true }
        readonly property string hint: refused ? i18n("Does not fit here") : moved && outside && !floating ? i18n("Release to float") : ""
        function press(id, p, floating) {
            fieldDrag.id = id; moved = false; outside = false; target = null; key = ""
            fieldDrag.floating = floating === true
            group = !fieldDrag.floating && map.group && map.isMarked(id)
            pressX = p.x; pressY = p.y
        }
        // the windows that move
        function moving() { return id === "" ? [] : group ? map.marked : [id] }
        // what releasing here would ask the script, or null
        function request() {
            if (id === "" || !moved) return null
            if (outside) return floating ? null : group ? { op: "undock", wins: map.marked } : { op: "undock", win: id }
            if (!target) return null
            if (group) return { op: "group", wins: map.marked, target: target.id, side: target.side }
            if (target.side === "middle") return { op: "swap", win: id, target: target.id }
            return { op: "dock", win: id, target: target.id, side: target.side }
        }
        function ask() {
            const q = request()
            const k = q ? JSON.stringify(q) : ""
            if (k === key) return
            key = k
            rasterLeft.roomsRequest(k ? { op: "preview", of: Object.assign({ key: k }, q) } : { op: "preview" })
        }
        function move(p) {
            if (id === "") return
            if (!moved && Math.hypot(p.x - pressX, p.y - pressY) < 6) return
            if (!moved) { moved = true; clickLater.stop(); bar.noPreview() }
            outside = p.x < 0 || p.y < 0 || p.x > paper.width || p.y > paper.height
            target = null
            if (!outside) {
                const fx = p.x / paper.width, fy = p.y / paper.height
                const f = map.fields.find(f => f.id !== id && !(group && map.isMarked(f.id))
                                               && fx >= f.x && fx < f.x + f.width && fy >= f.y && fy < f.y + f.height)
                if (f) {
                    const d = { left: (fx - f.x) / f.width, right: 1 - (fx - f.x) / f.width,
                                top: (fy - f.y) / f.height, bottom: 1 - (fy - f.y) / f.height }
                    const side = Object.keys(d).reduce((a, b) => d[a] <= d[b] ? a : b)
                    // the middle (more than a quarter from every edge): change places; several
                    // selected ones only dock, at the nearest edge
                    target = { id: f.id, side: d[side] > 0.25 && !group ? "middle" : side, x: f.x, y: f.y, width: f.width, height: f.height }
                }
            }
            ask()
        }
        function release() {
            if (id !== "" && !moved && !floating) {
                map.marked = []
                clickLater.req = { op: "in", win: id }
                clickLater.restart()
            } else if (id !== "" && !moved && floating) {
                const o = (map.rooms.floating || []).find(o => o.id === id)
                const w = map.winOf(id)
                if (o && o.maximized) rasterLeft.roomsRequest({ op: "restore", win: id })
                else if (w) bar.activate(w)
            } else {
                const q = request()
                if (q) rasterLeft.roomsRequest(q)                 // clears the preview too
                else if (key !== "") rasterLeft.roomsRequest({ op: "preview" })
            }
            id = ""; moved = false; outside = false; target = null; group = false; floating = false; key = ""
        }
        function cancel() {
            if (key !== "") rasterLeft.roomsRequest({ op: "preview" })
            id = ""; moved = false; outside = false; target = null; group = false; floating = false; key = ""
        }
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

    readonly property bool dragging: fieldDrag.moved || divide.active
    Connections {
        target: rasterLeft
        function onOpenChanged() { if (!rasterLeft.open) { fieldDrag.cancel(); divide.stop() } }
    }
}
