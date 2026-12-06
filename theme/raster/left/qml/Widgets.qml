// Raster Left: widgets under "Windows". Simple functions, so a window need not be looked for.
//
// Frame like the other entries: black, no boxes, no white blocks; only a cover or a picture is
// light. Text in the bar's type scale (Glass TTY 16 px), small print IBM Plex Mono 10 px
// capitals, quiet. Red only for an error that needs attention now.
//
//   label "Widgets"   right click (also on a widget or the free part of the bar): show or
//                     hide each widget. A widget with nothing to show (no player, no
//                     transfers) is not there at all; none: no label either.
//   a widget          drag it up or down to change the order
// Order and hidden ones: ~/.config/rasterleftrc, [Widgets] Order / Hidden (rasterLeft.widgets).
//
// Widgets:
//   media    the player KDE would pick (MPRIS, any player: music, video, Firefox): small cover,
//            title, artist and source, previous / play-pause / next, the position as a fine
//            line. Click on the title: the player to the front. Hover: position / length.
//   transfers  KDE's running jobs: copies and moves in Dolphin, KIO downloads, KDE Connect
//            files (from the panel icon, which reads them inside plasmashell). Per transfer the
//            file, under it percent · done / total · speed, the progress as a fine line. Click:
//            the destination folder. A failed one: its small print in red until Plasma lets it
//            go. Nothing running (or no panel icon): the widget is not there.
//            Firefox downloads (*.part in the download folder, rasterLeft.downloads): name,
//            size so far, speed; no percent (the total is not on disk), the line without a
//            done part. A .part KIO writes for a job already listed is not shown twice.
//
// "bar" is Bar.qml (colours, sizes, menu); "rasterLeft" the C++ object.
import QtQuick
import org.kde.kirigami as Kirigami
import org.kde.plasma.private.mpris as Mpris

Column {
    id: widgets
    required property Item bar
    width: parent ? parent.width : 0

    readonly property var names: ({ media: i18n("Media"), transfers: i18n("Transfers") })
    readonly property var shownList: rasterLeft.widgets.filter(w => w.shown)

    // right click: show or hide each widget
    function menuFor(item) {
        bar.openMenu(item, rasterLeft.widgets.map(w => ({
            text: (w.shown ? i18n("Hide %1", names[w.id]) : i18n("Show %1", names[w.id])),
            run: () => rasterLeft.setWidgetShown(w.id, !w.shown)
        })))
    }

    // ---- pieces -------------------------------------------------------------------------------
    component Small: Text {
        color: widgets.bar.quieter
        font.family: widgets.bar.labelFont
        font.pixelSize: widgets.bar.labelSize
        font.letterSpacing: 0.5
        font.capitalization: Font.AllUppercase
        elide: Text.ElideRight
    }
    // a YAMIS icon as a button: topmuted, topink on hover, topquiet when it cannot be used
    component IconButton: Kirigami.Icon {
        id: button
        signal clicked()
        property bool usable: true
        width: widgets.bar.iconSize; height: widgets.bar.iconSize
        isMask: true
        color: !usable ? widgets.bar.quieter : buttonArea.containsMouse ? widgets.bar.ink : widgets.bar.quiet
        MouseArea {
            id: buttonArea
            anchors.fill: parent; anchors.margins: -4
            hoverEnabled: true
            enabled: button.usable
            onClicked: button.clicked()
        }
    }

    // ---- label --------------------------------------------------------------------------------
    Item {
        id: label
        visible: widgetColumn.height > 0
        width: parent.width; height: widgets.bar.rowHeight
        property alias mouseArea: labelArea
        Text {
            x: widgets.bar.pad; anchors.verticalCenter: parent.verticalCenter
            text: i18n("Widgets")
            color: widgets.bar.quiet
            font.family: widgets.bar.labelFont
            font.pixelSize: widgets.bar.labelSize
            font.letterSpacing: 0.5
            font.capitalization: Font.AllUppercase
        }
        MouseArea {
            id: labelArea
            anchors.fill: parent
            acceptedButtons: Qt.RightButton
            onClicked: widgets.menuFor(label)
        }
    }

    // ---- the widgets, in their order; drag to reorder -----------------------------------------
    QtObject {
        id: widgetDrag
        property string id: ""
        property real dy: 0
        property real pressY: 0
        property bool moved: false
        function press(wid, area, e) { id = wid; moved = false; dy = 0; pressY = area.mapToItem(widgets, e.x, e.y).y }
        function move(area, e) {
            if (!id) return
            const y = area.mapToItem(widgets, e.x, e.y).y
            if (!moved && Math.abs(y - pressY) < 6) return
            moved = true
            dy = y - pressY
        }
        function release(area, e) {
            if (moved) {
                // the place among the shown widgets, by the middle of each
                const list = widgets.shownList.map(w => w.id)
                const from = list.indexOf(id)
                const y = area.mapToItem(widgetColumn, e.x, e.y).y
                let to = 0
                for (let i = 0; i < widgetRepeater.count; ++i) {
                    const it = widgetRepeater.itemAt(i)
                    if (it && y > it.y + it.height / 2) to = i + 1
                }
                if (to > from) to -= 1
                to = Math.max(0, Math.min(list.length - 1, to))
                rasterLeft.moveWidget(id, rasterLeft.widgets.findIndex(w => w.id === list[to]))
            }
            id = ""; moved = false; dy = 0
        }
    }

    Column {
        id: widgetColumn
        width: parent.width
        Repeater {
            id: widgetRepeater
            model: widgets.shownList
            delegate: Item {
                id: holder
                required property var modelData
                width: widgetColumn.width
                // only with something to show
                visible: !!loader.item && loader.item.present === true
                height: visible ? loader.height : 0
                readonly property bool lifted: widgetDrag.moved && widgetDrag.id === modelData.id
                z: lifted ? 2 : 1
                opacity: lifted ? 0.6 : 1
                transform: Translate { y: holder.lifted ? widgetDrag.dy : 0 }
                property alias mouseArea: holderArea

                // under the widget's own buttons: press and drag to reorder, right click: menu
                MouseArea {
                    id: holderArea
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onPressed: e => { if (e.button === Qt.LeftButton) widgetDrag.press(holder.modelData.id, holderArea, e) }
                    onPositionChanged: e => { if (pressed) widgetDrag.move(holderArea, e) }
                    onReleased: e => { if (e.button === Qt.LeftButton) widgetDrag.release(holderArea, e) }
                    onClicked: e => { if (e.button === Qt.RightButton) widgets.menuFor(holder) }
                }
                Loader {
                    id: loader
                    width: parent.width
                    sourceComponent: holder.modelData.id === "media" ? media
                                   : holder.modelData.id === "transfers" ? transfers : null
                }
            }
        }
    }

    // ---- transfers ----------------------------------------------------------------------------
    Component {
        id: transfers
        Column {
            id: t
            width: widgets.width
            // running or paused, and failed ones Plasma still shows; finished ones go
            readonly property var jobs: rasterLeft.transfers.filter(j => j.state === 1 || j.state === 2 || (j.error && !j.done))
            // the name a job shows (also used to leave out KIO's own .part files)
            function nameOf(j) {
                if (j.name) return j.name
                const src = decodeURIComponent(String(j.source || "")).replace(/\/+$/, "")
                return src.slice(src.lastIndexOf("/") + 1)
            }
            readonly property var list: {
                const names = jobs.map(j => nameOf(j))
                return jobs.concat(rasterLeft.downloads.filter(d => names.indexOf(d.name) < 0))
            }
            readonly property bool present: list.length > 0
            Repeater {
                model: t.list
                delegate: Item {
                    id: job
                    required property var modelData
                    readonly property var j: modelData
                    readonly property bool failed: !!j.error
                    readonly property bool known: j.total > 0 || j.percent > 0     // a .part: only how much so far
                    readonly property real share: j.total > 0 ? Math.min(1, j.processed / j.total) : Math.min(1, (j.percent || 0) / 100)
                    width: t.width
                    height: 3 * widgets.bar.unit           // title, small print, line

                    // the file: the source's name, or what the job calls itself
                    function fileName() {
                        return j.files > 1 ? i18np("%1 file", "%1 files", j.files) : (t.nameOf(j) || j.summary || j.app)
                    }
                    function size(b) { return Qt.locale().formattedDataSize(b, 1, Locale.DataSizeTraditionalFormat) }

                    MouseArea {
                        id: jobArea
                        anchors { fill: parent; leftMargin: widgets.bar.pad; rightMargin: widgets.bar.pad }
                        hoverEnabled: true
                        cursorShape: job.j.dest ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: if (job.j.dest) rasterLeft.openFolderOf(job.j.dest)
                    }
                    Text {
                        x: widgets.bar.pad; y: 7
                        width: parent.width - 2 * widgets.bar.pad
                        text: job.fileName()
                        color: jobArea.containsMouse ? widgets.bar.ink : widgets.bar.quiet
                        font.family: widgets.bar.entryFont
                        font.pixelSize: widgets.bar.entrySize
                        elide: Text.ElideMiddle
                    }
                    Small {
                        x: widgets.bar.pad; y: 26
                        width: parent.width - 2 * widgets.bar.pad
                        color: job.failed ? "#d71921" : widgets.bar.quieter
                        text: job.failed ? [i18n("Failed"), job.j.app].filter(x => !!x).join(" · ")
                            : [job.j.state === 2 ? i18n("Paused") : "",
                               job.known ? Math.round(job.share * 100) + " %" : "",
                               job.j.total > 0 ? job.size(job.j.processed) + " / " + job.size(job.j.total)
                                   : !job.known && job.j.processed > 0 ? job.size(job.j.processed) : "",
                               job.j.state === 1 && job.j.speed > 0 ? i18n("%1/s", job.size(job.j.speed)) : ""].filter(x => !!x).join(" · ")
                    }
                    // the progress: a fine line, done part topink while it runs
                    Item {
                        id: jobLine
                        visible: !job.failed
                        x: widgets.bar.pad; y: 43
                        width: parent.width - 2 * widgets.bar.pad
                        readonly property real px: 1 / widgets.bar.dpr
                        height: px
                        Rectangle { width: parent.width; height: jobLine.px; color: widgets.bar.line }
                        Rectangle {
                            width: Math.round(parent.width * job.share * widgets.bar.dpr) / widgets.bar.dpr
                            height: jobLine.px
                            color: job.j.state === 1 ? widgets.bar.ink : widgets.bar.quiet
                        }
                    }
                }
            }
        }
    }

    // ---- media --------------------------------------------------------------------------------
    Component {
        id: media
        Item {
            id: m
            width: widgets.width
            height: 8 + 32 + 24
            readonly property bool present: !!player

            Mpris.Mpris2Model { id: mpris }
            readonly property var player: mpris.currentPlayer
            readonly property bool playing: !!player && player.playbackStatus === Mpris.PlaybackStatus.Playing
            readonly property string source: player ? (rasterLeft.appName(player.desktopEntry) || player.identity) : ""
            HoverHandler { id: hover }

            // MPRIS does not send the position while playing: ask once a second, like Plasma
            Timer {
                running: m.playing && rasterLeft.open
                interval: 1000
                repeat: true
                onTriggered: m.player.updatePosition()
            }

            // cover, and next to it title and small print, close together
            Item {
                visible: !!m.player
                y: 8
                width: parent.width; height: 32
                Rectangle {
                    id: cover
                    x: widgets.bar.pad
                    width: 32; height: 32
                    color: widgets.bar.line                   // until the picture is there
                    Image {
                        anchors.fill: parent
                        source: m.player ? m.player.artUrl : ""
                        fillMode: Image.PreserveAspectCrop
                        sourceSize: Qt.size(64, 64)
                        asynchronous: true
                    }
                }
                MouseArea {
                    id: title
                    anchors { left: cover.right; leftMargin: widgets.bar.unit; right: parent.right; rightMargin: widgets.bar.pad
                              top: parent.top; bottom: parent.bottom }
                    hoverEnabled: true
                    cursorShape: m.player && m.player.canRaise ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: if (m.player && m.player.canRaise) m.player.Raise()
                    Text {
                        width: parent.width
                        y: -1
                        text: m.player ? (m.player.track || m.source) : ""
                        color: title.containsMouse || m.playing ? widgets.bar.ink : widgets.bar.quiet
                        font.family: widgets.bar.entryFont
                        font.pixelSize: widgets.bar.entrySize
                        elide: Text.ElideMiddle
                    }
                    Small {
                        width: parent.width
                        y: 19
                        text: !m.player ? ""
                              : hover.hovered && m.player.length > 0 ? m.clock(m.player.position) + " / " + m.clock(m.player.length)
                              : [m.player.artist, m.source].filter(x => !!x).join(" · ")
                    }
                }
            }

            // previous / play-pause / next under the text, then the position line
            Item {
                visible: !!m.player
                y: 8 + 32
                width: parent.width; height: 24
                Row {
                    id: controls
                    x: widgets.bar.pad + 32 + widgets.bar.unit
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: widgets.bar.unit
                    IconButton {
                        source: "media-skip-backward"
                        usable: !!m.player && m.player.canGoPrevious
                        onClicked: m.player.Previous()
                    }
                    IconButton {
                        source: m.playing ? "media-playback-pause" : "media-playback-start"
                        usable: !!m.player && (m.playing ? m.player.canPause : m.player.canPlay)
                        onClicked: m.player.PlayPause()
                    }
                    IconButton {
                        source: "media-skip-forward"
                        usable: !!m.player && m.player.canGoNext
                        onClicked: m.player.Next()
                    }
                }
                Item {
                    id: line
                    visible: !!m.player && m.player.length > 0
                    anchors { left: controls.right; leftMargin: widgets.bar.unit; right: parent.right; rightMargin: widgets.bar.pad
                              verticalCenter: parent.verticalCenter }
                    readonly property real px: 1 / widgets.bar.dpr
                    height: px
                    Rectangle { width: parent.width; height: line.px; color: widgets.bar.line }
                    Rectangle {
                        width: !m.player || m.player.length <= 0 ? 0
                               : Math.round(parent.width * Math.min(1, m.player.position / m.player.length) * widgets.bar.dpr) / widgets.bar.dpr
                        height: line.px
                        color: m.playing ? widgets.bar.ink : widgets.bar.quiet
                    }
                }
            }

            function clock(us) {                         // microseconds -> m:ss
                const s = Math.max(0, Math.floor(us / 1e6))
                return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0")
            }
        }
    }
}
