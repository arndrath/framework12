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
#include <QQuickItem>
#include <QQuickWindow>
#include <QSGSimpleTextureNode>
#include <QSGTexture>

#include <climits>
#include <cmath>

// Drawn into an image of whole device pixels and shown 1:1 (nearest, no scaling): the item is
// exactly as wide as that image, ceil(14 × dpr) device px (18 at 125 %, 14.4 logical px), so
// nothing is stretched to 17.5 px and blurred. The surface ends where it ends; what lies past
// its edge is cut by KWin, as with raster-rulers.
class RulerItem : public QQuickItem
{
    Q_OBJECT
    // Where the surface's top is, logical px from the screen's top edge (from the KWin script).
    Q_PROPERTY(qreal origin READ origin WRITE setOrigin NOTIFY changed)
    // Pointer position, logical px from the screen's top edge; NaN: no mark.
    Q_PROPERTY(qreal mark READ mark WRITE setMark NOTIFY changed)
    // Only black (a full-screen window is up): like raster-rulers, which hides its face then.
    Q_PROPERTY(bool blank READ blank WRITE setBlank NOTIFY changed)
    // A light section (paper) from..to, logical px in this item: where the preview column is.
    Q_PROPERTY(qreal paperFrom READ paperFrom WRITE setPaperFrom NOTIFY changed)
    Q_PROPERTY(qreal paperTo READ paperTo WRITE setPaperTo NOTIFY changed)
    // Width in logical px that covers whole device pixels (set the item's width to it).
    Q_PROPERTY(qreal deviceWidth READ deviceWidth NOTIFY changed)

public:
    static constexpr int THICKNESS = 14;            // logical px, like raster-rulers

    explicit RulerItem(QQuickItem *parent = nullptr)
        : QQuickItem(parent)
    {
        setFlag(ItemHasContents, true);
        connect(this, &QQuickItem::windowChanged, this, [this] { m_cache = {}; update(); Q_EMIT changed(); });
        connect(this, &QQuickItem::heightChanged, this, [this] { update(); });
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
    qreal paperFrom() const { return m_paperFrom; }
    void setPaperFrom(qreal y) { if (y != m_paperFrom) { m_paperFrom = y; update(); Q_EMIT changed(); } }
    qreal paperTo() const { return m_paperTo; }
    void setPaperTo(qreal y) { if (y != m_paperTo) { m_paperTo = y; update(); Q_EMIT changed(); } }
    qreal deviceWidth() const { const qreal dpr = ratio(); return std::ceil(THICKNESS * dpr) / dpr; }

protected:
    void itemChange(ItemChange change, const ItemChangeData &data) override
    {
        if (change == ItemDevicePixelRatioHasChanged) { m_cache = {}; update(); Q_EMIT changed(); }
        QQuickItem::itemChange(change, data);
    }

    QSGNode *updatePaintNode(QSGNode *old, UpdatePaintNodeData *) override
    {
        auto *node = static_cast<QSGSimpleTextureNode *>(old);
        if (!window() || width() <= 0 || height() <= 0) { delete node; return nullptr; }
        const qreal dpr = ratio();
        const QSize dev(std::ceil(THICKNESS * dpr), std::ceil(height() * dpr));
        if (m_cache.size() != dev || m_cacheDpr != dpr) {
            m_cache = draw(dev, dpr, DARK);
            m_paper = draw(dev, dpr, PAPER);
            m_cacheDpr = dpr;
        }

        QImage img = m_cache;
        if (m_blank) { img.fill(Qt::black); }
        else {
            // the paper section: rows of the light drawing, no blend at its ends
            const int from = qBound(0, qRound(m_paperFrom * dpr), dev.height());
            const int to = qBound(0, qRound(m_paperTo * dpr), dev.height());
            const bool onPaper = m_markDevice >= from && m_markDevice < to;
            QPainter p(&img);
            if (to > from) p.drawImage(QPoint(0, from), m_paper, QRect(0, from, dev.width(), to - from));
            if (m_markDevice != INT_MIN && m_markDevice >= corner(dpr) && m_markDevice < dev.height())
                p.fillRect(0, m_markDevice, dev.width(), 1, onPaper ? PAPER.mark : DARK.mark);
        }
        if (!node) {
            node = new QSGSimpleTextureNode;
            node->setOwnsTexture(true);
            node->setFiltering(QSGTexture::Nearest);
        }
        node->setTexture(window()->createTextureFromImage(img));
        node->setRect(0, 0, dev.width() / dpr, dev.height() / dpr);
        return node;
    }

Q_SIGNALS:
    void changed();

private:
    qreal ratio() const { return window() ? window()->effectiveDevicePixelRatio() : 1.0; }

    // Logical position from the screen's top -> device pixel in this item. KWin puts the surface
    // origin on the device pixel qRound(origin * dpr); a position covers the pixel it starts in.
    int device(qreal pos) const
    {
        const qreal dpr = ratio();
        return int(std::floor(pos * dpr)) - qRound(m_origin * dpr);
    }
    int corner(qreal dpr) const { return qRound(THICKNESS * dpr); }

    struct Colours { QColor ground, tick, number, mark; };
    static inline const Colours DARK { Qt::black, QColor(0x26, 0x26, 0x26), QColor(0x5a, 0x5a, 0x5a), QColor(0xf2, 0xf2, 0xf2) };
    static inline const Colours PAPER { QColor(0xf4, 0xf4, 0xf2), QColor(0xdc, 0xdc, 0xdc), QColor(0x66, 0x66, 0x66), QColor(0x11, 0x11, 0x11) };

    static int tickLength(int l) { return l % 100 == 0 ? 9 : l % 50 == 0 ? 6 : 3; }

    // The same drawing as raster-rulers' left face had (theme/raster/rulers, Face::rebuild).
    QImage draw(const QSize &dev, qreal dpr, const Colours &c) const
    {
        QImage img(dev, QImage::Format_RGB32);
        img.fill(c.ground);

        QPainter p(&img);
        QFont font(QStringLiteral("IBM Plex Mono"));
        font.setPixelSize(qRound(7.0 * 96 / 72 * dpr));     // 7 pt
        font.setHintingPreference(QFont::PreferNoHinting);
        p.setFont(font);
        p.setPen(c.number);
        const QFontMetrics fm(font);

        const int gap = qRound(2 * dpr);                     // number <-> long tick
        // Numbers stay clear of the short ticks: their baseline is 1 px left of them.
        const int baseline = dev.width() - qRound(tickLength(10) * dpr) - qRound(1 * dpr);
        const int origin = qRound(m_origin * dpr);           // device px from the screen's top
        const int first = origin + corner(dpr);              // below the corner
        for (int l = (first + 9) / 10 * 10; l < origin + dev.height(); l += 10) {
            const int at = l - origin;
            const int len = qRound(tickLength(l) * dpr);
            p.fillRect(dev.width() - len, at, len, 1, c.tick);
            if (l % 100) continue;
            const QString text = QString::number(l);
            p.save();                                        // reads upwards, ends at the tick
            p.translate(baseline, at + 1 + gap + fm.horizontalAdvance(text));
            p.rotate(-90);
            p.drawText(0, 0, text);
            p.restore();
        }
        return img;
    }

    qreal m_origin = 0;
    qreal m_mark = NAN;
    int m_markDevice = INT_MIN;
    bool m_blank = false;
    qreal m_paperFrom = 0, m_paperTo = 0;
    QImage m_cache, m_paper;
    qreal m_cacheDpr = 0;
};
