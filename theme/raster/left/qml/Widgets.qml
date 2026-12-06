// Raster Left: widgets at the bottom of the bar (PR B, in place of the stash).
//
// Frame like the rest of the bar: black, no boxes, two type sizes (Glass TTY 16 px for entries,
// IBM Plex Mono 10 px capitals for labels and small print), hints only on hover. A widget shows
// only when it has something to show.
//
//   Media      the player KDE would pick (MPRIS, the same model as Plasma's media controller):
//              music and video, also from Firefox. Cover, title, artist; previous, play/pause,
//              next; a fine line for the position. Click on the title: the player comes to
//              the front.
//   Downloads  the newest files in the Downloads folder; one that is still loading (.part,
//              .crdownload) says so and grows. Click: open it; drag it out into a program or
//              Dolphin; right click: show it in its folder. Click on the label: the folder.
//
// "bar" is Bar.qml (colours, sizes, menu); "rasterLeft" the C++ object.
import QtQuick
import Qt.labs.folderlistmodel
import org.kde.kirigami as Kirigami
import org.kde.plasma.private.mpris as Mpris

Column {
    id: widgets
    required property Item bar
    width: parent ? parent.width : 0

    component Caption: Text {
        color: widgets.bar.quiet
        font.family: widgets.bar.labelFont
        font.pixelSize: widgets.bar.labelSize
        font.letterSpacing: 0.5
        font.capitalization: Font.AllUppercase
    }
    component Small: Text {
        color: widgets.bar.quieter
        font.family: widgets.bar.labelFont
        font.pixelSize: widgets.bar.labelSize
        font.letterSpacing: 0.5
        font.capitalization: Font.AllUppercase
        elide: Text.ElideRight
    }
    // a YAMIS icon as a button: topmuted, topink on hover
    component IconButton: Kirigami.Icon {
        id: button
        signal clicked()
        property bool enabledHere: true
        width: widgets.bar.iconSize; height: widgets.bar.iconSize
        isMask: true
        color: !enabledHere ? widgets.bar.quieter : area.containsMouse ? widgets.bar.ink : widgets.bar.quiet
        MouseArea {
            id: area
            anchors.fill: parent; anchors.margins: -6
            hoverEnabled: true
            enabled: button.enabledHere
            onClicked: button.clicked()
        }
    }

    // ---- media --------------------------------------------------------------------------------

    Mpris.Mpris2Model { id: mpris }
    readonly property var player: mpris.currentPlayer
    readonly property bool playing: player && player.playbackStatus === Mpris.PlaybackStatus.Playing

    // MPRIS does not send the position while playing: ask once a second, like Plasma does
    Timer {
        running: widgets.playing && rasterLeft.open
        interval: 1000
        repeat: true
        onTriggered: widgets.player.updatePosition()
    }

    Item {
        id: media
        visible: widgets.player !== null && widgets.player !== undefined && (widgets.player.track || widgets.player.identity)
        width: parent.width
        height: visible ? mediaColumn.height + widgets.bar.pad : 0
        HoverHandler { id: mediaHover }

        Column {
            id: mediaColumn
            width: parent.width

            Item {                               // label; on hover the player's name and the time
                width: parent.width; height: widgets.bar.rowHeight
                Caption { x: widgets.bar.pad; anchors.verticalCenter: parent.verticalCenter; text: i18n("Media") }
                Small {
                    anchors { right: parent.right; rightMargin: widgets.bar.pad; verticalCenter: parent.verticalCenter }
                    visible: mediaHover.hovered && widgets.player
                    text: !widgets.player ? "" : widgets.player.length > 0
                          ? widgets.clock(widgets.player.position) + " / " + widgets.clock(widgets.player.length)
                          : widgets.player.identity
                }
            }

            Item {                               // cover, title, artist
                width: parent.width; height: 48
                Item {
                    id: cover
                    x: widgets.bar.pad
                    width: 48; height: 48
                    visible: art.status === Image.Ready
                    Image {
                        id: art
                        anchors.fill: parent
                        source: widgets.player ? widgets.player.artUrl : ""
                        fillMode: Image.PreserveAspectCrop
                        sourceSize: Qt.size(96, 96)
                        asynchronous: true
                    }
                }
                MouseArea {
                    id: titleArea
                    anchors { left: cover.visible ? cover.right : parent.left; leftMargin: cover.visible ? widgets.bar.unit : widgets.bar.pad
                              right: parent.right; rightMargin: widgets.bar.pad; top: parent.top; bottom: parent.bottom }
                    hoverEnabled: true
                    cursorShape: widgets.player && widgets.player.canRaise ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: if (widgets.player && widgets.player.canRaise) widgets.player.Raise()
                    Text {
                        width: parent.width
                        y: 6
                        text: widgets.player ? (widgets.player.track || widgets.player.identity) : ""
                        color: titleArea.containsMouse || widgets.playing ? widgets.bar.ink : widgets.bar.quiet
                        font.family: widgets.bar.entryFont
                        font.pixelSize: widgets.bar.entrySize
                        elide: Text.ElideMiddle
                    }
                    Small {
                        width: parent.width
                        y: 30
                        text: widgets.player ? (widgets.player.artist || widgets.player.album || widgets.player.identity) : ""
                    }
                }
            }

            Item {                               // controls and the position line
                width: parent.width; height: widgets.bar.rowHeight
                Row {
                    x: widgets.bar.pad
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: widgets.bar.unit
                    IconButton {
                        source: "media-skip-backward"
                        enabledHere: widgets.player && widgets.player.canGoPrevious
                        onClicked: widgets.player.Previous()
                    }
                    IconButton {
                        source: widgets.playing ? "media-playback-pause" : "media-playback-start"
                        enabledHere: widgets.player && (widgets.playing ? widgets.player.canPause : widgets.player.canPlay)
                        onClicked: widgets.player.PlayPause()
                    }
                    IconButton {
                        source: "media-skip-forward"
                        enabledHere: widgets.player && widgets.player.canGoNext
                        onClicked: widgets.player.Next()
                    }
                }
                // position: a fine line, the played part solid
                Item {
                    id: track
                    visible: widgets.player && widgets.player.length > 0
                    anchors { left: parent.left; leftMargin: widgets.bar.pad + 3 * widgets.bar.iconSize + 3 * widgets.bar.unit
                              right: parent.right; rightMargin: widgets.bar.pad; verticalCenter: parent.verticalCenter }
                    height: 1
                    readonly property real px: 1 / widgets.bar.dpr
                    Rectangle { width: parent.width; height: track.px; color: widgets.bar.line }
                    Rectangle {
                        width: widgets.player && widgets.player.length > 0
                               ? Math.round(parent.width * Math.min(1, widgets.player.position / widgets.player.length) * widgets.bar.dpr) / widgets.bar.dpr : 0
                        height: track.px
                        color: widgets.playing ? widgets.bar.ink : widgets.bar.quiet
                    }
                }
            }
        }
    }

    function clock(us) {                         // microseconds -> m:ss
        const s = Math.max(0, Math.floor(us / 1e6))
        return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0")
    }

    // ---- downloads ----------------------------------------------------------------------------

    FolderListModel {
        id: folder
        folder: rasterLeft.downloadsUrl
        showDirs: false
        showHidden: false
        sortField: FolderListModel.Time            // newest first
        nameFilters: ["*"]
    }
    readonly property int shown: 3
    // The newest files; a download still loading (Firefox: name.part next to an empty name;
    // Chromium: name.crdownload) shows once, as loading.
    readonly property var recent: {
        const out = [], loading = {}
        for (let i = 0; i < folder.count; ++i) {
            const name = folder.get(i, "fileName")
            const m = /^(.*)\.(part|crdownload)$/.exec(name)
            if (m) loading[m[1]] = true
        }
        for (let i = 0; i < folder.count && out.length < shown; ++i) {
            const name = folder.get(i, "fileName")
            const m = /^(.*)\.(part|crdownload)$/.exec(name)
            const base = m ? m[1] : name
            if (!m && loading[base]) continue                  // the empty placeholder
            out.push({ name: base, loading: !!m, url: String(folder.get(i, "fileUrl")),
                       size: folder.get(i, "fileSize"), modified: folder.get(i, "fileModified") })
        }
        return out
    }
    // ages refresh once a minute
    property date now: new Date()
    Timer { running: rasterLeft.open; interval: 60000; repeat: true; onTriggered: widgets.now = new Date() }

    function size(bytes) {
        const units = ["B", "KB", "MB", "GB"]
        let v = bytes, u = 0
        while (v >= 1000 && u < units.length - 1) { v /= 1000; ++u }
        return (u === 0 ? String(v) : Number(v).toLocaleString(Qt.locale(), "f", v < 10 ? 1 : 0)) + " " + units[u]
    }
    function age(d) {
        const min = Math.floor((now - d) / 60000)
        if (min < 1) return i18n("now")
        if (min < 60) return i18n("%1 min", min)
        if (min < 60 * 24) return i18n("%1 h", Math.floor(min / 60))
        return i18n("%1 d", Math.floor(min / 60 / 24))
    }

    Item {
        id: downloads
        visible: widgets.recent.length > 0
        width: parent.width
        height: visible ? downloadsColumn.height + widgets.bar.pad / 2 : 0

        Column {
            id: downloadsColumn
            width: parent.width

            Item {                               // label; click: the folder
                width: parent.width; height: widgets.bar.rowHeight
                Caption {
                    id: downloadsLabel
                    x: widgets.bar.pad; anchors.verticalCenter: parent.verticalCenter
                    text: i18n("Downloads")
                    color: labelArea.containsMouse ? widgets.bar.ink : widgets.bar.quiet
                    MouseArea {
                        id: labelArea
                        anchors.fill: parent; anchors.margins: -6
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Qt.openUrlExternally(rasterLeft.downloadsUrl)
                    }
                }
            }

            Repeater {
                model: widgets.recent
                delegate: Item {
                    id: file
                    required property var modelData
                    width: downloadsColumn.width
                    height: 40
                    property alias mouseArea: fileArea
                    Text {
                        x: widgets.bar.pad; y: 2
                        width: parent.width - 2 * widgets.bar.pad
                        text: file.modelData.name
                        color: fileArea.containsMouse ? widgets.bar.ink : widgets.bar.quiet
                        font.family: widgets.bar.entryFont
                        font.pixelSize: widgets.bar.entrySize
                        elide: Text.ElideMiddle          // the ending stays
                    }
                    Small {
                        x: widgets.bar.pad; y: 22
                        width: parent.width - 2 * widgets.bar.pad
                        text: file.modelData.loading
                              ? i18n("Loading") + " · " + widgets.size(file.modelData.size)
                              : widgets.size(file.modelData.size) + " · " + widgets.age(file.modelData.modified)
                        color: file.modelData.loading ? widgets.bar.quiet : widgets.bar.quieter
                    }
                    MouseArea {
                        id: fileArea
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        enabled: !file.modelData.loading
                        cursorShape: Qt.PointingHandCursor
                        drag.target: dragProxy
                        onClicked: e => {
                            if (e.button === Qt.RightButton)
                                widgets.bar.openMenu(file, [{ text: i18n("Show in folder"), run: () => rasterLeft.showInFolder(file.modelData.url) }])
                            else Qt.openUrlExternally(file.modelData.url)
                        }
                    }
                    // drag the file out of the bar (into a program, Dolphin, a mail)
                    Item {
                        id: dragProxy
                        width: 1; height: 1
                        Drag.active: fileArea.drag.active
                        Drag.dragType: Drag.Automatic
                        Drag.supportedActions: Qt.CopyAction
                        Drag.mimeData: ({ "text/uri-list": file.modelData.url })
                    }
                }
            }
        }
    }
}
