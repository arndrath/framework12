// Raster Left: the left bar of the Raster desktop (Block 4, PR A).
//
// A layer-shell surface on the left edge of eDP-1, below the top bar, down to the bottom edge.
// Open, it reserves its width (exclusive zone); closed, it is gone: no strip, no zone. The
// window is hidden (its surface destroyed) when the bar closes and shown again when it opens,
// like the kitty side on the right. KWin sees a window come and go; the KWin script "raster"
// makes room for it and the effect "rasterslide" slides it in and out.
//
// The content is QML (qml/Bar.qml): tools, running programs (TasksModel), live previews only
// while the bar is open (ScreencastingRequest + PipeWire).
//
// D-Bus org.raster.Left at /left:
//   toggle(), setOpen(bool), property open (bool, with PropertiesChanged for the panel icon)
// The panel icon, the shortcut Meta+Backspace (KWin script) and the gesture call toggle().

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
    Q_PROPERTY(int barWidth READ barWidth CONSTANT)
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

        auto bus = QDBusConnection::sessionBus();
        QDBusInterface tablet(QStringLiteral("org.kde.KWin"), QStringLiteral("/org/kde/KWin"),
                              QStringLiteral("org.kde.KWin.TabletModeManager"), bus);
        m_tablet = tablet.property("tabletMode").toBool();
        bus.connect(QStringLiteral("org.kde.KWin"), QStringLiteral("/org/kde/KWin"), QStringLiteral("org.kde.KWin.TabletModeManager"),
                    QStringLiteral("tabletModeChanged"), this, SLOT(tabletModeChanged(bool)));

        auto later = [this] { QTimer::singleShot(0, this, &Left::apply); };
        connect(qGuiApp, &QGuiApplication::screenAdded, this, later);
        connect(qGuiApp, &QGuiApplication::screenRemoved, this, later);
    }

    bool open() const { return m_open; }
    int barWidth() const { return m_width; }
    QVariantList tools() const { return m_tools; }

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
        apply();
        Q_EMIT openChanged();
        // Qt does not send PropertiesChanged by itself; the panel icon listens for it.
        QDBusMessage m = QDBusMessage::createSignal(QLatin1String(PATH), QStringLiteral("org.freedesktop.DBus.Properties"),
                                                    QStringLiteral("PropertiesChanged"));
        m << QLatin1String(IFACE) << QVariantMap{{QStringLiteral("open"), m_open}} << QStringList();
        QDBusConnection::sessionBus().send(m);
    }

Q_SIGNALS:
    void openChanged();

private Q_SLOTS:
    void tabletModeChanged(bool on)
    {
        m_tablet = on;
        if (on) setOpen(false);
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
        ls->setExclusiveZone(m_width);
        ls->setDesiredSize(QSize(m_width, 0));           // 0: as high as KWin allows
        m_view->resize(m_width, s->geometry().height());
        m_view->setResizeMode(QQuickView::SizeRootObjectToView);
        KLocalization::setupLocalizedContext(m_view->engine());   // i18n() in QML
        m_view->rootContext()->setContextProperty(QStringLiteral("rasterLeft"), this);
        // Test: show the live preview of every window, not only the hovered one (load, streams).
        m_view->rootContext()->setContextProperty(QStringLiteral("previewTest"), qEnvironmentVariableIsSet("RASTER_LEFT_PREVIEW_TEST"));
        m_view->setSource(QUrl(QStringLiteral("qrc:/raster-left/Bar.qml")));
        for (const auto &e : m_view->errors()) qWarning("raster-left: %s", qPrintable(e.toString()));
    }

    void apply()
    {
        QScreen *s = builtInScreen();
        if (!s && m_open) { setOpen(false); return; }
        if (!m_open) {
            if (m_view) m_view->hide();
            return;
        }
        ensureView(s);
        m_view->show();
    }

    QSettings m_settings;
    int m_width = DEFAULT_WIDTH;
    QVariantList m_tools;
    bool m_open = false;
    bool m_tablet = false;
    std::unique_ptr<QQuickView> m_view;
};

int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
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
    return app.exec();
}

#include "main.moc"
