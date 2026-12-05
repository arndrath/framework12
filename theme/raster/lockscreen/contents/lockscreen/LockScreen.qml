/*
    Raster lock screen: root item. kscreenlocker_greet loads this file as "lockscreenmainscript"
    of the Plasma shell package and looks for the properties below.

    Based on the Breeze lock screen of plasma-desktop (org.kde.plasma.desktop shell package):
    SPDX-FileCopyrightText: 2014 Aleix Pol Gonzalez <aleixpol@blue-systems.com>
    SPDX-FileCopyrightText: 2026 Arnd Rath
    SPDX-License-Identifier: GPL-2.0-or-later
*/

import QtQuick

Item {
    id: root
    property bool debug: false
    property string notification
    signal clearPassword()
    signal notificationRepeated()

    // These are magical properties that kscreenlocker looks for
    property bool viewVisible: false
    property bool locked: false

    implicitWidth: 800
    implicitHeight: 600

    // The lock screen wallpaper plays no part: Raster is opaque.
    Binding {
        target: typeof wallpaper !== "undefined" ? wallpaper : null
        property: "visible"
        value: false
        when: typeof wallpaper !== "undefined" && wallpaper !== null
    }

    LockScreenUi {
        anchors.fill: parent
    }
}
