// Raster rulers (Block 2): the top ruler of the Raster desktop. It lies on the desk
// (design system, principle 10) in the windows' tone: canvas ground #f4f4f2, ticks deskdot #c8c8c6 like the wallpaper
// dots, numbers and pointer mark muted #666666.
//
// Right under the top bar, 16 px thick (20 device px at 125 %: one step of the dot grid, so
// the paper's corner falls on whole device pixels). The left ruler and the corner top left are
// drawn by the left bar raster-left (theme/raster/left), in the same surface as the bar, so the
// ruler is fixed to it (Block 4). This program learns where they end (geometry() with a tall
// rectangle) and starts its scale right of them.
//
// Zero is the paper's corner, like on arndrath.com: the right edge of the left ruler. It moves
// with the left bar (the bar's width is a whole number of grid steps, so the ticks stay on the
// dots). The scale counts device pixels (1920 × 1200 on the Framework 12 at 125 %), so it lines
// up with the wallpaper grid, which is rendered in device pixels from the same corner: a tick
// every 10 device px, a dot every 20, a line at 0. Tick lengths (3/6/9), thickness (16), font
// and the pointer mark stay in logical px; the mark is snapped to the device pixel under the
// pointer. Every line is one device pixel wide.
//
// The ruler is two layer-shell surfaces:
//
//   reserve  bottom layer, exclusive zone 16 px, plain canvas. It takes the place: KWin arranges
//            the top layer first (top bar, the kitty side, raster-left with the left ruler) and
//            the bottom layer after it, so the reserve sits below the top bar, right of the left
//            ruler and ends at the right side when it is open. Windows end flush with it
//            (maximised ones by KWin, free ones are moved by the KWin script "raster").
//   face     top layer, no zone of its own, placed exactly over its reserve. It draws the scale
//            and the pointer mark, above windows and their shadows (which would darken the
//            bottom layer). It is hidden while a full-screen window is on the screen. The top
//            face always runs on to the right screen edge, also when the right side is open:
//            the ruler stays in the background and the side slides in over it (the KWin script
//            keeps the side above the faces). Ending it at the side would open a gap for as
//            long as the side is still sliding in. The same on the left: while the left bar is
//            open, the script reports the top reserve from the bar's left edge, so the top face
//            runs on under the bar. Its scale starts right of the left ruler, wherever that is:
//            next to the bar or at the edge (the corner follows the left ruler).
//
// A layer-shell client learns neither where KWin put it nor where the pointer is. The KWin
// script "raster" tells it over D-Bus (org.raster.Rulers): reserve geometry, pointer position,
// full screen. Pointer moves that stay on the same device pixel are dropped, and update() asks
// for a repaint on the next frame only: at most one paint per frame.

#include <QDBusConnection>
#include <QDBusInterface>
#include <QGuiApplication>
#include <QPainter>
#include <QRasterWindow>
#include <QScreen>
#include <QSettings>
#include <QStandardPaths>
#include <QTimer>

#include <LayerShellQt/Window>

#include <climits>
#include <cmath>
#include <functional>
#include <memory>

namespace {

constexpr int THICKNESS = 16;                       // logical px (20 device px at 125 %)
constexpr const char *SCREEN_NAME = "eDP-1";        // only the built-in screen for now
constexpr const char *SERVICE = "org.raster.Rulers";
constexpr const char *PATH = "/rulers";
constexpr double FIXED = 256.0;                     // D-Bus positions are in 1/256 px

// The rulers lie on the desk (design system, principle 10) in the windows' tone: canvas ground,
// ticks like the grid dots.
const QColor RULER_BG(0xf4, 0xf4, 0xf2);            // canvas, like the windows
const QColor RULER_TICK(0xc8, 0xc8, 0xc6);          // deskdot, like the wallpaper dots
const QColor RULER_NUM(0x66, 0x66, 0x66);           // muted
const QColor RULER_MARK(0x66, 0x66, 0x66);          // muted pointer mark, not black

bool debug() { static const bool d = qEnvironmentVariableIsSet("RASTER_RULERS_DEBUG"); return d; }

int tickLength(int l) { return l % 100 == 0 ? 9 : l % 50 == 0 ? 6 : 3; }

using LS = LayerShellQt::Window;

} // namespace

// The reserve: a canvas-coloured strip in the bottom layer that holds the exclusive zone.
class Reserve : public QRasterWindow
{
public:
    enum Edge { Top };

    Reserve(Edge edge, QScreen *screen)
    {
        setScreen(screen);
        setFlags(Qt::FramelessWindowHint | Qt::WindowDoesNotAcceptFocus);
        LS *ls = LS::get(this);
        ls->setScreen(screen);
        ls->setLayer(LS::LayerBottom);
        ls->setKeyboardInteractivity(LS::KeyboardInteractivityNone);
        Q_UNUSED(edge)
        // Namespace "dock": KWin's window type dock, like the panel. Only rasterslide animates
        // the ruler (up under the bar and down again); Scale and Fade take normal windows only.
        ls->setScope(QStringLiteral("dock"));
        ls->setExclusiveZone(THICKNESS);
        ls->setAnchors(LS::Anchors(LS::AnchorTop | LS::AnchorLeft | LS::AnchorRight));
        ls->setDesiredSize(QSize(0, THICKNESS));            // 0: as long as KWin allows
        resize(screen->geometry().width(), THICKNESS);
    }

protected:
    void paintEvent(QPaintEvent *) override
    {
        QPainter(this).fillRect(QRect(QPoint(), size()), RULER_BG);
    }
};

// The face: scale and pointer mark, in the top layer, exactly over its reserve.
class Face : public QRasterWindow
{
public:
    enum Edge { Top, Left };

    Face(Edge edge, QScreen *screen)
        : m_edge(edge)
    {
        setScreen(screen);
        setFlags(Qt::FramelessWindowHint | Qt::WindowDoesNotAcceptFocus);
        LS *ls = LS::get(this);
        ls->setScreen(screen);
        ls->setLayer(LS::LayerTop);
        ls->setKeyboardInteractivity(LS::KeyboardInteractivityNone);
        ls->setScope(QStringLiteral("dock"));               // window type dock, see Reserve
        ls->setExclusiveZone(-1);                           // ignore all zones, place by margins
        ls->setAnchors(LS::Anchors(LS::AnchorTop | LS::AnchorLeft));
    }

    // Place the face over its reserve. r: reserve geometry relative to the screen. The top face
    // runs on to the right screen edge, under the right side.
    void place(QRect r)
    {
        if (m_edge == Top) r.setRight(screen()->geometry().width() - 1);
        if (r == m_place) return;
        if (m_edge == Top && m_cornerEnd < 0) m_cornerEnd = r.x() + THICKNESS;
        m_place = r;
        LS *ls = LS::get(this);
        ls->setMargins(QMargins(r.x(), r.y(), 0, 0));
        ls->setDesiredSize(r.size());
        resize(r.size());
        m_markDevice = std::isnan(m_markPos) ? INT_MIN : device(m_markPos);
        update();
    }
    bool placed() const { return m_place.isValid(); }

    // Top face: where the empty corner ends (right edge of the left ruler in raster-left),
    // logical px from the screen edge. Left of it nothing is drawn: there is raster-left.
    void setCornerEnd(int x)
    {
        if (x == m_cornerEnd) return;
        m_cornerEnd = x;
        update();
    }

    // Pointer position along the ruler, in logical px from the screen edge; NaN: no mark.
    void setMark(qreal pos)
    {
        m_markPos = pos;
        const int d = std::isnan(pos) ? INT_MIN : device(pos);
        if (d == m_markDevice) return;                       // same pixel: nothing to paint
        m_markDevice = d;
        update();                                            // next frame, coalesced
    }

protected:
    void paintEvent(QPaintEvent *) override
    {
        const qreal dpr = devicePixelRatio();
        const QSize dev(std::ceil(width() * dpr), std::ceil(height() * dpr));
        if (m_cache.size() != dev || m_cacheDpr != dpr || m_cacheStart != start() || m_cacheCorner != cornerEnd()) rebuild(dev, dpr);

        QPainter p(this);
        p.setWorldTransform(QTransform::fromScale(1 / dpr, 1 / dpr));   // device pixels from here
        p.drawImage(0, 0, m_cache);

        if (m_markDevice == INT_MIN) return;
        if (m_edge == Top) {
            if (m_markDevice >= device(cornerEnd()) && m_markDevice < dev.width())   // not in the corner
                p.fillRect(m_markDevice, 0, 1, dev.height(), RULER_MARK);
        } else if (m_markDevice >= 0 && m_markDevice < dev.height()) {
            p.fillRect(0, m_markDevice, dev.width(), 1, RULER_MARK);
        }
    }

private:
    // Where the ruler starts, from the screen edge along its axis.
    qreal start() const { return m_edge == Top ? m_place.x() : m_place.y(); }
    int cornerEnd() const { return m_cornerEnd >= 0 ? m_cornerEnd : int(start()) + THICKNESS; }

    // Logical position from the screen edge -> device pixel in this surface. KWin rounds the
    // surface origin to a device pixel; a position covers the device pixel it starts in.
    int device(qreal pos) const
    {
        const qreal dpr = devicePixelRatio();
        return int(std::floor(pos * dpr)) - qRound(start() * dpr);
    }

    void rebuild(const QSize &dev, qreal dpr)
    {
        m_cache = QImage(dev, QImage::Format_RGB32);
        m_cache.fill(RULER_BG);
        m_cacheDpr = dpr;
        m_cacheStart = start();
        m_cacheCorner = cornerEnd();

        QPainter p(&m_cache);
        QFont font(QStringLiteral("IBM Plex Mono"));
        font.setPixelSize(qRound(7.0 * 96 / 72 * dpr));     // 7 pt
        font.setHintingPreference(QFont::PreferNoHinting);
        p.setFont(font);
        p.setPen(RULER_NUM);
        const QFontMetrics fm(font);

        const int gap = qRound(2 * dpr);                     // number <-> long tick
        // Numbers stay clear of the short ticks: their baseline is 1 px above them.
        const int baseline = (m_edge == Top ? dev.height() : dev.width()) - qRound(tickLength(10) * dpr) - qRound(1 * dpr);

        // v: device pixel from the paper's corner (zero); at: device pixel in this surface. KWin
        // puts the surface origin on the device pixel qRound(start * dpr).
        const int origin = qRound(start() * dpr);
        const int zero = qRound(cornerEnd() * dpr);                  // the corner ends here: 0
        const int length = m_edge == Top ? dev.width() : dev.height();
        for (int v = 0; zero + v < origin + length; v += 10) {      // left of zero: the corner, empty
            const int l = zero + v;
            if (l < origin) continue;
            const int at = l - origin;
            const int len = qRound(tickLength(v) * dpr);           // length in logical px
            if (m_edge == Top) p.fillRect(at, dev.height() - len, 1, len, RULER_TICK);
            else p.fillRect(dev.width() - len, at, len, 1, RULER_TICK);

            if (v % 100) continue;
            const QString text = QString::number(v);
            if (m_edge == Top) {
                p.drawText(at + 1 + gap, baseline, text);
            } else {                                         // reads upwards, ends at the tick
                p.save();
                p.translate(baseline, at + 1 + gap + fm.horizontalAdvance(text));
                p.rotate(-90);
                p.drawText(0, 0, text);
                p.restore();
            }
        }
        if (debug()) qInfo("raster-rulers: %s face %dx%d dev, dpr %.2f, start %.1f", m_edge == Top ? "top" : "left",
                           dev.width(), dev.height(), dpr, m_cacheStart);
    }

    const Edge m_edge;
    QRect m_place;
    QImage m_cache;
    qreal m_cacheDpr = 0;
    qreal m_cacheStart = -1;
    int m_cacheCorner = -1;
    int m_cornerEnd = -1;
    qreal m_markPos = NAN;
    int m_markDevice = INT_MIN;
};

class Rulers : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.raster.Rulers")

public:
    Rulers()
        : m_settings(QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + QStringLiteral("/rasterrulersrc"),
                     QSettings::IniFormat)
    {
        m_enabled = m_settings.value(QStringLiteral("Rulers/Enabled"), true).toBool();

        auto bus = QDBusConnection::sessionBus();
        QDBusInterface tablet(QStringLiteral("org.kde.KWin"), QStringLiteral("/org/kde/KWin"),
                              QStringLiteral("org.kde.KWin.TabletModeManager"), bus);
        m_tablet = tablet.property("tabletMode").toBool();
        bus.connect(QStringLiteral("org.kde.KWin"), QStringLiteral("/org/kde/KWin"), QStringLiteral("org.kde.KWin.TabletModeManager"),
                    QStringLiteral("tabletModeChanged"), this, SLOT(tabletModeChanged(bool)));

        // Screens come and go (second screen, lid): look again once Qt has settled.
        auto later = [this] { QTimer::singleShot(0, this, &Rulers::apply); };
        connect(qGuiApp, &QGuiApplication::screenAdded, this, later);
        connect(qGuiApp, &QGuiApplication::screenRemoved, this, later);

        apply();
    }

    // From the KWin script. Positions are global logical coordinates in 1/256 px (like
    // wl_fixed): KWin's callDBus sends whole JS numbers as int32 and others as double, so the
    // script always sends integers and the signature never changes.
public Q_SLOTS:
    // Pointer position.
    Q_SCRIPTABLE void cursor(int x, int y)
    {
        if (!m_topFace) return;
        const double fx = x / FIXED, fy = y / FIXED;
        const QRect g = m_screen->geometry();
        const bool inside = fx >= g.x() && fx < g.x() + g.width() && fy >= g.y() && fy < g.y() + g.height();
        m_topFace->setMark(inside ? fx - g.x() : NAN);
        Q_UNUSED(fy)
    }

    // Where KWin placed the reserve (wide), or where the left ruler in raster-left is (tall):
    // the top ruler's empty corner ends at its right edge.
    Q_SCRIPTABLE void geometry(int x, int y, int w, int h)
    {
        if (!m_topFace) return;
        const QRect g = m_screen->geometry();
        const QRect r(qRound(x / FIXED) - g.x(), qRound(y / FIXED) - g.y(), qRound(w / FIXED), qRound(h / FIXED));
        if (r.width() > r.height()) m_topFace->place(r);
        else m_topFace->setCornerEnd(r.x() + r.width());
        showFaces();
    }

    // A full-screen window is on the screen (non-zero) or not: hide or show the faces. The
    // reserves are in the bottom layer and covered anyway.
    Q_SCRIPTABLE void fullScreen(int on)
    {
        m_fullScreen = on != 0;
        showFaces();
    }

    Q_SCRIPTABLE void toggle() { setEnabled(!m_enabled); }

    // Tests only: as if KWin's tablet mode changed (raster-left's tabletTest passes it on).
    Q_SCRIPTABLE void tabletTest(bool on) { tabletModeChanged(on); }

    Q_SCRIPTABLE void setEnabled(bool on)
    {
        if (on == m_enabled) return;
        m_enabled = on;
        m_settings.setValue(QStringLiteral("Rulers/Enabled"), on);   // survives a new login
        m_settings.sync();
        apply();
    }

    Q_SCRIPTABLE bool enabled() const { return m_enabled; }
    Q_SCRIPTABLE bool visible() const { return m_topFace && m_topFace->isVisible(); }

private Q_SLOTS:
    void tabletModeChanged(bool on)
    {
        m_tablet = on;
        apply();
    }

private:
    static QScreen *builtInScreen()
    {
        for (QScreen *s : QGuiApplication::screens())
            if (s->name() == QLatin1String(SCREEN_NAME)) return s;
        return nullptr;
    }

    void showFaces()
    {
        if (m_topFace) m_topFace->setVisible(m_topFace->placed() && !m_fullScreen);
    }

    void apply()
    {
        QScreen *s = builtInScreen();
        const bool want = m_enabled && !m_tablet && s;
        if (debug()) qInfo("raster-rulers: enabled %d, tablet %d, screen %s", m_enabled, m_tablet, s ? "yes" : "no");

        if (m_topReserve && (!want || m_screen != s)) {
            m_topFace.reset();
            m_topReserve.reset();
            m_screen = nullptr;
        }
        if (!want || m_topReserve) return;

        // The face waits for the KWin script to say where the reserve is (geometry).
        m_screen = s;
        m_topFace = std::make_unique<Face>(Face::Top, s);
        m_topReserve = std::make_unique<Reserve>(Reserve::Top, s);
        m_topReserve->show();
    }

    QSettings m_settings;
    bool m_enabled = true;
    bool m_tablet = false;
    bool m_fullScreen = false;
    QScreen *m_screen = nullptr;
    std::unique_ptr<Reserve> m_topReserve;
    std::unique_ptr<Face> m_topFace;
};

int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    QGuiApplication::setDesktopFileName(QStringLiteral("raster-rulers"));
    app.setQuitOnLastWindowClosed(false);

    auto bus = QDBusConnection::sessionBus();
    if (!bus.registerService(QLatin1String(SERVICE))) {
        qWarning("raster-rulers: already running (%s is taken)", SERVICE);
        return 0;
    }
    Rulers rulers;
    bus.registerObject(QLatin1String(PATH), &rulers, QDBusConnection::ExportScriptableSlots);
    return app.exec();
}

#include "main.moc"
