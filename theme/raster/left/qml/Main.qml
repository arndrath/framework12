// Raster Left: the whole surface. Open: the bar and the left ruler at its right edge; closed:
// the ruler alone at the screen edge (main.cpp makes the surface as wide as what is shown).
// The ruler sits on a device pixel (x = the bar's width, y 0), so it is drawn 1:1.
import QtQuick
import org.raster.left as RL

Item {
    id: main

    Bar {
        width: rasterLeft.barWidth
        height: parent.height
        visible: rasterLeft.open
    }

    RL.Ruler {
        x: rasterLeft.open ? rasterLeft.barWidth : 0
        width: deviceWidth                 // whole device pixels: drawn 1:1
        height: parent.height
        visible: rasterLeft.rulers
        origin: rasterLeft.surfaceY
        mark: rasterLeft.markY
        blank: rasterLeft.fullScreen
        paperFrom: rasterLeft.paperFrom          // where the preview column is: one sheet with it
        paperTo: rasterLeft.paperTo
    }
}
