// Raster Left: the minimap of the rooms (KWin script "rasterrooms", the fractal window manager).
//
// A miniature to scale of how the free paper of the rooms desktop is divided: each docked
// window is a field with its program's icon and its title, the rest is free paper. Only on the
// rooms desktop, when there is a window on it. Where you are: the room that is zoomed into
// has a bright finder frame, the rest of the minimap is dimmed (it follows keys and pinch, the
// script reports every change). The active window's title is bright.
//   hover a field            the window's live preview right of the bar; minimise and close
//                            symbols at its top right (their place is kept free, nothing moves)
//   click on a field         one level in toward that window (like Meta+Shift+Down over it),
//                            once the time for a double click is over
//   double click             that window alone (like Meta+Z); on the field shown alone: one
//                            level out
//   right click (tablet: long press): selects a field, again: unselects it (a bright line
//                            inside). "Show selection (n)" under the minimap: only the selected
//                            windows, in the arrangement they have among each other; nothing in
//                            the rooms changes (out: everything as before; the other fields dim).
//                            Dragging a selected field moves them all, as one room, to the edge
//                            of another field; they stay a room. A plain click elsewhere, or on
//                            free paper, unselects them all.
//   free-floating windows lie over the fields where they are, as layers: back to front, the
//                            front one a lighter grey, the ones behind darker. A click brings
//                            one to the front (a maximised one: restores it)
//   window colours (design system): only under the pointer, as a design tool outlines what
//                            is there: the field or layer gets a frame in its window's colour
//                            (also when its row in the list is hovered, and the row lights up
//                            when its field or layer is)
//   hover a program at the top: its fields light up
//   click on free paper      everything (like Meta+Shift+Z)
//   drag a field onto the middle of another: the two change places; onto its edge: docks it
//                            there, on that side (a light half shows which side)
//   drag a field out of the minimap: it floats again, where it was before it docked
//   drag a divider (the line between two fields): both sides change, live
// The right side (terminal), when it is open, is a field of its own at the right: only to keep
// the scale, nothing to do with it.
// The script sends the layout (rasterLeft.rooms) after every change; requests go back through
// rasterLeft.roomsRequest. The fields are kept while only their places change (the repeater
// counts them), so a drag that is going on is not cut off by the live updates.
import QtQuick
import QtQuick.Shapes
import org.kde.kirigami as Kirigami

Item {
    id: map
    required property Item bar

    readonly property var rooms: rasterLeft.rooms
    readonly property var fields: rooms.fields || []
    readonly property var dividers: rooms.dividers || []
    // on the rooms desktop as soon as there is a window on it, docked or floating
    readonly property bool shown: rooms.enabled === true && rooms.desktop === bar.desktop
                                  && (fields.length > 0 || (rooms.floating || []).length > 0)
    readonly property real ratio: rooms.area && rooms.area.width > 0 ? rooms.area.height / rooms.area.width : 0.75
    readonly property int grip: 4                // px either side of a divider that take it

    visible: shown
    width: parent ? parent.width : 0
    height: shown ? paper.height + (map.marked.length > 0 || fieldDrag.outside ? bar.rowHeight : 0) : 0

    // An outline drawn solid where it is seen and dashed where other windows lie on it.
    // covers: rects of the windows above, in parts of the paper; ox, oy: its place on the paper.
    component Outline: Shape {
        id: ol
        property var covers: []
        property real ox: 0
        property real oy: 0
        property color colour: "#5a5a5a"
        property real lineWidth: 1
        readonly property real pw: paper.width
        readonly property real ph: paper.height
        readonly property var paths: {
            const w = width, h = height, i = lineWidth / 2
            const cs = (covers || []).map(c => ({ x0: c.x * pw - ox, y0: c.y * ph - oy,
                                                 x1: (c.x + c.width) * pw - ox, y1: (c.y + c.height) * ph - oy }))
            let solid = "", dashed = ""
            // one edge: at (across), along 0..len; the parts a cover hides are dashed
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
            strokeColor: ol.colour; strokeWidth: ol.lineWidth; fillColor: "transparent"
            capStyle: ShapePath.FlatCap
            strokeStyle: ShapePath.DashLine
            dashPattern: [3, 3]
            PathSvg { path: ol.paths.dashed }
        }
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
    // a row in the list below is hovered: everything but its window dims
    function listFocus(id) { return bar.hoverFromList && bar.hoveredWin !== "" && bar.hoveredWin !== id }
    readonly property var only: rooms.only || []        // a selection shown: the other fields dim
    function toggleMark(id) { marked = isMarked(id) ? marked.filter(m => m !== id) : marked.concat([id]) }
    onFieldsChanged: if (marked.length) marked = marked.filter(id => fields.some(f => f.id === id))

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
            model: map.fields.length
            delegate: Item {
                id: field
                required property int index
                readonly property var f: map.fields[index] || ({ id: "", x: 0, y: 0, width: 0, height: 0 })
                readonly property var win: map.winOf(f.id)
                readonly property bool marked: map.isMarked(f.id)
                readonly property color colour: { const c = bar.colourOf(f.id); return c === "transparent" ? bar.ink : c }
                readonly property bool held: fieldDrag.moved && (fieldDrag.id === f.id || (fieldDrag.group && marked))
                readonly property bool hovered: area.containsMouse || closeArea.containsMouse || minArea.containsMouse
                onHoveredChanged: {
                    if (hovered) bar.hoveredWin = f.id
                    else if (bar.hoveredWin === f.id) bar.hoveredWin = ""
                }
                // the fields of the program under the pointer at the top: the line bright
                readonly property bool lit: hovered || bar.hoveredWin === f.id || (win !== null && win.app !== "" && win.app === bar.hoveredApp)
                readonly property bool roomy: width >= 3 * bar.iconSize + 16 && height >= bar.iconSize + 8
                x: f.x * paper.width; y: f.y * paper.height
                width: f.width * paper.width; height: f.height * paper.height
                opacity: held ? 0.4 : 1

                // the field: black, divided from its neighbours by a fine line
                Rectangle {
                    anchors.fill: parent
                    color: "#000000"
                }
                // lit (hovered here or its row below, or its program at the top): the outline in
                // the window's colour, as a design tool outlines what is under the pointer; the
                // active window (also the one just moved) keeps its colour. Dashed where another
                // window lies on it.
                Outline {
                    readonly property bool active: field.win !== null && field.win.active === true
                    anchors.fill: parent
                    covers: field.f.covers || []
                    ox: field.x; oy: field.y
                    lineWidth: (field.lit || active ? 2 : 1) / bar.dpr
                    colour: field.lit || active ? field.colour : bar.quieter
                }
                // a selection shown and this one not in it, or a row below hovered that is not
                // this window: dim
                Rectangle {
                    anchors.fill: parent
                    z: 1
                    visible: (map.only.length > 0 && map.only.indexOf(field.f.id) < 0) || map.listFocus(field.f.id)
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
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                    preventStealing: true                // the bar's scrolling must not take the drag
                    pressAndHoldInterval: 500
                    // tablet: a long press selects (the press is not a drag or a click then)
                    onPressAndHold: e => {
                        if (e.button !== Qt.LeftButton || fieldDrag.moved || divide.active) return
                        fieldDrag.cancel()
                        map.toggleMark(field.f.id)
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

        // Free-floating windows, by one rule for front and back (KWin's stacking order):
        //   in front of the docked windows it overlaps: a solid outline, its icon and title on a
        //     small black label at its top left (as a design tool names a frame), no fill; it
        //     can be clicked and dragged
        //   behind a docked window: no label, it takes no clicks, the fields under it stay usable
        // Every outline, of fields and layers alike, is dashed exactly where another window lies
        // on it (KWin's stacking order; the script reports the covers), solid where it is seen.
        // Colour only under the pointer: the outline in the window's colour.
        // (counted, like the fields: a report must not remake the one being dragged)
        Repeater {
            model: (map.rooms.floating || []).length
            delegate: Item {
                id: layer
                required property int index
                readonly property var modelData: (map.rooms.floating || [])[index] || ({ id: "", x: 0, y: 0, width: 0, height: 0, front: false })
                readonly property var win: map.winOf(modelData.id)
                readonly property bool front: modelData.front !== false
                // 0: the frontmost of those in front
                readonly property int depth: (map.rooms.floating || []).slice(index + 1).filter(o => o.front !== false).length
                readonly property bool lit: layerArea.containsMouse || bar.hoveredWin === modelData.id
                readonly property color colour: { const c = bar.colourOf(modelData.id); return c === "transparent" ? bar.ink : c }
                readonly property bool held: fieldDrag.moved && fieldDrag.id === modelData.id
                x: modelData.x * paper.width; y: modelData.y * paper.height
                width: modelData.width * paper.width; height: modelData.height * paper.height
                z: 2
                opacity: held || map.listFocus(modelData.id) ? 0.4 : 1
                Outline {
                    anchors.fill: parent
                    covers: layer.modelData.covers || []
                    ox: layer.x; oy: layer.y
                    lineWidth: (layer.lit ? 2 : 1) / bar.dpr
                    colour: layer.lit || (layer.win && layer.win.active) ? layer.colour : layer.front && layer.depth === 0 ? bar.quiet : bar.quieter
                }
                // the label: black under icon and title, as wide as they need
                Rectangle {
                    visible: layer.front && layer.win !== null
                    x: 1 / bar.dpr; y: 1 / bar.dpr
                    width: Math.min(layer.width - 2 / bar.dpr, layerTitle.x + layerTitle.implicitWidth + 4)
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
                    color: layerTitle.color
                }
                Text {
                    id: layerTitle
                    visible: layer.front
                    x: layerIcon.visible ? layerIcon.x + layerIcon.width + 4 : 4
                    width: Math.max(0, Math.min(implicitWidth, layer.width - x - 4))
                    height: bar.iconSize + 8
                    verticalAlignment: Text.AlignVCenter
                    text: layer.win ? bar.shortTitle(layer.win.title, layer.win.appName) : ""
                    color: layer.lit || (layer.win && layer.win.active) ? bar.ink : bar.quiet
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
                        if (containsMouse) { bar.hoveredWin = layer.modelData.id; if (layer.win && !fieldDrag.moved) bar.hovering(layer, [layer.win]) }
                        else { if (bar.hoveredWin === layer.modelData.id) bar.hoveredWin = ""; bar.leaving(layer) }
                    }
                    onPressed: e => fieldDrag.press(layer.modelData.id, paperPoint(e), true)
                    onPositionChanged: e => { if (pressed) fieldDrag.move(paperPoint(e)) }
                    onReleased: fieldDrag.release()
                    onCanceled: fieldDrag.cancel()
                }
            }
        }

        // What a drop would give, before it is done: the layout as the script works it out
        // (rooms.preview), over the minimap; the moved windows with the bright line.
        Rectangle {
            id: previewLayer
            readonly property var p: map.rooms.preview || null
            readonly property bool on: fieldDrag.moved && p !== null && p.ok === true && p.key === fieldDrag.key && fieldDrag.key !== ""
            anchors.fill: parent
            visible: on
            z: 4
            color: paper.color
            Repeater {
                model: previewLayer.on ? previewLayer.p.fields : []
                delegate: Rectangle {
                    required property var modelData
                    readonly property var win: map.winOf(modelData.id)
                    readonly property bool moving: fieldDrag.moving().indexOf(modelData.id) >= 0
                    x: modelData.x * paper.width; y: modelData.y * paper.height
                    width: modelData.width * paper.width; height: modelData.height * paper.height
                    color: "#000000"
                    // what is being moved: in its window's colour, so it is clear what is handled
                    readonly property color colour: { const c = bar.colourOf(modelData.id); return c === "transparent" ? bar.ink : c }
                    border.width: (moving ? 2 : 1) / bar.dpr
                    border.color: moving ? colour : bar.quieter
                    Text {
                        anchors { fill: parent; margins: 4 }
                        text: parent.win ? bar.shortTitle(parent.win.title, parent.win.appName) : ""
                        color: parent.moving ? bar.ink : bar.quiet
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

        // where a dragged field goes: the whole target (change places) or its half on that side
        Rectangle {
            readonly property var t: fieldDrag.target
            readonly property bool full: t !== null && t.side === "middle"
            visible: t !== null && !previewLayer.on
            z: 3
            color: bar.ink
            opacity: 0.35
            x: !t ? 0 : t.x * paper.width + (!full && t.side === "right" ? t.width * paper.width / 2 : 0)
            y: !t ? 0 : t.y * paper.height + (!full && t.side === "bottom" ? t.height * paper.height / 2 : 0)
            width: !t ? 0 : t.width * paper.width / (!full && (t.side === "left" || t.side === "right") ? 2 : 1)
            height: !t ? 0 : t.height * paper.height / (!full && (t.side === "top" || t.side === "bottom") ? 2 : 1)
        }
    }

    // A selection: show only it.
    Text {
        id: showSelection
        visible: map.marked.length > 0 && !fieldDrag.outside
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

    // Dragged out of the minimap: what will happen.
    Text {
        visible: fieldDrag.outside && !fieldDrag.floating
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
            const k = q && !outside ? JSON.stringify(q) : ""
            if (k === key) return
            key = k
            rasterLeft.roomsRequest(k ? { op: "preview", of: Object.assign({ key: k }, q) } : { op: "preview" })
        }
        function move(p) {
            if (id === "") return
            if (!moved && Math.hypot(p.x - pressX, p.y - pressY) < 6) return
            if (!moved) { moved = true; bar.noPreview() }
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
