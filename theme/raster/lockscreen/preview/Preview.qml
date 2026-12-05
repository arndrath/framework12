/*
    Preview of the Raster lock screen states without the greeter (no authentication):
    rest, typing, error, opening. Renders the same frame and password dots and saves PNGs.

      QT_QPA_PLATFORM=offscreen QT_SCALE_FACTOR=1.25 /usr/lib64/qt6/bin/qml preview/Preview.qml -- OUTDIR

    SPDX-FileCopyrightText: 2026 Arnd Rath
    SPDX-License-Identifier: GPL-2.0-or-later
*/
import QtQuick
import QtQuick.Window
import "../../frame"
import "../contents/lockscreen" as Lock

Window {
    id: win
    width: 1536; height: 960; visible: true; color: "black"
    readonly property string out: Qt.application.arguments[Qt.application.arguments.length - 1]

    property int count: 0
    property real lastKey: 0
    property string line: new Date().toLocaleTimeString(Qt.locale("de_DE"), "HH:mm") + " · "
                          + new Date().toLocaleDateString(Qt.locale("de_DE"), "dddd, d. MMMM")
    property color lineColor: frame.topmuted

    RasterFrame { id: frame; anchors.fill: parent; dialCount: win.count; snow: false; ambient: false }
    Text {
        transform: Translate { x: frame.doorOffset }
        font.family: "Glass TTY VT220"; font.pixelSize: Math.round(20 / frame.dpr)
        renderType: Text.NativeRendering; color: win.lineColor; text: win.line
        x: Math.round((frame.deviceWidth - width * frame.dpr) / 2) / frame.dpr
        y: Math.round((frame.cy + frame.radius + 2.5) * frame.step + .5 - implicitHeight * frame.dpr / 2) / frame.dpr
    }
    Lock.PasswordDots {
        transform: Translate { x: frame.doorOffset }
        frame: frame; row: frame.cy + frame.radius + 5
        count: frame.errorActive ? 7 : win.count; lastKey: win.lastKey; awake: true
    }

    function shot(name, next) {
        win.contentItem.grabToImage(r => { r.saveToFile(win.out + "/" + name + ".png"); next(); });
    }
    property var steps: [
        [1500, () => shot("1-rest", go)],
        [10,   () => { count = 7; lastKey = frame.now() - .3; count = 6; go(); }],
        [10,   () => { count = 7; lastKey = frame.now(); go(); }],
        [90,   () => shot("2-typing", go)],
        [300,  () => { frame.fail(); go(); }],
        [200,  () => shot("3-wind-up", go)],
        [500,  () => shot("4-jammed", go)],
        [900,  () => { count = 0; line = "Entsperren fehlgeschlagen"; lineColor = frame.sig; go(); }],
        [300,  () => shot("5-error-line", go)],
        [10,   () => { line = new Date().toLocaleTimeString(Qt.locale("de_DE"), "HH:mm") + " · Samstag, 5. Dezember"; lineColor = frame.topmuted; count = 9; frame.open(); go(); }],
        [600,  () => shot("6-turning", go)],
        [350,  () => shot("7-sliding", go)],
        [10,   () => Qt.quit()],
    ]
    property int i: 0
    function go() { const s = steps[i++]; t.interval = s[0]; t.fn = s[1]; t.start(); }
    Timer { id: t; property var fn; onTriggered: fn() }
    Component.onCompleted: go()
}
