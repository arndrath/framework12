/*
    Raster login wallpaper: the vault door of the lock screen without the wheel (the login form
    sits in the middle). A still picture: no twinkle, no snow, painted once per screen size.

    SPDX-FileCopyrightText: 2026 Arnd Rath
    SPDX-License-Identifier: GPL-2.0-or-later
*/

import QtQuick
import org.kde.plasma.plasmoid

WallpaperItem {
    id: root

    RasterFrame {
        anchors.fill: parent
        wheel: false
        ambient: false
        snow: false
    }
}
