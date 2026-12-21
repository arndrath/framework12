// Raster Apps – programs as icons in the top bar, right of the left bar's icon and a fine line.
//
// First the programs at the top of the left bar, in its order. raster-left owns that list
// (~/.config/rasterleftrc, [Tools] Apps) and publishes it on D-Bus (property apps); there is no
// second one, and a change in the left bar shows here at once. After a gap the other programs
// with a window on the current desktop, in the order they were opened; when it gets tight before
// "Search", the ones opened last are left out (the left bar still lists them).
//
// One icon per program: topmuted not started, topink open, topink with a solid line active,
// topmuted with a dotted line when all its windows are minimised. Only windows of the current
// virtual desktop count, as in the left bar.
//
// Click: start / bring the window used last to the front / minimise it if it is active / with
// several windows go on to the next. Middle click: a new window. Right click: menu.
//
// Icons and starting go through raster-left too (iconFor, startApp, newWindow), so both bars
// show the same icon, with the same stand-in where the icon theme has none.
//
// Texts: English, German in ../../../../po/de.
import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.extras as PlasmaExtras
import org.kde.kirigami as Kirigami
import org.kde.taskmanager as TaskManager
import org.kde.plasma.workspace.dbus as DBus

PlasmoidItem {
    id: root
    preferredRepresentation: fullRepresentation
    fullRepresentation: strip
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    toolTipMainText: ""                              // own tooltip (Tip.qml)
    toolTipSubText: ""

    // Raster tokens
    readonly property color topink: "#f2f2f2"
    readonly property color topmuted: "#8a8a8a"
    readonly property color topline: "#262626"

    // ---- raster-left --------------------------------------------------------------------------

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
    function call(member, text, done) {
        DBus.SessionBus.asyncCall({ service: "org.raster.Left", path: "/left", iface: "org.raster.Left",
                                    member: member, arguments: [new DBus.string(text)] },
                                  reply => { if (done) done(reply.value) },
                                  reply => console.warn("rasterapps:", member, reply.error.message))
    }
    readonly property string appsJson: String(bar.properties.apps || "")
    readonly property var fixed: {                   // [{app, name, icon}], the left bar's list
        if (!appsJson) return []
        try { return JSON.parse(appsJson) } catch (e) { return [] }
    }
    onFixedChanged: refresh()

    property var icons: ({})                         // app -> icon name, for the programs not in the list
    property var asked: ({})
    function wantIcon(app) {
        if (asked[app]) return
        asked[app] = true
        call("iconFor", app, icon => { const m = Object.assign({}, icons); m[app] = String(icon || ""); icons = m })
    }

    // ---- windows ------------------------------------------------------------------------------

    TaskManager.VirtualDesktopInfo { id: desks }
    TaskManager.TasksModel {
        id: tasks
        groupMode: TaskManager.TasksModel.GroupApplications
        groupingWindowTasksThreshold: -1             // always, however few there are
        sortMode: TaskManager.TasksModel.SortManual
        virtualDesktop: desks.currentDesktop
        filterByVirtualDesktop: true                 // with the windows on all desktops
        filterByScreen: false
        filterByActivity: false
    }
    Connections {
        target: tasks
        function onDataChanged() { Qt.callLater(root.refresh) }
        function onRowsInserted() { Qt.callLater(root.refresh) }
        function onRowsRemoved() { Qt.callLater(root.refresh) }
        function onRowsMoved() { Qt.callLater(root.refresh) }
        function onModelReset() { Qt.callLater(root.refresh) }
        function onLayoutChanged() { Qt.callLater(root.refresh) }
    }
    Component.onCompleted: refresh()

    property var open: ({})                          // app -> {name, wins: [{id, title, active, minimized, last}]}
    property var others: []                          // open programs that are not in the list, oldest first
    property var orders: ({})                        // desktop -> the same, kept so it stays put

    function refresh() {
        const R = TaskManager.AbstractTasksModel
        const found = {}
        const apps = []
        const take = idx => {
            if (tasks.data(idx, R.IsWindow) !== true) return
            const ids = tasks.data(idx, R.WinIdList)
            if (!ids || !ids.length) return
            const name = tasks.data(idx, R.AppName) || ""
            const app = tasks.data(idx, R.AppId) || name
            if (!app) return
            if (!found[app]) { found[app] = { name: name || app, wins: [] }; apps.push(app) }
            const last = tasks.data(idx, R.LastActivated)
            found[app].wins.push({ id: String(ids[0]), title: tasks.data(idx, Qt.DisplayRole) || "",
                                   active: tasks.data(idx, R.IsActive) === true,
                                   minimized: tasks.data(idx, R.IsMinimized) === true,
                                   last: last ? Number(last) || 0 : 0 })
        }
        for (let i = 0; i < tasks.count; ++i) {
            const idx = tasks.index(i, 0)
            const n = tasks.data(idx, R.IsGroupParent) === true ? tasks.rowCount(idx) : 0
            if (n) for (let j = 0; j < n; ++j) take(tasks.index(j, 0, idx))
            else take(idx)
        }
        const desktop = String(desks.currentDesktop || "")
        const mine = apps.filter(a => !fixed.some(f => f.app === a))
        const old = (orders[desktop] || []).filter(a => mine.includes(a))
        const now = old.concat(mine.filter(a => !old.includes(a)))
        orders[desktop] = now
        now.forEach(wantIcon)
        open = found
        if (now.join("\n") !== others.join("\n")) others = now     // the icons stay as they are otherwise
    }

    // A window's place in the model now (it may have moved since the last look).
    function indexOf(id) {
        const R = TaskManager.AbstractTasksModel
        const is = idx => { const ids = tasks.data(idx, R.WinIdList); return ids && ids.length && String(ids[0]) === id }
        for (let i = 0; i < tasks.count; ++i) {
            const idx = tasks.index(i, 0)
            const n = tasks.data(idx, R.IsGroupParent) === true ? tasks.rowCount(idx) : 0
            for (let j = 0; j < n; ++j) if (is(tasks.index(j, 0, idx))) return tasks.index(j, 0, idx)
            if (!n && is(idx)) return idx
        }
        return null
    }
    function activate(w) { const i = indexOf(w.id); if (i) tasks.requestActivate(i) }
    function minimize(w) { const i = indexOf(w.id); if (i && !w.minimized) tasks.requestToggleMinimized(i) }
    function close(w) {
        const i = indexOf(w.id)
        if (!i) return
        tasks.requestClose(i)
        call("closing", w.id)                        // its "Save?" comes to the front
    }
    function lastUsed(wins) { return wins.reduce((a, b) => b.active || (!a.active && b.last > a.last) ? b : a) }

    function click(app) {
        const wins = open[app] ? open[app].wins : []
        const at = wins.findIndex(w => w.active && !w.minimized)
        if (!wins.length) call("startApp", app)
        else if (at < 0) activate(lastUsed(wins))
        else if (wins.length === 1) minimize(wins[0])
        else activate(wins[(at + 1) % wins.length])
    }

    // ---- menu ---------------------------------------------------------------------------------

    Component { id: menuType; PlasmaExtras.Menu { placement: PlasmaExtras.Menu.BottomPosedLeftAlignedPopup } }
    Component { id: menuItemType; PlasmaExtras.MenuItem {} }
    property var menu: null
    function showMenu(item, app) {
        if (menu) menu.destroy()
        menu = menuType.createObject(root, { visualParent: item })
        const add = (props, run) => {
            const m = menuItemType.createObject(menu, props)
            if (run) m.clicked.connect(run)
            menu.addMenuItem(m)
        }
        const wins = open[app] ? open[app].wins : []
        add({ text: i18n("New window") }, () => call("newWindow", app))
        // of several windows: the one a click brings to the front
        if (wins.length) add({ text: i18n("Close") }, () => close(lastUsed(wins)))
        if (wins.length > 1) {
            add({ separator: true })
            for (const w of wins)
                add({ text: (w.title || app).replace(/&/g, "&&"), checkable: true, checked: w.active }, () => activate(w))
        }
        menu.openRelative()
    }

    // ---- drawing ------------------------------------------------------------------------------

    Component {
        id: strip
        Item {
            id: rep
            // one device pixel, from the window's ratio (Screen reports 2 at 125 %)
            readonly property real px: 1 / (Window.window ? Window.window.devicePixelRatio : Screen.devicePixelRatio)
            function whole(logical) { return Math.round(logical / px) * px }
            readonly property real cell: whole(36)
            readonly property real lead: px                        // the fine line; the first icon has its own space
            readonly property real gap: whole(14)

            // Room up to "Search": it stands in the panel's middle. What does not fit is left out.
            property real room: 10000
            readonly property int cells: Math.max(0, Math.floor((room - lead) / cell))
            readonly property var fixedShown: root.fixed.slice(0, cells)
            readonly property int othersFit: Math.max(0, Math.floor((room - lead - gap - fixedShown.length * cell) / cell))
            readonly property var othersShown: root.others.slice(0, othersFit)

            Layout.preferredWidth: lead + fixedShown.length * cell + (othersShown.length ? gap + othersShown.length * cell : 0)
            Layout.minimumWidth: Layout.preferredWidth
            Layout.maximumWidth: Layout.preferredWidth
            Layout.fillHeight: true

            // The shift to the next whole device pixel and the room, again whenever something above moves.
            property point shift: Qt.point(0, 0)
            function align() {
                listen()
                const p = rep.mapToItem(null, 0, 0)
                const s = Qt.point(Math.round(p.x / px) * px - p.x, Math.round(p.y / px) * px - p.y)
                if (Math.abs(s.x - shift.x) > 0.001 || Math.abs(s.y - shift.y) > 0.001) shift = s
                const w = Window.window
                // Between here and the search field stands the panel's spacer. Plasma never makes it
                // narrower than the panel's inner height (28), plus 4 on both sides; if it had to,
                // "Search" would move off the middle.
                if (w) room = w.width / 2 - searchWidth() / 2 - (rep.height + 12) - p.x
            }
            // The search field's width (org.arndrath.rastersearch in the same panel); 260 if not found.
            function searchWidth() {
                for (let p = rep.parent; p; p = p.parent)
                    for (const c of p.children)
                        if (c.applet && c.applet.plasmoid && c.applet.plasmoid.pluginName === "org.arndrath.rastersearch")
                            return c.width
                return 260
            }
            onPxChanged: Qt.callLater(align)
            onHeightChanged: Qt.callLater(align)
            Connections {
                target: rep.Window.window
                function onWidthChanged() { Qt.callLater(rep.align) }
            }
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

            component AppIcon: Item {
                id: app
                property string appId
                property string icon
                property string name
                readonly property var wins: root.open[appId] ? root.open[appId].wins : []
                readonly property bool isActive: wins.some(w => w.active && !w.minimized)
                readonly property bool allMinimized: wins.length > 0 && wins.every(w => w.minimized)
                width: rep.cell
                height: rep.height
                Accessible.role: Accessible.Button
                Accessible.name: name

                Kirigami.Icon {
                    x: rep.whole((app.width - width) / 2)
                    y: rep.whole((app.height - height) / 2)
                    width: rep.whole(16); height: width
                    source: app.icon
                    isMask: true                     // YAMIS is monochrome; coloured by state
                    color: app.wins.length && !app.allMinimized ? root.topink : root.topmuted
                }
                // active: a solid line, 2 device px
                Rectangle {
                    visible: app.isActive
                    x: rep.whole((app.width - width) / 2)
                    y: rep.whole(rep.height) - 3 * rep.px
                    width: rep.whole(20); height: 2 * rep.px
                    color: root.topink
                    antialiasing: false
                }
                // all minimised: dots of 2 device px
                Row {
                    visible: app.allMinimized
                    x: rep.whole((app.width - width) / 2)
                    y: rep.whole(rep.height) - 3 * rep.px
                    spacing: 2 * rep.px
                    Repeater {
                        model: 6
                        Rectangle { width: 2 * rep.px; height: 2 * rep.px; color: root.topmuted; antialiasing: false }
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                    onEntered: { rep.tipFor = app; tip.rest(app) }
                    onExited: tip.leave(app)
                    onPressed: e => {
                        tip.leave(app)
                        if (e.button === Qt.RightButton) root.showMenu(app, app.appId)
                    }
                    onClicked: e => {
                        if (e.button === Qt.LeftButton) root.click(app.appId)
                        else if (e.button === Qt.MiddleButton) root.call("newWindow", app.appId)
                    }
                }
                Component.onDestruction: tip.leave(app)
            }

            Item {
                x: rep.shift.x; y: rep.shift.y
                width: parent.width; height: parent.height
                Rectangle {
                    y: rep.whole((rep.height - height) / 2)
                    width: rep.px; height: rep.whole(16)
                    color: root.topline
                    antialiasing: false
                }
                Repeater {
                    model: rep.fixedShown
                    AppIcon {
                        required property var modelData
                        required property int index
                        x: rep.lead + index * rep.cell
                        appId: modelData.app
                        name: modelData.name
                        icon: modelData.icon
                    }
                }
                Repeater {
                    model: rep.othersShown
                    AppIcon {
                        required property string modelData
                        required property int index
                        x: rep.lead + rep.fixedShown.length * rep.cell + rep.gap + index * rep.cell
                        appId: modelData
                        name: root.open[modelData] ? root.open[modelData].name : modelData
                        icon: root.icons[modelData] || ""
                    }
                }
            }

            property var tipFor: null
            Tip {
                id: tip
                head: rep.tipFor ? rep.tipFor.name : ""
                body: rep.tipFor ? rep.tipFor.wins.map(w => w.title).filter(t => t !== "").slice(0, 6).join("\n") : ""
            }
        }
    }
}
