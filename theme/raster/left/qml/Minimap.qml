// Raster Left: the minimap of the rooms (KWin script "rasterrooms", the fractal window manager).
//
// A miniature to scale of how the free paper of the current virtual desktop is divided: each
// docked window is a field with its program's icon and its title, the rest is free paper. Only on the rooms desktop,
// only when something is docked. The room that is zoomed into is marked with a solid line
// around it (the width of the active line); the active window's title is bright.
//   hover a field            the window's live preview right of the bar
//   click on a field         one level in toward that window (like Meta+Shift+Down over it)
//   double click             that window alone (like Meta+Z)
//   middle click             close the window
//   hover a program at the top: its fields light up
//   click on free paper      everything (like Meta+Shift+Z)
//   drag a field onto another field: docks it there, on the side nearest to where it is
//                            released (a light half shows which side)
//   drag a field out of the minimap: it floats again, where it was before it docked
// The script sends the layout (rasterLeft.rooms) after every change; requests go back through
// rasterLeft.roomsRequest.
import QtQuick
import org.kde.kirigami as Kirigami

Item {
    id: map
    required property Item bar

    readonly property var rooms: rasterLeft.rooms
    readonly property var fields: rooms.fields || []
    readonly property bool shown: rooms.enabled === true && rooms.desktop === bar.desktop && fields.length > 0
    readonly property real ratio: rooms.area && rooms.area.width > 0 ? rooms.area.height / rooms.area.width : 0.75

    visible: shown
    width: parent ? parent.width : 0
    height: shown ? paper.height + 2 * bar.pad : 0

    function winOf(id) { return bar.shownWins.find(w => w.id === id) || null }

    // the paper, to scale
    Rectangle {
        id: paper
        x: bar.pad; y: bar.pad
        width: map.width - 2 * bar.pad
        height: Math.round(width * map.ratio)
        color: "#1a1a1a"

        Repeater {
            model: map.fields
            delegate: Item {
                id: field
                required property var modelData
                readonly property var win: map.winOf(modelData.id)
                readonly property bool held: drag.id === modelData.id && drag.moved
                x: modelData.x * paper.width; y: modelData.y * paper.height
                width: modelData.width * paper.width; height: modelData.height * paper.height
                opacity: held ? 0.4 : 1
                // the field: black, divided from its neighbours by a fine line; the fields of the
                // program under the pointer at the top: the line bright
                readonly property bool lit: area.containsMouse || (field.win !== null && field.win.app !== "" && field.win.app === bar.hoveredApp)
                Rectangle {
                    anchors.fill: parent
                    color: "#000000"
                    border.width: (field.lit ? 2 : 1) / bar.dpr
                    border.color: field.lit ? bar.ink : bar.quieter
                }
                // the program's icon (YAMIS, monochrome like the programs at the top) and the title
                Kirigami.Icon {
                    id: fieldIcon
                    x: 4; y: 4
                    width: visible ? bar.iconSize : 0; height: bar.iconSize
                    visible: field.win !== null && field.width >= bar.iconSize + 8 && field.height >= bar.iconSize + 8
                    source: field.win ? field.win.icon : ""
                    isMask: true
                    color: title.color
                }
                Text {
                    id: title
                    anchors { left: parent.left; right: parent.right; top: fieldIcon.visible ? fieldIcon.bottom : parent.top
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
                    // hover: the window's live preview right of the bar
                    onContainsMouseChanged: {
                        if (containsMouse && field.win && !drag.moved) bar.hovering(field, [field.win])
                        else if (!containsMouse) bar.leaving(field)
                    }
                    onPressed: e => { if (e.button === Qt.LeftButton) drag.press(field.modelData.id, area, e) }
                    onPositionChanged: e => { if (pressed) drag.move(area, e) }
                    onReleased: e => { if (e.button === Qt.LeftButton) drag.release() }
                    onCanceled: drag.cancel()
                    onClicked: e => { if (e.button === Qt.MiddleButton && field.win) bar.closeWindow(field.win) }
                    onDoubleClicked: e => {
                        if (e.button !== Qt.LeftButton) return
                        clickLater.stop()
                        rasterLeft.roomsRequest({ op: "alone", win: field.modelData.id })
                    }
                }
            }
        }

        // free paper: everything
        MouseArea {
            anchors.fill: parent
            z: -1
            onClicked: rasterLeft.roomsRequest({ op: "all" })
        }

        // the zoom: a solid line around the room shown
        Rectangle {
            readonly property var zr: map.rooms.zoom || null
            visible: zr !== null
            x: zr ? zr.x * paper.width : 0; y: zr ? zr.y * paper.height : 0
            width: zr ? zr.width * paper.width : 0; height: zr ? zr.height * paper.height : 0
            color: "transparent"
            border.width: 2 / bar.dpr
            border.color: bar.ink
        }

        // where a dragged field docks: the half of the target on that side, light
        Rectangle {
            readonly property var t: drag.target
            visible: t !== null
            color: bar.ink
            opacity: 0.35
            x: !t ? 0 : t.x * paper.width + (t.side === "right" ? t.width * paper.width / 2 : 0)
            y: !t ? 0 : t.y * paper.height + (t.side === "bottom" ? t.height * paper.height / 2 : 0)
            width: !t ? 0 : t.width * paper.width / (t.side === "left" || t.side === "right" ? 2 : 1)
            height: !t ? 0 : t.height * paper.height / (t.side === "top" || t.side === "bottom" ? 2 : 1)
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

    QtObject {
        id: drag
        property string id: ""
        property real pressX: 0
        property real pressY: 0
        property bool moved: false
        property bool outside: false
        property var target: null            // {id, side, x, y, width, height}
        function press(id, mouse, e) {
            drag.id = id; moved = false; outside = false; target = null
            const p = mouse.mapToItem(paper, e.x, e.y)
            pressX = p.x; pressY = p.y
        }
        function move(mouse, e) {
            if (id === "") return
            const p = mouse.mapToItem(paper, e.x, e.y)
            if (!moved && Math.hypot(p.x - pressX, p.y - pressY) < 6) return
            if (!moved) { moved = true; bar.noPreview() }
            outside = p.x < 0 || p.y < 0 || p.x > paper.width || p.y > paper.height
            target = null
            if (outside) return
            const fx = p.x / paper.width, fy = p.y / paper.height
            const f = map.fields.find(f => f.id !== id && fx >= f.x && fx < f.x + f.width && fy >= f.y && fy < f.y + f.height)
            if (!f) return
            const d = { left: (fx - f.x) / f.width, right: 1 - (fx - f.x) / f.width,
                        top: (fy - f.y) / f.height, bottom: 1 - (fy - f.y) / f.height }
            const side = Object.keys(d).reduce((a, b) => d[a] <= d[b] ? a : b)
            target = { id: f.id, side: side, x: f.x, y: f.y, width: f.width, height: f.height }
        }
        function release() {
            if (id !== "") {
                if (!moved) { clickLater.win = id; clickLater.restart() }
                else if (outside) rasterLeft.roomsRequest({ op: "undock", win: id })
                else if (target) rasterLeft.roomsRequest({ op: "dock", win: id, target: target.id, side: target.side })
            }
            cancel()
        }
        function cancel() { id = ""; moved = false; outside = false; target = null }
    }

    // A click zooms in once the time for a double click is over; a double click: the window alone.
    Timer {
        id: clickLater
        property string win: ""
        interval: Qt.styleHints.mouseDoubleClickInterval
        onTriggered: rasterLeft.roomsRequest({ op: "in", win: win })
    }

    readonly property bool dragging: drag.moved
    Connections {
        target: rasterLeft
        function onOpenChanged() { if (!rasterLeft.open) drag.cancel() }
    }
}
