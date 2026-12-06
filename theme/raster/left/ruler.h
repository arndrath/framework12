// Raster Left: the left ruler, drawn in the same surface as the bar (Block 4, point 12).
//
// The same scale as raster-rulers (theme/raster/rulers): it counts device pixels from the
// screen's top edge, a tick every 10 device px (lengths 3/6/9 logical px for 10/50/100), a
// number every 100 in IBM Plex Mono 7 pt reading upwards, every line one device pixel wide,
// ticks topline, numbers topquiet, the pointer mark topink. The first 14 logical px from the
// surface's top are the corner top left: empty, black (the top ruler starts right of it).
//
// It paints into a texture of exactly its size in device pixels and must sit on a device pixel
// (QML: x of the bar's width, y 0), so nothing is scaled or blurred.
#pragma once

#include <QFont>
#include <QFontMetrics>
#include <QImage>
#include <QPainter>
#include <QQuickPaintedItem>
#include <QQuickWindow>

#include <climits>
#include <cmath>

class RulerItem : public QQuickPaintedItem
{
    Q_OBJECT
    // Where the surface's top is, logical px from the screen's top edge (from the KWin script).
    Q_PROPERTY(qreal origin READ origin WRITE setOrigin NOTIFY changed)
    // Pointer position, logical px from the screen's top edge; NaN: no mark.
    Q_PROPERTY(qreal mark READ mark WRITE setMark NOTIFY changed)
    // Only black (a full-screen window is up): like raster-rulers, which hides its face then.
    Q_PROPERTY(bool blank READ blank WRITE setBlank NOTIFY changed)

public:
    static constexpr int THICKNESS = 14;            // logical px, like raster-rulers

    explicit RulerItem(QQuickItem *parent = nullptr)
        : QQuickPaintedItem(parent)
    {
        setAntialiasing(false);
        setSmooth(false);
        setFillColor(Qt::black);
        connect(this, &QQuickItem::windowChanged, this, [this] { fitTexture(); });
        connect(this, &QQuickItem::widthChanged, this, [this] { fitTexture(); });
        connect(this, &QQuickItem::heightChanged, this, [this] { fitTexture(); });
    }

    qreal origin() const { return m_origin; }
    void setOrigin(qreal y) { if (y != m_origin) { m_origin = y; m_cache = {}; update(); Q_EMIT changed(); } }
    qreal mark() const { return m_mark; }
    void setMark(qreal y)
    {
        const int d = std::isnan(y) ? INT_MIN : device(y);
        m_mark = y;
        if (d == m_markDevice) return;              // same device pixel: nothing to paint
        m_markDevice = d;
        update();                                   // next frame, coalesced
    }
    bool blank() const { return m_blank; }
    void setBlank(bool on) { if (on != m_blank) { m_blank = on; update(); Q_EMIT changed(); } }

    void paint(QPainter *p) override
    {
        const qreal dpr = ratio();
        const QSize dev(std::ceil(width() * dpr), std::ceil(height() * dpr));
        p->resetTransform();                       // device pixels from here
        p->fillRect(QRect(QPoint(), dev), Qt::black);
        if (m_blank) return;
        if (m_cache.size() != dev || m_cacheDpr != dpr) rebuild(dev, dpr);
        p->drawImage(0, 0, m_cache);
        if (m_markDevice != INT_MIN && m_markDevice >= corner(dpr) && m_markDevice < dev.height())
            p->fillRect(0, m_markDevice, dev.width(), 1, QColor(0xf2, 0xf2, 0xf2));   // topink
    }

Q_SIGNALS:
    void changed();

private:
    qreal ratio() const { return window() ? window()->effectiveDevicePixelRatio() : 1.0; }

    // The texture is exactly as many device pixels as the item covers.
    void fitTexture()
    {
        const qreal dpr = ratio();
        setTextureSize(QSize(std::ceil(width() * dpr), std::ceil(height() * dpr)));
        m_cache = {};
        update();
    }

    // Logical position from the screen's top -> device pixel in this item. KWin puts the surface
    // origin on the device pixel qRound(origin * dpr); a position covers the pixel it starts in.
    int device(qreal pos) const
    {
        const qreal dpr = ratio();
        return int(std::floor(pos * dpr)) - qRound(m_origin * dpr);
    }
    int corner(qreal dpr) const { return qRound(THICKNESS * dpr); }

    static int tickLength(int l) { return l % 100 == 0 ? 9 : l % 50 == 0 ? 6 : 3; }

    void rebuild(const QSize &dev, qreal dpr)
    {
        m_cache = QImage(dev, QImage::Format_RGB32);
        m_cache.fill(Qt::black);
        m_cacheDpr = dpr;

        QPainter p(&m_cache);
        QFont font(QStringLiteral("IBM Plex Mono"));
        font.setPixelSize(qRound(7.0 * 96 / 72 * dpr));     // 7 pt
        font.setHintingPreference(QFont::PreferNoHinting);
        p.setFont(font);
        p.setPen(QColor(0x5a, 0x5a, 0x5a));                 // topquiet
        const QFontMetrics fm(font);

        const int gap = qRound(2 * dpr);                     // number <-> long tick
        const int baseline = dev.width() - qRound(tickLength(10) * dpr) - qRound(1 * dpr);
        const int origin = qRound(m_origin * dpr);           // device px from the screen's top
        const int first = origin + corner(dpr);              // below the corner
        for (int l = (first + 9) / 10 * 10; l < origin + dev.height(); l += 10) {
            const int at = l - origin;
            const int len = qRound(tickLength(l) * dpr);
            p.fillRect(dev.width() - len, at, len, 1, QColor(0x26, 0x26, 0x26));   // topline
            if (l % 100) continue;
            const QString text = QString::number(l);
            p.save();                                        // reads upwards, ends at the tick
            p.translate(baseline, at + 1 + gap + fm.horizontalAdvance(text));
            p.rotate(-90);
            p.drawText(0, 0, text);
            p.restore();
        }
    }

    qreal m_origin = 0;
    qreal m_mark = NAN;
    int m_markDevice = INT_MIN;
    bool m_blank = false;
    QImage m_cache;
    qreal m_cacheDpr = 0;
};
