// Raster Left: groups of windows (stage 1 of a "fractal window manager": a group is a room).
//
// Under "Windows" windows can be put together in groups. A click on a group shows its windows
// (back from minimised, at their old place and size, in their order) and minimises every other
// normal window on this virtual desktop; a click on the same group brings back the state from
// before, a click on another group switches straight to it ("before" stays the state before the
// first group). A group without a window on this desktop: the bar goes to the desktop of its
// window in front and shows it there. Pinned windows always stay. Windows that open while a group
// is shown join it; a dialog goes where its main window is. A window is in one group at most;
// an empty group goes.
//
// Groups belong to no desktop; what is shown (and the state before) is kept per desktop. All is
// kept by raster-left for the session (rasterLeft.groups, $XDG_RUNTIME_DIR/raster-left/
// groups.json): it survives a restart of the bar or the KWin script. Windows are KWin's ids, the
// same as in the stack. The KWin script does the minimising, bringing back, restacking and
// going to a desktop (rasterLeft.requestWindows, the way new orders go too).
//
// Data: {groups: [{id, name, windows: [window ids]}], shown: {desktop id: {group, before}},
// next}. before = {visible: [ids not minimised], order: [ids top first], active: id}.
// In tablet mode groups rest: no new windows join, nothing is shown or restored.
import QtQuick
import org.kde.taskmanager as TaskManager

QtObject {
    id: groups
    required property Item bar

    readonly property var store: rasterLeft.groups
    readonly property var list: store.groups || []
    readonly property var shownMap: store.shown || ({})

    property TaskManager.VirtualDesktopInfo desks: TaskManager.VirtualDesktopInfo {}
    readonly property string desktop: String(desks.currentDesktop || "")
    // the group shown on this desktop, or ""
    readonly property string shown: (shownMap[desktop] || {}).group || ""
    // window id -> group id
    readonly property var groupOf: {
        const m = {}
        for (const g of list) for (const w of g.windows) m[w] = g.id
        return m
    }

    function find(gid) { return list.find(g => g.id === gid) || null }
    function win(id) { return bar.wins.find(w => w.id === id) || null }
    function onDesktop(w, d) { return w.allDesktops || w.desktops.indexOf(d) >= 0 }
    function pinned(id) { return rasterLeft.pins.indexOf(id) >= 0 }
    // the windows of a group that are there, front first (KWin's stack; minimised ones keep their place)
    function members(g) {
        const stack = rasterLeft.stack
        const place = w => { const p = stack.indexOf(w.id); return p < 0 ? 1e4 : p }
        return g.windows.map(win).filter(w => !!w).sort((a, b) => place(a) - place(b))
    }

    // ---- changing ----------------------------------------------------------------------------

    function copy() { return JSON.parse(JSON.stringify({ groups: list, shown: shownMap, next: store.next || 1 })) }
    function save(s) {
        s.groups = s.groups.filter(g => g.windows.length > 0)            // an empty group goes
        const alive = s.groups.map(g => g.id)
        for (const d of Object.keys(s.shown)) if (alive.indexOf(s.shown[d].group) < 0) delete s.shown[d]
        rasterLeft.setGroups(s)
    }
    function take(s, wid) { for (const g of s.groups) g.windows = g.windows.filter(w => w !== wid) }

    function newGroup(wid) {
        const w = win(wid)
        if (!w) return
        const s = copy()
        take(s, wid)
        s.groups.push({ id: "g" + s.next, name: w.appName || bar.shortTitle(w.title, ""), windows: [wid] })
        s.next += 1
        save(s)
    }
    function addTo(wid, gid) {
        const s = copy()
        const g = s.groups.find(g => g.id === gid)
        if (!g || g.windows.indexOf(wid) >= 0) return
        take(s, wid)
        g.windows.push(wid)
        save(s)
    }
    function removeFrom(wid) {
        const s = copy()
        take(s, wid)
        save(s)
    }
    function rename(gid, name) {
        name = (name || "").trim()
        const s = copy()
        const g = s.groups.find(g => g.id === gid)
        if (!g || !name || g.name === name) return
        g.name = name
        save(s)
    }
    // The group goes; its windows stay open as they are.
    function dissolve(gid) {
        const s = copy()
        s.groups = s.groups.filter(g => g.id !== gid)
        save(s)
    }

    // ---- showing -----------------------------------------------------------------------------

    // The state of a desktop, to come back to.
    function snapshot(d) {
        const here = bar.wins.filter(w => onDesktop(w, d))
        const active = here.find(w => w.active)
        return { visible: here.filter(w => !w.minimized).map(w => w.id),
                 order: rasterLeft.stack.filter(id => here.some(w => w.id === id)),
                 active: active ? active.id : "" }
    }

    function show(gid) {
        if (rasterLeft.tablet) return
        const g = find(gid)
        if (!g) return
        const all = members(g)
        if (!all.length) return
        let d = desktop
        let here = all.filter(w => onDesktop(w, d))
        if (!here.length) {                       // none here: to the desktop of the one in front
            d = all[0].desktops[0] || desktop
            here = all.filter(w => onDesktop(w, d))
        }
        const s = copy()
        const st = s.shown[d]
        if (st && st.group === gid) {
            if (d === desktop) { restore(); return }
            rasterLeft.requestWindows({ desktop: d })    // shown there already: only go there
            return
        }
        const others = bar.wins.filter(w => onDesktop(w, d) && !w.minimized && g.windows.indexOf(w.id) < 0 && !pinned(w.id))
        rasterLeft.requestWindows({ desktop: d !== desktop ? d : "",
                                    unminimize: here.filter(w => w.minimized).map(w => w.id),
                                    order: here.map(w => w.id),
                                    minimize: others.map(w => w.id),
                                    activate: here[0].id })
        s.shown[d] = { group: gid, before: st ? st.before : snapshot(d) }
        save(s)
    }

    // Back to the state before the first group was shown on this desktop.
    function restore() {
        if (rasterLeft.tablet) return
        const s = copy()
        const st = s.shown[desktop]
        if (!st) return
        const b = st.before
        const there = id => !!win(id)
        const visible = b.visible.filter(there)
        const now = bar.wins.filter(w => onDesktop(w, desktop))
        rasterLeft.requestWindows({ unminimize: visible.filter(id => win(id).minimized),
                                    order: b.order.filter(there),
                                    minimize: now.filter(w => !w.minimized && visible.indexOf(w.id) < 0 && !pinned(w.id)).map(w => w.id),
                                    activate: visible.indexOf(b.active) >= 0 ? b.active : "" })
        delete s.shown[desktop]
        save(s)
    }

    // ---- new windows and dialogs --------------------------------------------------------------

    // Windows there when the bar starts (or before the task model has filled) are not new.
    property var known: ({})
    property bool settled: false
    property Timer settle: Timer { interval: 2000; running: true; onTriggered: groups.settled = true }

    // After every change of the window list (Bar.refresh).
    function update() {
        const wins = bar.wins
        const fresh = settled ? wins.filter(w => !known[w.id]) : []
        const k = {}
        for (const w of wins) k[w.id] = true
        known = k
        if (!list.length) return
        const of = groupOf
        const want = {}                           // window id -> group id
        // new while a group is shown on its desktop: into that group
        if (!rasterLeft.tablet) {
            for (const w of fresh) {
                if (of[w.id]) continue
                for (const d of Object.keys(shownMap)) if (onDesktop(w, d)) { want[w.id] = shownMap[d].group; break }
            }
        }
        // a dialog goes where its main window is
        const parents = rasterLeft.parents
        for (const w of wins) {
            const main = parents[w.id]
            if (!main || !win(main)) continue
            const g = want[main] || of[main] || ""
            if ((want[w.id] || of[w.id] || "") !== g) want[w.id] = g
        }
        const ids = Object.keys(want)
        if (!ids.length) return
        const s = copy()
        for (const id of ids) {
            take(s, id)
            const g = s.groups.find(g => g.id === want[id])
            if (g) g.windows.push(id)
        }
        save(s)
    }
    readonly property Connections parentsWatch: Connections {
        target: rasterLeft
        function onParentsChanged() { Qt.callLater(groups.update) }
    }

    // ---- tests (rasterLeft.groupTest) -------------------------------------------------------
    readonly property Connections tests: Connections {
        target: rasterLeft
        function onGroupTestRequested(action, arg) {
            const a = arg.split(" ")
            if (action === "new") groups.newGroup(a[0])
            else if (action === "add") groups.addTo(a[0], a[1])
            else if (action === "remove") groups.removeFrom(a[0])
            else if (action === "show") groups.show(a[0])
            else if (action === "rename") groups.rename(a[0], a.slice(1).join(" "))
            else if (action === "dissolve") groups.dissolve(a[0])
            else if (action === "edit") bar.startRename(a[0])
        }
    }
}
