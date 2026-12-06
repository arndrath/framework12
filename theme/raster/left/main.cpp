// Raster Left: the left bar of the Raster desktop (Block 4, PR A).
//
// A layer-shell surface on the left edge of eDP-1, below the top bar, down to the bottom edge.
// Open, it reserves its width (exclusive zone); closed, it is gone: no strip, no zone. The
// window is hidden (its surface destroyed) when the bar closes and shown again when it opens,
// like the kitty side on the right. KWin sees a window come and go; the KWin script "raster"
// makes room for it and the effect "rasterslide" slides it in and out.
//
// The content is QML (qml/Main.qml): the bar (qml/Bar.qml: tools, running programs, live
// previews only while the bar is open) and the left ruler at its right edge (ruler.h). The
// ruler lives in the same surface, so it is fixed to the bar. Closed, the surface is only the
// ruler, 14 px wide at the screen edge, with the corner top left; open, it is bar + ruler, and
// its zone is their width. With the rulers off (Meta+R) or in tablet mode: closed = no surface.
// The KWin effect "rasterslide" tells the two apart by width (ruler only: 14 px).
//
// D-Bus org.raster.Left at /left:
//   toggle(), setOpen(bool), property open (bool, with PropertiesChanged for the panel icon)
//   from the KWin script (positions in 1/256 px, like for raster-rulers):
//     cursor(ii)           pointer position, for the ruler's mark
//     surfaceGeometry(iiii) where KWin put this surface (the ruler counts from the screen top)
//     fullScreen(i)        a full-screen window is up on eDP-1: the ruler draws only black
//     setRulers(b)         rulers on or off (Meta+R, also read from ~/.config/rasterrulersrc)
//     corner(ii)           pointer near the top left corner of eDP-1 (offsets from it), -1: away
//   property approach (double 0..1, with PropertiesChanged): how near the pointer is to the
//   corner, for the panel icon. It toggles within 2 px of the corner; after that the approach
//   starts again from where the pointer turns back.
// The panel icon, the shortcut Meta+Backspace and the top left screen corner (KWin script) and
// the gesture call toggle().

#include <QDBusConnection>
#include <QDBusInterface>
#include <QDBusMessage>
#include <QFile>
#include <QGuiApplication>
#include <QProcess>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQuickView>
#include <QScreen>
#include <QSettings>
#include <QStandardPaths>
#include <QTimer>

#include <KLazyLocalizedString>
#include <KLocalizedQmlContext>
#include <KLocalizedString>
#include <LayerShellQt/Window>

#include "ruler.h"

#include <cmath>

#include <memory>

namespace {

constexpr const char *SCREEN_NAME = "eDP-1";        // only the built-in screen for now
constexpr const char *SERVICE = "org.raster.Left";
constexpr const char *PATH = "/left";
constexpr const char *IFACE = "org.raster.Left";
constexpr int DEFAULT_WIDTH = 280;                  // logical px

// Tools at the top: label and desktop file id. The labels are translated (po/); [Tools] in
// ~/.config/rasterleftrc overrides the whole list, with labels as written there.
struct Tool { KLazyLocalizedString label; const char *app; };
const Tool DEFAULT_TOOLS[] = {
    {kli18n("Files"), "org.kde.dolphin"},
    {kli18n("Internet"), "org.mozilla.firefox"},
    {kli18n("Mail"), "net.thunderbird.Thunderbird"},
    {kli18n("Passwords"), "proton-pass"},
};

bool debug() { static const bool d = qEnvironmentVariableIsSet("RASTER_LEFT_DEBUG"); return d; }

using LS = LayerShellQt::Window;

} // namespace

class Left : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.raster.Left")
    Q_PROPERTY(bool open READ open NOTIFY openChanged SCRIPTABLE true)
    Q_PROPERTY(double approach READ approach NOTIFY approachChanged SCRIPTABLE true)
    Q_PROPERTY(int barWidth READ barWidth CONSTANT)
    Q_PROPERTY(bool rulers READ rulers NOTIFY rulersChanged)          // the left ruler is shown
    Q_PROPERTY(qreal surfaceY READ surfaceY NOTIFY surfaceChanged)    // logical px from the screen top
    Q_PROPERTY(qreal markY READ markY NOTIFY markChanged)             // pointer, from the screen top; NaN: none
    Q_PROPERTY(bool fullScreen READ isFullScreen NOTIFY fullScreenChanged)
    Q_PROPERTY(QVariantList tools READ tools CONSTANT)

public:
    Left()
        : m_settings(QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + QStringLiteral("/rasterleftrc"),
                     QSettings::IniFormat)
    {
        m_width = qBound(160, m_settings.value(QStringLiteral("Bar/Width"), DEFAULT_WIDTH).toInt(), 640);
        QStringList defaults;
        for (const Tool &t : DEFAULT_TOOLS) defaults << t.label.toString() + QLatin1Char('=') + QLatin1String(t.app);
        const QStringList tools = m_settings.value(QStringLiteral("Tools/List"), defaults).toStringList();
        for (const QString &t : tools) {
            const int eq = t.indexOf(QLatin1Char('='));
            if (eq <= 0) continue;
            const QString app = t.mid(eq + 1);
            m_tools.append(QVariantMap{{QStringLiteral("label"), t.left(eq)}, {QStringLiteral("app"), app},
                                       {QStringLiteral("icon"), iconOf(app)}});
        }

        // The rulers' own switch (Meta+R), kept by raster-rulers; the KWin script passes changes on.
        QSettings rulers(QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + QStringLiteral("/rasterrulersrc"),
                         QSettings::IniFormat);
        m_rulers = rulers.value(QStringLiteral("Rulers/Enabled"), true).toBool();

        auto bus = QDBusConnection::sessionBus();
        QDBusInterface tablet(QStringLiteral("org.kde.KWin"), QStringLiteral("/org/kde/KWin"),
                              QStringLiteral("org.kde.KWin.TabletModeManager"), bus);
        m_tablet = tablet.property("tabletMode").toBool();
        bus.connect(QStringLiteral("org.kde.KWin"), QStringLiteral("/org/kde/KWin"), QStringLiteral("org.kde.KWin.TabletModeManager"),
                    QStringLiteral("tabletModeChanged"), this, SLOT(tabletModeChanged(bool)));

        auto later = [this] { QTimer::singleShot(0, this, [this] { apply(false); }); };
        connect(qGuiApp, &QGuiApplication::screenAdded, this, later);
        connect(qGuiApp, &QGuiApplication::screenRemoved, this, later);
    }

    bool open() const { return m_open; }
    int barWidth() const { return m_width; }
    bool rulers() const { return m_rulers && !m_tablet; }
    qreal surfaceY() const { return m_surfaceY; }
    qreal markY() const { return m_markY; }
    bool isFullScreen() const { return m_fullScreen; }
    QVariantList tools() const { return m_tools; }

    // At start: the ruler alone, if the rulers are on.
    void show() { apply(false); }

    // Start a program by its desktop file id (tools). kstart goes through KService, like a launcher.
    Q_INVOKABLE void launch(const QString &app)
    {
        QProcess::startDetached(QStringLiteral("kstart"), {QStringLiteral("--application"), app});
    }

public Q_SLOTS:
    Q_SCRIPTABLE void toggle() { setOpen(!m_open); }

    Q_SCRIPTABLE void setOpen(bool on)
    {
        if (on && (m_tablet || !builtInScreen())) on = false;   // hidden in tablet mode, eDP-1 only
        if (on == m_open) return;
        m_open = on;
        if (debug()) qInfo("raster-left: open %d", on);
        apply(true);
        Q_EMIT openChanged();
        // Qt does not send PropertiesChanged by itself; the panel icon listens for it.
        QDBusMessage m = QDBusMessage::createSignal(QLatin1String(PATH), QStringLiteral("org.freedesktop.DBus.Properties"),
                                                    QStringLiteral("PropertiesChanged"));
        m << QLatin1String(IFACE) << QVariantMap{{QStringLiteral("open"), m_open}} << QStringList();
        QDBusConnection::sessionBus().send(m);
    }

    Q_SCRIPTABLE void setRulers(bool on)
    {
        if (on == m_rulers) return;
        m_rulers = on;
        apply(false);                                // in place: no slide
        Q_EMIT rulersChanged();
    }

    double approach() const { return m_approach; }

    Q_SCRIPTABLE void corner(int x, int y)
    {
        // Opening reaches far (keep in step with CORNER_REACH in the KWin script); closing only
        // close to the corner, so the pointer on the bar's first entries (Files, from y 52) does
        // not start it.
        static constexpr double REACH_OPEN = 120, REACH_CLOSE = 40;
        static constexpr double TRIGGER = 2;          // toggles this near the corner, not only at 0,0
        // After a toggle the approach starts again from where the pointer turns back: m_cornerFrom
        // is the farthest it has been since (at most the reach). Going away, the icon stays as it
        // is; coming back, it fills evenly from there to the corner. No jump. Toggling again needs
        // the pointer to have been at least REARM px away.
        static constexpr double REARM = 8;
        const double REACH = m_open ? REACH_CLOSE : REACH_OPEN;
        const double d = x < 0 || y < 0 ? qInf() : std::hypot(x / 256.0, y / 256.0);
        m_cornerFrom = qMin(REACH, qMax(m_cornerFrom, d));
        double a = 0;
        if (!m_tablet && d < m_cornerFrom) {
            if (d <= TRIGGER && m_cornerFrom >= REARM) {
                setOpen(!m_open);
                m_cornerFrom = d;                     // starts again from here
            } else if (d > TRIGGER) {
                a = qBound(0.0, (m_cornerFrom - d) / (m_cornerFrom - TRIGGER), 1.0);
            } else {
                a = 0;                                // in the corner, but not yet been away
            }
        }
        if (a == m_approach) return;
        m_approach = a;
        Q_EMIT approachChanged();
        QDBusMessage m = QDBusMessage::createSignal(QLatin1String(PATH), QStringLiteral("org.freedesktop.DBus.Properties"),
                                                    QStringLiteral("PropertiesChanged"));
        m << QLatin1String(IFACE) << QVariantMap{{QStringLiteral("approach"), m_approach}} << QStringList();
        QDBusConnection::sessionBus().send(m);
    }

    Q_SCRIPTABLE void cursor(int x, int y)
    {
        QScreen *s = builtInScreen();
        if (!s) return;
        const qreal fx = x / 256.0, fy = y / 256.0;
        const QRect g = s->geometry();
        const bool inside = fx >= g.x() && fx < g.x() + g.width() && fy >= g.y() && fy < g.y() + g.height();
        const qreal m = inside ? fy - g.y() : qQNaN();
        if (m == m_markY || (std::isnan(m) && std::isnan(m_markY))) return;
        m_markY = m;
        Q_EMIT markChanged();
    }

    Q_SCRIPTABLE void surfaceGeometry(int x, int y, int w, int h)
    {
        Q_UNUSED(x) Q_UNUSED(w) Q_UNUSED(h)
        QScreen *s = builtInScreen();
        const qreal sy = y / 256.0 - (s ? s->geometry().y() : 0);
        if (sy == m_surfaceY) return;
        m_surfaceY = sy;
        Q_EMIT surfaceChanged();
    }

    Q_SCRIPTABLE void fullScreen(int on)
    {
        if (bool(on) == m_fullScreen) return;
        m_fullScreen = on;
        Q_EMIT fullScreenChanged();
    }

Q_SIGNALS:
    void openChanged();
    void rulersChanged();
    void surfaceChanged();
    void markChanged();
    void approachChanged();
    void fullScreenChanged();

private Q_SLOTS:
    void tabletModeChanged(bool on)
    {
        m_tablet = on;
        if (on) setOpen(false);
        apply(false);                                // the ruler goes too
        Q_EMIT rulersChanged();
    }

private:
    // Icon name from the program's desktop file (the icon theme, YAMIS, resolves it in QML).
    // Falls back to the desktop file id, which is the icon name for most programs.
    static QString iconOf(const QString &app)
    {
        const QString path = QStandardPaths::locate(QStandardPaths::ApplicationsLocation, app + QStringLiteral(".desktop"));
        QFile f(path);
        if (!path.isEmpty() && f.open(QIODevice::ReadOnly | QIODevice::Text)) {
            bool inEntry = false;
            while (!f.atEnd()) {
                const QString line = QString::fromUtf8(f.readLine()).trimmed();
                if (line.startsWith(QLatin1Char('['))) inEntry = line == QLatin1String("[Desktop Entry]");
                else if (inEntry && line.startsWith(QLatin1String("Icon="))) return line.mid(5);
            }
        }
        return app;
    }

    static QScreen *builtInScreen()
    {
        for (QScreen *s : QGuiApplication::screens())
            if (s->name() == QLatin1String(SCREEN_NAME)) return s;
        return nullptr;
    }

    // The view lives as long as the program; only its surface comes and goes. QML sees "open"
    // first, so it ends its PipeWire streams before the surface is gone.
    void ensureView(QScreen *s)
    {
        if (m_view && m_view->screen() == s) return;
        m_view = std::make_unique<QQuickView>();
        m_view->setScreen(s);
        m_view->setColor(Qt::black);
        m_view->setFlags(Qt::FramelessWindowHint);
        LS *ls = LS::get(m_view.get());
        ls->setScreen(s);
        ls->setLayer(LS::LayerTop);                      // KWin's dock layer, like the kitty side
        ls->setKeyboardInteractivity(LS::KeyboardInteractivityNone);   // clicks must not take focus from the windows it lists
        ls->setScope(QStringLiteral("raster-left"));
        ls->setAnchors(LS::Anchors(LS::AnchorLeft | LS::AnchorTop | LS::AnchorBottom));
        m_view->setResizeMode(QQuickView::SizeRootObjectToView);
        KLocalization::setupLocalizedContext(m_view->engine());   // i18n() in QML
        m_view->rootContext()->setContextProperty(QStringLiteral("rasterLeft"), this);
        // Test: show the live preview of every window, not only the hovered one (load, streams).
        m_view->rootContext()->setContextProperty(QStringLiteral("previewTest"), qEnvironmentVariableIsSet("RASTER_LEFT_PREVIEW_TEST"));
        m_view->setSource(QUrl(QStringLiteral("qrc:/raster-left/Main.qml")));
        for (const auto &e : m_view->errors()) qWarning("raster-left: %s", qPrintable(e.toString()));
    }

    // How wide the surface is now: bar + ruler, the ruler alone, or nothing (0).
    int surfaceWidth() const
    {
        return (m_open ? m_width : 0) + (rulers() ? RulerItem::THICKNESS : 0);
    }

    // toggled: the bar opened or closed. Then the surface is made anew, so KWin sees one window
    // go and another come, and the effect slides the bar. Otherwise (rulers on or off) it
    // changes size in place, without a slide.
    void apply(bool toggled)
    {
        QScreen *s = builtInScreen();
        if (!s && m_open) { setOpen(false); return; }
        const int w = s ? surfaceWidth() : 0;
        if (w == 0) {
            if (m_view) m_view->hide();
            return;
        }
        ensureView(s);
        const bool shown = m_view->isVisible();
        if (shown && toggled) m_view->hide();        // the old surface keeps its last picture
        LS *ls = LS::get(m_view.get());
        ls->setExclusiveZone(w);
        ls->setDesiredSize(QSize(w, 0));             // 0: as high as KWin allows
        m_view->resize(w, s->geometry().height());
        m_view->show();
    }

    QSettings m_settings;
    int m_width = DEFAULT_WIDTH;
    QVariantList m_tools;
    bool m_open = false;
    bool m_tablet = false;
    bool m_rulers = true;
    bool m_fullScreen = false;
    qreal m_surfaceY = 0;
    qreal m_markY = qQNaN();
    double m_approach = 0;
    double m_cornerFrom = 120;                       // see corner()
    std::unique_ptr<QQuickView> m_view;
};

int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    qmlRegisterType<RulerItem>("org.raster.left", 1, 0, "Ruler");
    KLocalizedString::setApplicationDomain("raster-left");   // ~/.local/share/locale/<lang>/LC_MESSAGES/raster-left.mo
    QGuiApplication::setDesktopFileName(QStringLiteral("raster-left"));
    app.setQuitOnLastWindowClosed(false);

    auto bus = QDBusConnection::sessionBus();
    if (!bus.registerService(QLatin1String(SERVICE))) {
        qWarning("raster-left: already running (%s is taken)", SERVICE);
        return 0;
    }
    Left left;
    bus.registerObject(QLatin1String(PATH), &left, QDBusConnection::ExportScriptableSlots | QDBusConnection::ExportScriptableProperties);
    if (app.arguments().contains(QStringLiteral("--open"))) left.setOpen(true);
    else left.show();                                // the ruler alone
    return app.exec();
}

#include "main.moc"
