// Raster Left: content of the left bar. It is frame (black); entries in Glass TTY, labels in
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
    readonly property color ink: "#f2f2f2"       // text in the frame
    readonly property color quiet: "#8a8a8a"
    readonly property color quieter: "#5a5a5a"
    readonly property color line: "#262626"
    readonly property int pad: 16
    readonly property int rowHeight: 28
    readonly property string entryFont: "Glass TTY VT220"   // pixel font, sharp at 16 logical px (20 device px)
    readonly property string labelFont: "IBM Plex Mono"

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
        color: root.quieter
        font.family: root.labelFont
        font.pixelSize: 10
        font.letterSpacing: 0.5
        font.capitalization: Font.AllUppercase
    }

    // One entry: a word in Glass TTY, a hint on the right that fades in on hover.
    component Entry: Item {
        id: entry
        property alias text: word.text
        property string hint: ""
        property bool active: false
        property bool minimized: false
        readonly property bool hovered: mouse.containsMouse
        signal clicked(int button)
        width: parent ? parent.width : 0
        height: root.rowHeight

        // Marker on the left edge: solid = active, dotted = there but not visible (minimised).
        Rectangle {
            visible: entry.active
            x: 0; width: 2; height: parent.height
            color: root.ink
        }
        Column {
            visible: entry.minimized && !entry.active
            x: 0; spacing: 2
            anchors.verticalCenter: parent.verticalCenter
            Repeater {
                model: Math.floor(root.rowHeight / 4)
                Rectangle { width: 2; height: 2; color: root.quiet }
            }
        }
        Text {
            id: word
            anchors { left: parent.left; leftMargin: root.pad; right: hintText.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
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

            // 1. Tools
            Label { x: root.pad; height: root.rowHeight; verticalAlignment: Text.AlignVCenter; text: "Werkzeuge" }
            Repeater {
                model: rasterLeft.tools
                delegate: Entry {
                    required property var modelData
                    text: modelData.label
                    hint: tasks.count >= 0 && root.taskOf(modelData.app) >= 0 ? "wechseln" : "starten"
                    onClicked: {
                        const i = root.taskOf(modelData.app)
                        if (i >= 0) tasks.requestActivate(tasks.index(i, 0))
                        else rasterLeft.launch(modelData.app)
                    }
                }
            }

            Item { width: 1; height: root.pad }

            // 2. Running programs
            Label { x: root.pad; height: root.rowHeight; verticalAlignment: Text.AlignVCenter; text: "Programme" }
            Repeater {
                model: tasks
                delegate: Column {
                    id: task
                    required property var model
                    required property int index
                    width: column.width

                    Entry {
                        id: row
                        text: task.model.display
                        hint: task.model.AppName || ""
                        active: task.model.IsActive === true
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
            text: "Meta+Backspace · 3 Finger →"
            opacity: barHover.hovered ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Kirigami.Units.shortDuration } }
        }
    }
}
