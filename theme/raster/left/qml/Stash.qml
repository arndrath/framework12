// Raster Left: the stash (PR B), below "Windows" in the bar.
//
// A window dragged here (the KWin script sees the drag, see ../kwin) goes back to its old place,
// is minimised and shows up as a card: a piece of paper with a small live picture, its title
// (shortened in the middle) and its program. It is no longer listed under "Windows".
//
//   click a card          the window comes back to its old place, the card goes
//   card onto card        a group; click on the group brings all its windows back
//   group                 the arrow opens and closes it; right click: rename, ungroup
//   card out of a group   dragged onto the free part of the stash: on its own again
//   window closed, or brought back another way (task switcher): its card goes
//
// Nothing is kept: after logging out and in the stash is empty.
//
// "bar" is Bar.qml (tasks model, windows, menu, colours); "rasterLeft" the C++ object.
import QtQuick
import QtQuick.Controls as QQC
import org.kde.kirigami as Kirigami
import org.kde.taskmanager as TaskManager
import org.kde.pipewire as PipeWire

Item {
    id: stash
    required property Item bar
    width: parent ? parent.width : 0
    height: content.height

    readonly property color paper: "#f4f4f2"
    readonly property color paperInk: "#111111"
    readonly property color paperQuiet: "#666666"
    readonly property int cardHeight: 48
    readonly property int gap: 8

    // [{key, kind: "win", id} | {key, kind: "group", name, ids: [...], open}], first = newest
    property var entries: []
    // stashed window ids, for Bar.qml (they leave "Windows")
    readonly property var ids: {
        const m = {}
        for (const e of entries) for (const id of (e.kind === "win" ? [e.id] : e.ids)) m[id] = true
        return m
    }
    property int serial: 0
    property var seenMinimised: ({})            // id -> true once the task model shows it minimised

    function add(id) {
        const rest = without([id])
        entries = [{ key: "w" + (++serial), kind: "win", id: id }].concat(rest)
    }
    // entries with these window ids taken out (groups keep the rest)
    function without(drop) {
        const out = []
        for (const e of entries) {
            if (e.kind === "win") { if (drop.indexOf(e.id) < 0) out.push(e); continue }
            const left = e.ids.filter(i => drop.indexOf(i) < 0)
            if (left.length > 1) out.push(Object.assign({}, e, { ids: left }))
            else if (left.length === 1) out.push({ key: "w" + (++serial), kind: "win", id: left[0] })
        }
        return out
    }
    function idsOf(e) { return e.kind === "win" ? [e.id] : e.ids }

    // Back to the old place (the script put it there when it was dropped): unminimise + activate.
    // A group: the first window ends up in front.
    function restore(e) {
        const list = idsOf(e).slice().reverse()
        entries = without(idsOf(e))
        for (const id of list) {
            const w = bar.winById[id]
            if (w) bar.tasksModel.requestActivate(bar.tasksModel.index(w.row, 0))
        }
    }
    // Card (or group) onto card (or group): one group.
    function merge(fromKey, toKey) {
        if (fromKey === toKey) return
        const from = entries.find(e => e.key === fromKey), to = entries.find(e => e.key === toKey)
        if (!from || !to) return
        const moving = idsOf(from)
        const out = []
        for (const e of entries) {
            if (e.key === fromKey) continue
            if (e.key !== toKey) { out.push(e); continue }
            if (e.kind === "group") out.push(Object.assign({}, e, { ids: e.ids.concat(moving), open: e.open }))
            else out.push({ key: "g" + (++serial), kind: "group", name: i18n("Group"), ids: [e.id].concat(moving), open: false })
        }
        entries = out
    }
    // A window out of its group, as a card of its own right after the group.
    function takeOut(id) {
        const out = []
        for (const e of without([id])) out.push(e)
        const at = entries.findIndex(e => e.kind === "group" && e.ids.indexOf(id) >= 0)
        out.splice(Math.max(0, Math.min(out.length, at + 1)), 0, { key: "w" + (++serial), kind: "win", id: id })
        entries = out
    }
    function setGroup(key, change) {
        entries = entries.map(e => e.key === key ? Object.assign({}, e, change) : e)
    }

    // Closed windows and windows brought back another way leave the stash.
    function prune() {
        const gone = []
        const seen = Object.assign({}, seenMinimised)
        for (const id in ids) {
            const w = bar.winById[id]
            if (!w) { if (seen[id]) gone.push(id); continue }
            if (w.minimized) seen[id] = true
            else if (seen[id]) gone.push(id)
        }
        for (const id of gone) delete seen[id]
        seenMinimised = seen
        if (gone.length) entries = without(gone)
    }
    Connections {
        target: stash.bar
        function onWinByIdChanged() { Qt.callLater(stash.prune) }
    }
    Connections {
        target: rasterLeft
        function onWindowStashed(id) { stash.add(id) }
    }

    // ---- where it is: the KWin script asks rasterLeft.stashArea() during a window drag ----------
    // The whole stash part down to the bar's bottom, as far as it is visible.
    function report() {
        const top = stash.mapToItem(bar, 0, 0).y
        const view = bar.contentView                  // the flickable: what of the stash shows
        const v = view.mapToItem(bar, 0, 0)
        const y0 = Math.max(top, v.y), y1 = v.y + view.height
        if (y1 <= y0) rasterLeft.setStashRect(0, 0, 0, 0)
        else rasterLeft.setStashRect(0, y0, bar.width, y1 - y0)
    }
    onYChanged: Qt.callLater(report)
    onHeightChanged: Qt.callLater(report)
    Connections {
        target: stash.bar.contentView
        function onContentYChanged() { Qt.callLater(stash.report) }
        function onHeightChanged() { Qt.callLater(stash.report) }
    }
    Component.onCompleted: Qt.callLater(report)

    // ---- dragging cards inside the stash ----------------------------------------------------
    QtObject {
        id: cardDrag
        property string key: ""                  // the dragged entry, or
        property string id: ""                   // a window out of a group
        property Item item: null
        property real dx: 0
        property real dy: 0
        property real pressX: 0
        property real pressY: 0
        property bool moved: false
        function press(what, mouse, e, entryKey, windowId) {
            item = what; key = entryKey; id = windowId || ""; moved = false; dx = dy = 0
            const p = mouse.mapToItem(stash, e.x, e.y)
            pressX = p.x; pressY = p.y
        }
        function move(mouse, e) {
            if (!item) return
            const p = mouse.mapToItem(stash, e.x, e.y)
            if (!moved && Math.hypot(p.x - pressX, p.y - pressY) < 6) return
            if (!moved) { moved = true; stash.bar.noPreview() }
            dx = p.x - pressX; dy = p.y - pressY
        }
        function release(mouse, e) {
            if (!item || !moved) { item = null; return }
            const p = mouse.mapToItem(stash, e.x, e.y)
            const target = stash.entryAt(p.y)
            if (target && target.key !== key && !id) stash.merge(key, target.key)
            else if (target && id && target.key !== key) { stash.takeOut(id); stash.merge(stash.entries.find(x => x.kind === "win" && x.id === id).key, target.key) }
            else if (id && (!target || target.key !== key)) stash.takeOut(id)
            item = null; key = ""; id = ""; moved = false; dx = dy = 0
        }
        function cancel() { item = null; key = ""; id = ""; moved = false; dx = dy = 0 }
    }
    function entryAt(y) {
        for (let i = 0; i < entryRepeater.count; ++i) {
            const it = entryRepeater.itemAt(i)
            if (!it) continue
            const top = it.mapToItem(stash, 0, 0).y
            if (y >= top && y < top + it.height) return it.entry
        }
        return null
    }

    // ---- look ---------------------------------------------------------------------------------

    Column {
        id: content
        width: parent.width

        Item {                                   // label, and on hover a hint how to fill it
            width: parent.width; height: bar.rowHeight
            HoverHandler { id: labelHover }
            Text {
                x: bar.pad; anchors.verticalCenter: parent.verticalCenter
                text: i18n("Stash")
                color: bar.quiet
                font.family: bar.labelFont
                font.pixelSize: bar.labelSize
                font.letterSpacing: 0.5
                font.capitalization: Font.AllUppercase
            }
            Text {
                anchors { right: parent.right; rightMargin: bar.pad; verticalCenter: parent.verticalCenter }
                visible: stash.entries.length === 0 && labelHover.hovered
                text: i18n("Drag a window here")
                color: bar.quieter
                font.family: bar.labelFont
                font.pixelSize: bar.labelSize
            }
        }

        // the target while a window is dragged over the stash: a solid line where its card goes
        Item {
            width: parent.width; height: rasterLeft.stashHover ? stash.gap : 0
            Rectangle {
                visible: rasterLeft.stashHover
                x: bar.pad; width: parent.width - 2 * bar.pad; height: 2
                anchors.verticalCenter: parent.verticalCenter
                color: bar.ink
            }
        }

        Column {
            width: parent.width
            spacing: stash.gap
            Repeater {
                id: entryRepeater
                model: stash.entries
                delegate: Column {
                    id: holder
                    required property var modelData
                    readonly property var entry: modelData
                    width: content.width
                    spacing: stash.gap
                    readonly property bool lifted: cardDrag.moved && cardDrag.key === modelData.key && !cardDrag.id
                    z: lifted ? 2 : 1
                    transform: Translate { x: holder.lifted ? cardDrag.dx : 0; y: holder.lifted ? cardDrag.dy : 0 }
                    opacity: lifted ? 0.8 : 1

                    // a window on its own
                    Loader {
                        active: holder.modelData.kind === "win"
                        visible: active
                        width: parent.width
                        sourceComponent: Card { wid: holder.modelData.id; key: holder.modelData.key }
                    }

                    // a group: arrow, name, count; open: its cards below, indented
                    Loader {
                        active: holder.modelData.kind === "group"
                        visible: active
                        width: parent.width
                        sourceComponent: Column {
                            width: holder.width
                            spacing: stash.gap
                            Item {
                                id: head
                                width: parent.width; height: bar.rowHeight
                                property bool renaming: false
                                readonly property bool hovered: headMouse.containsMouse
                                property alias mouseArea: headMouse
                                MouseArea {
                                    id: headMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    onPressed: e => { if (e.button === Qt.LeftButton) cardDrag.press(holder, headMouse, e, holder.modelData.key) }
                                    onPositionChanged: e => { if (pressed) cardDrag.move(headMouse, e) }
                                    onReleased: e => {
                                        if (e.button !== Qt.LeftButton) return
                                        const was = cardDrag.moved
                                        cardDrag.release(headMouse, e)
                                        if (!was && !head.renaming) stash.restore(holder.modelData)
                                    }
                                    onCanceled: cardDrag.cancel()
                                    onClicked: e => {
                                        if (e.button === Qt.RightButton)
                                            bar.openMenu(head, [
                                                { text: i18n("Rename group"), run: () => { head.renaming = true; nameEdit.forceActiveFocus(); nameEdit.selectAll() } },
                                                { text: i18n("Ungroup"), run: () => { for (const id of holder.modelData.ids) stash.takeOut(id) } }
                                            ])
                                    }
                                }
                                // the arrow opens and closes; it takes its own clicks
                                Kirigami.Icon {
                                    id: arrow
                                    x: bar.pad; anchors.verticalCenter: parent.verticalCenter
                                    width: bar.iconSize; height: bar.iconSize
                                    source: holder.modelData.open ? "go-down" : "go-next"
                                    isMask: true
                                    color: arrowMouse.containsMouse ? bar.ink : bar.quiet
                                    MouseArea {
                                        id: arrowMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        onClicked: stash.setGroup(holder.modelData.key, { open: !holder.modelData.open })
                                    }
                                }
                                Text {
                                    visible: !head.renaming
                                    anchors { left: arrow.right; leftMargin: bar.unit; right: count.left; rightMargin: bar.unit; verticalCenter: parent.verticalCenter }
                                    text: holder.modelData.name
                                    color: head.hovered ? bar.ink : bar.quiet
                                    font.family: bar.entryFont
                                    font.pixelSize: bar.entrySize
                                    elide: Text.ElideMiddle
                                }
                                TextInput {
                                    id: nameEdit
                                    visible: head.renaming
                                    anchors { left: arrow.right; leftMargin: bar.unit; right: count.left; rightMargin: bar.unit; verticalCenter: parent.verticalCenter }
                                    text: holder.modelData.name
                                    color: bar.ink
                                    selectionColor: bar.quieter
                                    font.family: bar.entryFont
                                    font.pixelSize: bar.entrySize
                                    onAccepted: { stash.setGroup(holder.modelData.key, { name: text.trim() || i18n("Group") }); head.renaming = false }
                                    onActiveFocusChanged: if (!activeFocus && head.renaming) accepted()
                                    Keys.onEscapePressed: { text = holder.modelData.name; head.renaming = false }
                                }
                                Text {
                                    id: count
                                    anchors { right: parent.right; rightMargin: bar.pad; verticalCenter: parent.verticalCenter }
                                    text: holder.modelData.ids.length
                                    color: bar.quieter
                                    font.family: bar.labelFont
                                    font.pixelSize: bar.labelSize
                                }
                            }
                            Repeater {
                                model: holder.modelData.open ? holder.modelData.ids : []
                                delegate: Card {
                                    required property var modelData
                                    wid: modelData
                                    key: holder.modelData.key
                                    inGroup: true
                                }
                            }
                        }
                    }
                }
            }
        }
        Item { width: 1; height: stash.gap }
    }

    // A card: paper, a small live picture on the left, title and program on the right.
    component Card: Item {
        id: card
        property string wid
        property string key
        property bool inGroup: false
        readonly property var win: stash.bar.winById[wid]
        readonly property bool lifted: cardDrag.moved && cardDrag.id === wid
        width: parent ? parent.width : 0
        height: stash.cardHeight
        z: lifted ? 2 : 1
        transform: Translate { x: card.lifted ? cardDrag.dx : 0; y: card.lifted ? cardDrag.dy : 0 }

        Rectangle {
            x: stash.bar.pad + (card.inGroup ? stash.bar.unit : 0)
            width: parent.width - x - stash.bar.pad
            height: parent.height
            color: stash.paper
            opacity: card.lifted ? 0.8 : 1

            // the picture: live only while the bar is open (streams end when it closes)
            Item {
                id: thumb
                width: 64; height: parent.height
                clip: true
                Rectangle { anchors.fill: parent; color: "#000000" }
                Loader {
                    anchors.fill: parent
                    active: rasterLeft.open && card.wid !== ""
                    sourceComponent: Item {
                        TaskManager.ScreencastingRequest { id: request; uuid: card.wid }
                        PipeWire.PipeWireSourceItem {
                            readonly property real ratio: streamSize.width > 0 && streamSize.height > 0
                                                          ? streamSize.width / streamSize.height : thumb.width / thumb.height
                            anchors.centerIn: parent
                            width: Math.max(thumb.width, thumb.height * ratio)
                            height: width / ratio
                            nodeId: request.nodeId
                            visible: nodeId > 0
                        }
                    }
                }
            }
            Text {
                anchors { left: thumb.right; leftMargin: 8; right: parent.right; rightMargin: 8 }
                y: 6
                text: card.win ? stash.bar.shortTitle(card.win.title, card.win.appName) : ""
                color: stash.paperInk
                font.family: stash.bar.entryFont
                font.pixelSize: stash.bar.entrySize
                elide: Text.ElideMiddle
            }
            Text {
                anchors { left: thumb.right; leftMargin: 8; right: parent.right; rightMargin: 8 }
                y: 30
                text: card.win ? card.win.appName : ""
                color: stash.paperQuiet
                font.family: stash.bar.labelFont
                font.pixelSize: stash.bar.labelSize
                font.letterSpacing: 0.5
                font.capitalization: Font.AllUppercase
                elide: Text.ElideRight
            }
        }
        MouseArea {
            id: cardMouse
            anchors.fill: parent
            onPressed: e => cardDrag.press(card, cardMouse, e, card.key, card.inGroup ? card.wid : "")
            onPositionChanged: e => { if (pressed) cardDrag.move(cardMouse, e) }
            onReleased: e => {
                const was = cardDrag.moved
                cardDrag.release(cardMouse, e)
                if (was) return
                const e2 = stash.entries.find(x => x.key === card.key)
                if (!e2) return
                stash.restore(card.inGroup ? { kind: "win", id: card.wid } : e2)
            }
            onCanceled: cardDrag.cancel()
        }
    }
}
