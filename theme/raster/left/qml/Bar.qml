// Raster Left: content of the left bar. Texts in English, translated with KI18n (po/).
// It is frame (black); entries in Glass TTY, labels in
// IBM Plex Mono capitals. No boxes, corners 0, hints only on hover.
//
// "rasterLeft" is the C++ object (main.cpp): open, barWidth, tools, launch().
import QtQuick
import org.kde.kirigami as Kirigami
import org.kde.taskmanager as TaskManager
import org.kde.pipewire as PipeWire

Rectangle {
    id: root
    color: "#000000"

    // Raster tokens
    readonly property color ink: "#f2f2f2"       // text in the frame (topink)
    readonly property color quiet: "#8a8a8a"     // topmuted
    readonly property color quieter: "#5a5a5a"
    readonly property color line: "#262626"
    readonly property int pad: 16
    readonly property int rowHeight: 28
    readonly property string entryFont: "Glass TTY VT220"   // pixel font, sharp at 16 logical px (20 device px)
    readonly property string labelFont: "IBM Plex Mono"
    readonly property int iconSize: 16

    // Reduced motion: Kirigami's durations follow the global animation speed (0 at "Instant").
    readonly property int slideDuration: Kirigami.Units.longDuration
    readonly property bool animate: slideDuration > 1

    // The window entry that is active now (a delegate in the list), or null.
    property Item activeTask: null

    // Fine line on the right edge, towards the paper.
    Rectangle {
        anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
        width: 1
        color: root.line
        z: 10
    }

    TaskManager.TasksModel {
        id: tasks
        groupMode: TaskManager.TasksModel.GroupDisabled
        sortMode: TaskManager.TasksModel.SortManual
        filterByScreen: false
        filterByVirtualDesktop: false
        filterByActivity: false
    }

    // First window of a program, or -1.
    function taskOf(app) {
        for (let i = 0; i < tasks.count; ++i) {
            const idx = tasks.index(i, 0)
            if (tasks.data(idx, TaskManager.AbstractTasksModel.AppId) === app) return i
        }
        return -1
    }

    component Label: Text {
        color: root.quiet
        font.family: root.labelFont
        font.pixelSize: 10
        font.letterSpacing: 0.5
        font.capitalization: Font.AllUppercase
    }

    // One entry: an optional program icon, a word in Glass TTY, a hint on the right that fades in
    // on hover. The active line is not part of the entry: it is one line for the whole list that
    // glides to the active entry (activeLine below).
    component Entry: Item {
        id: entry
        property alias text: word.text
        property string icon: ""
        property string hint: ""
        property bool active: false
        property bool minimized: false
        readonly property bool hovered: mouse.containsMouse
        signal clicked(int button)
        width: parent ? parent.width : 0
        height: root.rowHeight

        // Marker on the left edge: dotted = there but not visible (minimised).
        Column {
            visible: entry.minimized && !entry.active
            x: 0; spacing: 2
            anchors.verticalCenter: parent.verticalCenter
            Repeater {
                model: Math.floor(root.rowHeight / 4)
                Rectangle { width: 2; height: 2; color: root.quiet }
            }
        }
        Kirigami.Icon {
            id: glyph
            visible: entry.icon !== ""
            anchors { left: parent.left; leftMargin: root.pad; verticalCenter: parent.verticalCenter }
            width: visible ? root.iconSize : 0; height: root.iconSize
            source: entry.icon
            // YAMIS is monochrome (ColorScheme-Text). Outside Plasma's own theme it would take the
            // paper scheme's dark text colour, so it is coloured like the word next to it.
            isMask: true
            color: word.color
        }
        Text {
            id: word
            anchors { left: glyph.right; leftMargin: glyph.visible ? 8 : 0; right: hintText.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
            color: entry.hovered || entry.active ? root.ink : root.quiet
            font.family: root.entryFont
            font.pixelSize: 16
            elide: Text.ElideMiddle          // long names: shortened in the middle, the end stays
        }
        Label {
            id: hintText
            anchors { right: parent.right; rightMargin: root.pad; verticalCenter: parent.verticalCenter }
            text: entry.hint
            width: entry.hovered && text ? implicitWidth : 0
            opacity: entry.hovered ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Kirigami.Units.shortDuration } }
        }
        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
            onClicked: e => entry.clicked(e.button)
        }
    }

    Flickable {
        id: flick
        anchors { fill: parent; topMargin: root.pad; bottomMargin: footer.height }
        contentHeight: column.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: column
            width: flick.width
            spacing: 0

            // 1. Tools, without a label, like the top entries in Claude's sidebar
            Repeater {
                model: rasterLeft.tools
                delegate: Entry {
                    required property var modelData
                    text: modelData.label
                    icon: modelData.icon || ""
                    hint: tasks.count >= 0 && root.taskOf(modelData.app) >= 0 ? i18n("switch") : i18n("start")
                    onClicked: {
                        const i = root.taskOf(modelData.app)
                        if (i >= 0) tasks.requestActivate(tasks.index(i, 0))
                        else rasterLeft.launch(modelData.app)
                    }
                }
            }

            Item { width: 1; height: root.pad }

            // 2. Open windows
            Label { x: root.pad; height: root.rowHeight; verticalAlignment: Text.AlignVCenter; text: i18n("Windows") }
            Repeater {
                model: tasks
                delegate: Column {
                    id: task
                    required property var model
                    required property int index
                    width: column.width

                    // Tell the list which entry is active. Losing it is checked a moment later:
                    // the new window may report itself after the old one let go, and the line
                    // must glide from the old entry, not vanish in between.
                    readonly property bool isActive: model.IsActive === true
                    onIsActiveChanged: {
                        if (isActive) root.activeTask = task
                        else Qt.callLater(() => { if (root.activeTask === task && !task.isActive) root.activeTask = null })
                    }
                    Component.onCompleted: if (isActive) root.activeTask = task
                    Component.onDestruction: if (root.activeTask === task) root.activeTask = null

                    Entry {
                        id: row
                        text: task.model.display
                        hint: task.model.AppName || ""
                        active: task.isActive
                        minimized: task.model.IsMinimized === true
                        onClicked: button => {
                            const idx = tasks.index(task.index, 0)
                            if (button === Qt.MiddleButton) tasks.requestClose(idx)
                            else if (task.model.IsActive && !task.model.IsMinimized) tasks.requestToggleMinimized(idx)
                            else tasks.requestActivate(idx)
                        }
                    }

                    // Live preview on hover, only while the bar is open: the stream ends as soon
                    // as the pointer leaves or the bar closes.
                    Timer { id: dwell; interval: 400; running: row.hovered }
                    Loader {
                        active: rasterLeft.open && (previewTest || (row.hovered && !dwell.running))
                        visible: active
                        width: parent.width
                        sourceComponent: Item {
                            width: task.width
                            height: 140 + root.pad / 2
                            TaskManager.ScreencastingRequest {
                                id: request
                                uuid: task.model.WinIdList && task.model.WinIdList.length ? task.model.WinIdList[0] : ""
                            }
                            PipeWire.PipeWireSourceItem {
                                x: root.pad; width: parent.width - 2 * root.pad; height: 140
                                nodeId: request.nodeId
                                visible: nodeId > 0          // not "ready": it only gets ready while visible
                            }
                        }
                    }
                }
            }
        }

        // The active line: solid, on the left edge of the active window entry. When another
        // window becomes active it glides there on the y axis. It appears in place (no glide
        // from where an earlier one was), and jumps under reduced motion.
        Rectangle {
            id: activeLine                               // in the flickable's content, like column (y 0)
            x: 0; width: 2; height: root.rowHeight
            color: root.ink
            visible: root.activeTask !== null
            readonly property real target: root.activeTask ? root.activeTask.y : -1
            property bool placed: false                  // false: the next place is taken at once
            onTargetChanged: {
                if (target < 0) { placed = false; return }
                if (placed && root.animate) {
                    slide.to = target
                    slide.restart()                      // from where it is now, also mid-way
                } else {
                    slide.stop()
                    y = target
                    placed = true
                }
            }
            NumberAnimation on y { id: slide; running: false; duration: root.slideDuration; easing.type: Easing.OutCubic }
        }
    }

    // Hint at the bottom, only while the pointer is over the bar.
    HoverHandler { id: barHover }
    Item {
        id: footer
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: root.rowHeight + root.pad / 2
        Label {
            x: root.pad
            anchors.verticalCenter: parent.verticalCenter
            text: i18n("Meta+Backspace · 3 fingers →")
            opacity: barHover.hovered ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Kirigami.Units.shortDuration } }
        }
    }
}
