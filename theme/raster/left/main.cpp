// Raster Left: the left bar of the Raster desktop (Block 4, PR A + A2).
//
// A layer-shell surface on the left edge of eDP-1, below the top bar, down to the bottom edge.
// Open, it reserves its width (exclusive zone); closed, it is gone: no strip, no zone. The
// window is hidden (its surface destroyed) when the bar closes and shown again when it opens,
// like the kitty side on the right. KWin sees a window come and go; the KWin script "raster"
// makes room for it and the effect "rasterslide" slides it in and out.
//
// The content is QML (qml/Main.qml): the bar (qml/Bar.qml: the user's programs at the top with
// their windows, then all windows as layers in stacking order) and the left ruler at its right
// edge (ruler.h). The ruler lives in the same surface, so it is fixed to the bar. Closed, the
// surface is only the ruler, 16 px wide at the screen edge, with the corner top left; open, it
// is bar + ruler, and its zone is their width. With the rulers off (Meta+R) or in tablet mode:
// closed = no surface. The KWin effect "rasterslide" tells the two apart by width. Live
// previews float right of it in a second surface (qml/Preview.qml), only while one is hovered.
//
// Tablet mode (KWin's TabletModeManager, the one source; raster-left is the one place that
// switches): the bar and the left ruler go, the right side (kitty) is closed if it was open and
// opened again afterwards, and a tablet bar (qml/TabletBar.qml) covers the Plasma panel, as high
// as the panel: tabs as words (Desktop, Notes = Xournal++, Draw = Krita, Present =
// ~/Nextcloud/Präsentationen), battery and clock on the right. It is its own surface in the
// overlay layer, exactly over the panel, no zone of its own. The panel itself is not touched:
// folded back, the surface goes and it is as it was.
//
// D-Bus org.raster.Left at /left:
//   toggle(), setOpen(bool), property open (bool, with PropertiesChanged for the panel icon)
//   from the KWin script (positions in 1/256 px):
//     cursor(ii)           pointer position, for the ruler's mark
//     surfaceGeometry(iiii) where KWin put this surface (the ruler counts from the screen top;
//                          the preview column goes right of it)
//     fullScreen(i)        a full-screen window is up on eDP-1: the ruler draws only black
//     setRulers(b)         rulers on or off (Meta+R, also read from ~/.config/rasterrulersrc)
//     corner(ii)           pointer near the top left corner of eDP-1 (offsets from it), -1: away
//   property approach (double 0..1, with PropertiesChanged): how near the pointer is to the
//   corner, for the panel icon. It toggles within 2 px of the corner; after that the approach
//   starts again from where the pointer turns back.
//     setStack(s)          window ids (KWin's internalId), top first, separated by spaces
//     setStackInfo(i)      1: KWin can hold pinned windows in place (workspace.constrain)
//     stackRequest() -> s  the order and pins to apply, as JSON; empty if there is nothing
//     setPinHold(ss)       what the script holds for the pins: pinned windows held with
//                          constraints, windows it set to keep above (ids, space separated)
//     pinState() -> s      JSON {pins, held, above}: the script fetches it when it is loaded,
//                          to take over from the script before (a reload leaves keep above on)
//     setRightSide(b)      the right side (kitty) is open or not, for tablet mode
//     tabletTest(b)        tests: act as if tablet mode switched
//     tabletTap(s)         tests: tap a tab of the tablet bar
//     windowDrag(s)        a window is dragged over the open bar (id; "" when it leaves): the
//                          bar shows where it goes; released there, the script minimises it
//   from the KWin script "rasterrooms" (the minimap, Minimap.qml):
//     setRooms(s)          the rooms of its desktop as JSON: {desktop, enabled, area: {width,
//                          height}, zoom: rect or null, fields: [{id, x, y, width, height}]}
//                          (rects as parts of the free paper, 0..1; fields: shown docked windows)
//     setVeil(iiii)        the room a dock or a zoom would take (x, y, width, height on eDP-1,
//                          logical px): the rest of the screen half under paper (#f4f4f2), a
//                          2 device px line (#111111) round it, on a surface clicks go through
//                          (Veil.qml); width 0: gone
//     takeRoomsRequest() -> s  what the minimap asks for, as JSON; empty if nothing. Asked for
//                          by invoking the script's shortcut "RasterRoomsRequest", like the order
//   for the top bar's widgets (../topbar, plasmoids inside plasmashell):
//     property apps (s)    the programs at the top as JSON: [{app, name, icon}], with
//                          PropertiesChanged: the one list ([Tools] Apps), the top bar has no own
//     property tablet (b)  with PropertiesChanged: the tablet bar covers the panel
//     iconFor(s) -> s      a program's icon as the bar shows it (with the stand-in for icons the
//                          theme does not have)
//     startApp(s), newWindow(s)   start a program / open a new window of it, by desktop file id
//     closing(s)           a window (id) was asked to close: rasterrooms brings its question
//                          ("Save?") to the front
//   from the panel icon (plasmoid, inside plasmashell):
//     setTransfers(s)      KDE's running jobs as JSON, for the Transfers widget. Only plasmashell
//                          can read them (it owns org.kde.JobViewServer). When the sender goes
//                          away (plasmashell restarts), the list is emptied.
// Downloads: Firefox reports its downloads to nobody outside it (on Wayland), so the bar watches
// the download folder (xdg-user-dir DOWNLOAD) for "*.part" files, which Firefox writes while it
// downloads. Each second, while there are any, it measures them: name, size, speed. The total
// is not on disk, so no percent. A .part that has not grown for 2 minutes is not shown (a
// leftover after a crash, or paused for long).
// Pins and what the script holds are kept in $XDG_RUNTIME_DIR/raster-left/pins.json, so they
// survive a restart of raster-left or of the script within the session (window ids are
// KWin's, they do not outlive the session).
// A change of order or pins is sent by invoking the script's internal shortcut
// "Raster (internal): apply window order" over kglobalaccel; the script then fetches it with
// stackRequest(). A KWin script cannot receive D-Bus calls itself.
// The panel icon, the shortcut Meta+Backspace and the top left screen corner (KWin script) and
// the gesture call toggle().

#include <QDBusConnection>
#include <QDBusContext>
#include <QDBusReply>
#include <QDBusServiceWatcher>
#include <QDBusInterface>
#include <QDBusMessage>
#include <QDateTime>
#include <QDir>
#include <QFileSystemWatcher>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQuickView>
#include <QScreen>
#include <QIcon>
#include <QDirIterator>
#include <QDir>
#include <QHash>
#include <QSettings>
#include <QStandardPaths>
#include <QTimer>

#include <KDesktopFile>
#include <KConfigGroup>
#include <KLazyLocalizedString>
#include <KLocalizedQmlContext>
#include <KLocalizedString>
#include <KShell>
#include <LayerShellQt/Window>

#include "ruler.h"

#include <cmath>

#include <memory>

namespace {

constexpr const char *SCREEN_NAME = "eDP-1";        // only the built-in screen for now
constexpr const char *SERVICE = "org.raster.Left";
constexpr const char *PATH = "/left";
constexpr const char *IFACE = "org.raster.Left";
constexpr int DEFAULT_WIDTH = 288;                  // logical px (360 device px at 125 %)
constexpr int GRID = 16;                            // logical px: one step of the dot grid (20 device px at 125 %)
constexpr int PREVIEW_WIDTH = 320;                  // logical px, the floating preview column

// Programs at the top. The four defaults show the job they do, translated; any other program
// shows its own name from its desktop file. The list lives in ~/.config/rasterleftrc,
// [Tools] Apps=<desktop file ids>, and is changed from the bar (add, remove, reorder).
// "+" (a new window) only where more than one window makes sense: the four defaults say so
// here; any other program has it if its desktop file has a "new-window" action. Right click on
// a program switches it ([Tools] Plus= / NoPlus=).
struct Role { const char *app; KLazyLocalizedString label; bool plus; };
const Role ROLES[] = {
    {"org.kde.dolphin", kli18n("Files"), true},
    {"org.mozilla.firefox", kli18n("Internet"), true},
    {"net.thunderbird.Thunderbird", kli18n("Mail"), false},
    {"proton-pass", kli18n("Passwords"), false},
};

// Icons whose picture is drawn smaller than the others in the icon theme (YAMIS): a sibling of
// the same theme in the usual size. preferences-system fills 104 of 160 px, systemsettings 136
// like Files, Internet, Mail and Passwords.
const QHash<QString, QString> ICON_SIZES = {{QStringLiteral("preferences-system"), QStringLiteral("systemsettings")}};
QString evenIcon(const QString &icon)
{
    const QString other = ICON_SIZES.value(icon);
    return !other.isEmpty() && QIcon::hasThemeIcon(other) ? other : icon;
}

const QStringList NEW_WINDOW_ACTIONS = {QStringLiteral("new-window"), QStringLiteral("NewWindow"), QStringLiteral("new_window")};

bool debug() { static const bool d = qEnvironmentVariableIsSet("RASTER_LEFT_DEBUG"); return d; }

using LS = LayerShellQt::Window;

QString desktopPath(const QString &app)
{
    return QStandardPaths::locate(QStandardPaths::ApplicationsLocation, app + QStringLiteral(".desktop"));
}

// Exec line of a desktop file (or of one of its actions) as a command line, field codes removed.
QStringList execArgs(const QString &exec)
{
    QStringList args = KShell::splitArgs(exec);
    args.removeIf([](const QString &a) { return a.size() == 2 && a.startsWith(QLatin1Char('%')); });
    return args;
}

} // namespace

class Left : public QObject, protected QDBusContext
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
    Q_PROPERTY(QVariantList tools READ tools NOTIFY toolsChanged)
    Q_PROPERTY(QString apps READ appsJson NOTIFY toolsChanged SCRIPTABLE true)   // tools for the top bar, JSON
    // widgets under "Windows": [{id, shown}] in their order (Widgets/Order, Widgets/Hidden)
    Q_PROPERTY(QVariantList widgets READ widgets NOTIFY widgetsChanged)
    Q_PROPERTY(QStringList stack READ stack NOTIFY stackChanged)       // window ids, top first
    Q_PROPERTY(QStringList pins READ pins NOTIFY pinsChanged)          // pinned window ids
    Q_PROPERTY(bool canConstrain READ canConstrain NOTIFY stackChanged)
    Q_PROPERTY(QVariantList previewItems READ previewItems NOTIFY previewChanged)   // for Preview.qml
    Q_PROPERTY(bool tablet READ tablet NOTIFY rulersChanged)                      // KWin's tablet mode
    Q_PROPERTY(int tabletBarHeight READ tabletBarHeight NOTIFY rulersChanged)     // = the panel's
    Q_PROPERTY(int battery READ battery NOTIFY batteryChanged)                    // percent, -1: none
    Q_PROPERTY(bool charging READ charging NOTIFY batteryChanged)
    Q_PROPERTY(QVariantList transfers READ transfers NOTIFY transfersChanged)    // KDE's jobs (setTransfers)
    Q_PROPERTY(QVariantList downloads READ downloads NOTIFY downloadsChanged)    // *.part in the download folder
    Q_PROPERTY(QString minimizeTarget READ minimizeTarget NOTIFY minimizeTargetChanged)  // window dragged over the bar
    Q_PROPERTY(QVariantMap rooms READ rooms NOTIFY roomsChanged)       // from rasterrooms (setRooms)
    Q_PROPERTY(QRect veil READ veil NOTIFY veilChanged)                // for Veil.qml

public:
    Left()
        : m_settings(QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + QStringLiteral("/rasterleftrc"),
                     QSettings::IniFormat)
    {
        // A whole number of grid steps: the paper's corner (the rulers' zero) moves with the bar
        // and stays on the dots of the wallpaper.
        m_width = qBound(160, m_settings.value(QStringLiteral("Bar/Width"), DEFAULT_WIDTH).toInt(), 640);
        m_width = qRound(m_width / double(GRID)) * GRID;
        QStringList defaults;
        for (const Role &r : ROLES) defaults << QLatin1String(r.app);
        m_apps = m_settings.value(QStringLiteral("Tools/Apps"), defaults).toStringList();
        m_plusOn = m_settings.value(QStringLiteral("Tools/Plus")).toStringList();
        m_plusOff = m_settings.value(QStringLiteral("Tools/NoPlus")).toStringList();
        loadWidgets();
        m_apps.removeAll(QString());
        m_apps.removeDuplicates();
        rebuildTools();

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

        // battery for the tablet bar: UPower's display device (the one Plasma shows)
        bus.connect(QStringLiteral("org.freedesktop.UPower"), QStringLiteral("/org/freedesktop/UPower/devices/DisplayDevice"),
                    QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("PropertiesChanged"), this, SLOT(readBattery()));
        readBattery();
        QTimer::singleShot(0, this, [this] { applyTablet(); });

        watchDownloads();

        // The KWin script sends the stacking order on every change; ask for it once now, with
        // the pins of this session (none after a login): the script holds exactly these.
        loadPins();
        m_request = QJsonObject{{QStringLiteral("pins"), QJsonArray::fromStringList(m_pins)}};
        QTimer::singleShot(0, this, &Left::invokeApply);
        // The rooms as they are now. rasterrooms reports by itself when it is loaded; the bar asks
        // now, each time it opens, and when KWin is there again after a restart.
        m_roomsAnswer.setSingleShot(true);
        m_roomsAnswer.setInterval(3000);
        connect(&m_roomsAnswer, &QTimer::timeout, this, &Left::roomsGone);
        QTimer::singleShot(0, this, &Left::askRooms);
        auto *kwin = new QDBusServiceWatcher(QStringLiteral("org.kde.KWin"), bus, QDBusServiceWatcher::WatchForRegistration, this);
        connect(kwin, &QDBusServiceWatcher::serviceRegistered, this, &Left::askRooms);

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

    // At start: the ruler alone, if the rulers are on.
    void show() { apply(false); }
    QVariantList tools() const { return m_tools; }
    QString appsJson() const
    {
        QJsonArray out;
        for (const QVariant &v : m_tools) {
            const QVariantMap t = v.toMap();
            const QString app = t.value(QStringLiteral("app")).toString();
            out << QJsonObject{{QStringLiteral("app"), app}, {QStringLiteral("name"), appName(app)},
                               {QStringLiteral("icon"), t.value(QStringLiteral("icon")).toString()}};
        }
        return QString::fromUtf8(QJsonDocument(out).toJson(QJsonDocument::Compact));
    }
    QStringList stack() const { return m_stack; }
    QStringList pins() const { return m_pins; }
    QString minimizeTarget() const { return m_minimizeTarget; }
    QVariantList transfers() const { return m_transfers; }
    bool tablet() const { return m_tablet; }
    int tabletBarHeight() const { return m_tabletBarHeight; }
    int battery() const { return m_battery; }
    bool charging() const { return m_charging; }

    // ---- tablet bar ---------------------------------------------------------------------------
    // "Present" for now: the presentations folder in the file manager.
    Q_INVOKABLE void openPresentations()
    {
        QProcess::startDetached(QStringLiteral("xdg-open"), {QDir::home().filePath(QStringLiteral("Nextcloud/Präsentationen"))});
    }
    // The desktop: KWin's "show desktop" switched on (not toggled); activating a window ends it.
    Q_INVOKABLE void showDesktop()
    {
        QDBusMessage m = QDBusMessage::createMethodCall(QStringLiteral("org.kde.KWin"), QStringLiteral("/KWin"),
                                                        QStringLiteral("org.kde.KWin"), QStringLiteral("showDesktop"));
        m << true;
        QDBusConnection::sessionBus().asyncCall(m);
    }
    QVariantList downloads() const { return m_downloads; }
    bool canConstrain() const { return m_canConstrain; }

    // ---- programs at the top ----------------------------------------------------------------

    // Start a program by its desktop file id. kstart goes through KService, like a launcher.
    Q_INVOKABLE void launch(const QString &app)
    {
        QProcess::startDetached(QStringLiteral("kstart"), {QStringLiteral("--application"), app});
    }

    // "+": a new window of the program. Its desktop file's "new-window" action if it has one
    // (Firefox), otherwise the program is started again (Dolphin opens a new window; programs
    // that allow only one instance, like Thunderbird, just come to the front).
    Q_INVOKABLE void launchNew(const QString &app)
    {
        const QString path = desktopPath(app);
        if (!path.isEmpty()) {
            KDesktopFile df(path);
            for (const QString &action : NEW_WINDOW_ACTIONS) {
                if (!df.hasActionGroup(action)) continue;
                const QStringList args = execArgs(df.actionGroup(action).readEntry("Exec"));
                if (!args.isEmpty() && QProcess::startDetached(args.first(), args.mid(1))) return;
            }
        }
        launch(app);
    }

    Q_INVOKABLE bool hasTool(const QString &app) const { return m_apps.contains(app); }

    // Add a program (desktop file id, or a path / URL of a .desktop file) at position at
    // (-1: at the end). Returns false if it is not a program or already there.
    Q_INVOKABLE bool addTool(const QString &what, int at = -1)
    {
        QString app = what.trimmed();
        if (app.startsWith(QLatin1String("applications:"))) app = app.mid(13);
        if (app.startsWith(QLatin1String("file://"))) app = QUrl(app).toLocalFile();
        if (app.contains(QLatin1Char('/'))) app = app.section(QLatin1Char('/'), -1);
        if (app.endsWith(QLatin1String(".desktop"))) app.chop(8);
        if (app.isEmpty() || m_apps.contains(app) || desktopPath(app).isEmpty()) return false;
        m_apps.insert(at < 0 || at > m_apps.size() ? m_apps.size() : at, app);
        saveTools();
        return true;
    }

    // "+" for this program on or off (the user's choice, kept over the default)
    Q_INVOKABLE void setToolPlus(const QString &app, bool on)
    {
        m_plusOn.removeAll(app);
        m_plusOff.removeAll(app);
        if (on != defaultPlus(app)) (on ? m_plusOn : m_plusOff) << app;
        m_settings.setValue(QStringLiteral("Tools/Plus"), m_plusOn);
        m_settings.setValue(QStringLiteral("Tools/NoPlus"), m_plusOff);
        m_settings.sync();
        rebuildTools();
    }

    Q_INVOKABLE void removeTool(const QString &app)
    {
        if (m_apps.removeAll(app)) saveTools();
    }

    // ---- widgets -----------------------------------------------------------------------------
    // Every known widget is in the order; a new one (a later version) goes to the end, shown.
    static QStringList knownWidgets() { return {QStringLiteral("media"), QStringLiteral("transfers")}; }
    QVariantList widgets() const
    {
        QVariantList out;
        for (const QString &id : m_widgetOrder)
            out << QVariantMap{{QStringLiteral("id"), id}, {QStringLiteral("shown"), !m_widgetsHidden.contains(id)}};
        return out;
    }
    Q_INVOKABLE void setWidgetShown(const QString &id, bool shown)
    {
        if (!m_widgetOrder.contains(id) || shown == !m_widgetsHidden.contains(id)) return;
        if (shown) m_widgetsHidden.removeAll(id); else m_widgetsHidden << id;
        saveWidgets();
    }
    Q_INVOKABLE void moveWidget(const QString &id, int to)
    {
        const int from = m_widgetOrder.indexOf(id);
        to = qBound(0, to, int(m_widgetOrder.size()) - 1);
        if (from < 0 || from == to) return;
        m_widgetOrder.move(from, to);
        saveWidgets();
    }

    // Open a transfer's destination: its folder in the file manager.
    Q_INVOKABLE void openFolderOf(const QString &url)
    {
        QUrl u = QUrl::fromUserInput(url);
        if (!u.isValid() || u.isEmpty()) return;
        // a folder as it is; a file (or one that is not there yet): the folder it is in
        if (!u.isLocalFile() || !QFileInfo(u.toLocalFile()).isDir()) u = u.adjusted(QUrl::RemoveFilename | QUrl::StripTrailingSlash);
        QProcess::startDetached(QStringLiteral("xdg-open"), {u.toString()});
    }

    // A program's name from its desktop file id ("firefox" -> "Firefox"), for the media widget.
    // A program's icon name from its desktop file (the theme's, monochrome in YAMIS), evened out
    // like the tools' icons; empty: none found.
    Q_INVOKABLE QString appIcon(const QString &desktopId) const
    {
        const QString path = desktopPath(desktopId);
        const QString icon = path.isEmpty() ? desktopId : KDesktopFile(path).readIcon();
        // only an icon the theme itself draws: one from elsewhere (hicolor) is in colour and
        // would show as a filled square when drawn as a mask; then a plain program icon
        if (!icon.isEmpty() && inTheme(icon)) return evenIcon(icon);
        return inTheme(QStringLiteral("application-x-executable")) ? QStringLiteral("application-x-executable") : QString();
    }
    static bool inTheme(const QString &name)
    {
        static QHash<QString, bool> known;
        const auto it = known.constFind(name);
        if (it != known.constEnd()) return *it;
        bool found = false;
        for (const QString &base : QIcon::themeSearchPaths()) {
            QDirIterator files(base + QLatin1Char('/') + QIcon::themeName(), {name + QStringLiteral(".svg"), name + QStringLiteral(".png")},
                               QDir::Files, QDirIterator::Subdirectories);
            if (files.hasNext()) { found = true; break; }
        }
        known.insert(name, found);
        return found;
    }
    Q_INVOKABLE QString appName(const QString &desktopId) const
    {
        if (desktopId.isEmpty()) return QString();
        const QString path = desktopPath(desktopId);
        return path.isEmpty() ? QString() : KDesktopFile(path).readName();
    }

    Q_INVOKABLE void moveTool(const QString &app, int to)
    {
        const int from = m_apps.indexOf(app);
        to = qBound(0, to, int(m_apps.size()) - 1);
        if (from < 0 || from == to) return;
        m_apps.move(from, to);
        saveTools();
    }

    // ---- preview column ---------------------------------------------------------------------

    // Show the live previews of these windows ({id, width, height} each, sizes for the aspect)
    // right of the bar, starting at y (logical px from the bar's top).
    Q_INVOKABLE void showPreview(const QVariantList &items, qreal y)
    {
        if (!m_open || items.isEmpty() || m_surface.isEmpty()) { hidePreview(); return; }
        QScreen *s = builtInScreen();
        if (!s) return;
        ensurePreview(s);
        // height of the column: the same sizes as Preview.qml computes them
        const int pad = 0, inner = PREVIEW_WIDTH - 2 * pad;  // only the pictures, no margin
        int h = pad;
        for (const QVariant &v : items) {
            const QVariantMap m = v.toMap();
            const qreal w = qMax(1.0, m.value(QStringLiteral("width")).toReal());
            const qreal hh = qMax(1.0, m.value(QStringLiteral("height")).toReal());
            h += qMin(int(inner * hh / w), 420) + pad;
        }
        const QRect sg = s->geometry();
        h = qMin(h, sg.height() - m_surface.y());
        int top = m_surface.y() + int(y);
        top = qBound(m_surface.y(), top, sg.y() + sg.height() - h);
        LS *ls = LS::get(m_preview.get());
        // at the bar's edge: on its height it covers the left ruler
        ls->setMargins(QMargins(m_surface.x() + m_width - sg.x(), top - sg.y(), 0, 0));
        ls->setDesiredSize(QSize(PREVIEW_WIDTH, h));
        m_preview->resize(PREVIEW_WIDTH, h);
        m_previewItems = items;
        Q_EMIT previewChanged();
        m_preview->show();
    }

    Q_INVOKABLE void hidePreview()
    {
        if (m_previewItems.isEmpty() && (!m_preview || !m_preview->isVisible())) return;
        m_previewItems.clear();
        Q_EMIT previewChanged();                     // QML ends the streams first
        if (m_preview) m_preview->hide();
    }

    QVariantList previewItems() const { return m_previewItems; }

public Q_SLOTS:
    Q_SCRIPTABLE void toggle() { setOpen(!m_open); }

    Q_SCRIPTABLE void setOpen(bool on)
    {
        if (on && (m_tablet || !builtInScreen())) on = false;   // hidden in tablet mode, eDP-1 only
        if (on == m_open) return;
        m_open = on;
        if (debug()) qInfo("raster-left: open %d", on);
        if (!on) hidePreview();
        else askRooms();
        apply(true);
        Q_EMIT openChanged();
        announce(QStringLiteral("open"), m_open);
    }

    // Layers: order and pins. From the bar, and over D-Bus for tests and scripts:
    //   busctl --user call org.raster.Left /left org.raster.Left requestOrder ass 2 '{id1}' '{id2}' ''
    // New order of the layers (window ids, top first). activate: id of a window to activate
    // afterwards (dragged to the top), or empty.
    Q_SCRIPTABLE void requestOrder(const QStringList &topFirst, const QString &activate)
    {
        m_request = QJsonObject{{QStringLiteral("order"), QJsonArray::fromStringList(topFirst)},
                                {QStringLiteral("activate"), activate},
                                {QStringLiteral("pins"), QJsonArray::fromStringList(m_pins)}};
        // show the new order at once; KWin's answer (setStack) follows a few ms later
        m_stack = topFirst;
        Q_EMIT stackChanged();
        invokeApply();
    }

    Q_SCRIPTABLE void setPinned(const QString &id, bool on)
    {
        if (on == m_pins.contains(id)) return;
        if (on) m_pins.append(id); else m_pins.removeAll(id);
        Q_EMIT pinsChanged();
        savePins();
        m_request = QJsonObject{{QStringLiteral("pins"), QJsonArray::fromStringList(m_pins)}};
        invokeApply();
    }

    Q_SCRIPTABLE void setStack(const QString &topFirst)
    {
        const QStringList ids = topFirst.split(QLatin1Char(' '), Qt::SkipEmptyParts);
        // pins of windows that are gone
        const qsizetype pins = m_pins.size();
        m_pins.removeIf([&ids](const QString &id) { return !ids.contains(id); });
        if (m_pins.size() != pins) { Q_EMIT pinsChanged(); savePins(); }
        if (ids == m_stack) return;
        m_stack = ids;
        if (debug()) qInfo("raster-left: stack %s", qPrintable(topFirst));
        Q_EMIT stackChanged();
    }

    Q_SCRIPTABLE void setStackInfo(int canConstrain)
    {
        if (bool(canConstrain) == m_canConstrain) return;
        m_canConstrain = canConstrain;
        Q_EMIT stackChanged();
    }

    Q_SCRIPTABLE void surfaceGeometry(int x, int y, int w, int h)
    {
        m_surface = QRect(x / 256, y / 256, w / 256, h / 256);
        QScreen *s = builtInScreen();
        const qreal sy = y / 256.0 - (s ? s->geometry().y() : 0);
        if (sy == m_surfaceY) return;
        m_surfaceY = sy;
        Q_EMIT surfaceChanged();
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
        announce(QStringLiteral("approach"), m_approach);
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

    Q_SCRIPTABLE void fullScreen(int on)
    {
        if (bool(on) == m_fullScreen) return;
        m_fullScreen = on;
        Q_EMIT fullScreenChanged();
    }

    Q_SCRIPTABLE void setPinHold(const QString &held, const QString &above)
    {
        const QStringList h = held.split(QLatin1Char(' '), Qt::SkipEmptyParts);
        const QStringList a = above.split(QLatin1Char(' '), Qt::SkipEmptyParts);
        if (h == m_held && a == m_above) return;
        m_held = h;
        m_above = a;
        savePins();
    }

    // For the KWin script when it (re)loads: tablet mode on? (also the test switch)
    Q_SCRIPTABLE bool isTablet() const { return m_tablet; }

    // ---- for the top bar's widgets ----
    Q_SCRIPTABLE QString iconFor(const QString &app) const
    {
        for (const QVariant &v : m_tools)
            if (v.toMap().value(QStringLiteral("app")).toString() == app) return v.toMap().value(QStringLiteral("icon")).toString();
        return appIcon(app);
    }
    Q_SCRIPTABLE void startApp(const QString &app) { launch(app); }
    Q_SCRIPTABLE void newWindow(const QString &app) { launchNew(app); }
    Q_SCRIPTABLE void closing(const QString &id)
    {
        roomsRequest({{QStringLiteral("op"), QStringLiteral("closing")}, {QStringLiteral("win"), id}});
    }

    Q_SCRIPTABLE QString pinState()
    {
        const QJsonObject o{{QStringLiteral("pins"), QJsonArray::fromStringList(m_pins)},
                            {QStringLiteral("held"), QJsonArray::fromStringList(m_held)},
                            {QStringLiteral("above"), QJsonArray::fromStringList(m_above)}};
        return QString::fromUtf8(QJsonDocument(o).toJson(QJsonDocument::Compact));
    }

    Q_SCRIPTABLE void setTransfers(const QString &json)
    {
        // whoever sends them: when it leaves the bus, its transfers go too
        if (calledFromDBus()) {
            const QString sender = message().service();
            if (!m_transferWatch) {
                m_transferWatch = new QDBusServiceWatcher(this);
                m_transferWatch->setConnection(connection());
                m_transferWatch->setWatchMode(QDBusServiceWatcher::WatchForUnregistration);
                connect(m_transferWatch, &QDBusServiceWatcher::serviceUnregistered, this, [this] {
                    if (m_transfers.isEmpty()) return;
                    m_transfers.clear();
                    Q_EMIT transfersChanged();
                });
            }
            m_transferWatch->setWatchedServices({sender});
        }
        const QVariantList list = QJsonDocument::fromJson(json.toUtf8()).array().toVariantList();
        if (list == m_transfers) return;
        m_transfers = list;
        if (debug()) qInfo("raster-left: transfers %s", qPrintable(json));
        Q_EMIT transfersChanged();
    }

    Q_SCRIPTABLE void setRightSide(bool open) { m_rightOpen = open; }

    // Tests only: act as if KWin had switched tablet mode (KWin's own state cannot be set from
    // outside; the rulers and the KWin script do not follow). The next real switch wins.
    //   busctl --user call org.raster.Left /left org.raster.Left tabletTest b true
    Q_SCRIPTABLE void tabletTest(bool on)
    {
        QDBusConnection::sessionBus().asyncCall(QDBusMessage::createMethodCall(QStringLiteral("org.raster.Rulers"),
            QStringLiteral("/rulers"), QStringLiteral("org.raster.Rulers"), QStringLiteral("tabletTest")) << on);
        tabletModeChanged(on);
    }
    // Tests only: a tap on a tab of the tablet bar (desktop, notes, draw, present).
    Q_SCRIPTABLE void tabletTap(const QString &tab) { Q_EMIT tabletTapRequested(tab); }

    Q_SCRIPTABLE void windowDrag(const QString &id)
    {
        if (id == m_minimizeTarget) return;
        m_minimizeTarget = id;
        if (!id.isEmpty()) hidePreview();
        Q_EMIT minimizeTargetChanged();
    }

    Q_SCRIPTABLE void setRooms(const QString &json)
    {
        QJsonObject o = QJsonDocument::fromJson(json.toUtf8()).object();
        // no nulls (zoom: null): the property is also on D-Bus, which cannot carry them (a
        // GetAll would abort the bar); in QML a missing key reads the same
        for (auto it = o.begin(); it != o.end();) it = it->isNull() ? o.erase(it) : it + 1;
        m_roomsAnswer.stop();
        const QVariantMap r = o.toVariantMap();
        if (r == m_rooms) return;
        m_rooms = r;
        Q_EMIT roomsChanged();
    }
    Q_SCRIPTABLE void setVeil(int x, int y, int w, int h)
    {
        const QRect r = w > 0 && h > 0 ? QRect(x, y, w, h) : QRect();
        if (r == m_veil) return;
        m_veil = r;
        Q_EMIT veilChanged();
        QScreen *s = builtInScreen();
        if (r.isNull() || !s) { if (m_veilView) m_veilView->hide(); return; }
        ensureVeil(s);
        m_veilView->show();
    }
    Q_SCRIPTABLE QString takeRoomsRequest()
    {
        m_roomsAnswer.stop();                        // the script is there
        return m_roomsRequests.isEmpty() ? QString() : m_roomsRequests.takeFirst();
    }

    Q_SCRIPTABLE QString stackRequest()
    {
        if (m_request.isEmpty()) return QString();
        const QString json = QString::fromUtf8(QJsonDocument(m_request).toJson(QJsonDocument::Compact));
        m_request = {};
        return json;
    }

Q_SIGNALS:
    void openChanged();
    void toolsChanged();
    void widgetsChanged();
    void stackChanged();
    void pinsChanged();
    void roomsChanged();
    void veilChanged();
    void previewChanged();
    void rulersChanged();
    void surfaceChanged();
    void markChanged();
    void approachChanged();
    void fullScreenChanged();
    void minimizeTargetChanged();
    void transfersChanged();
    void batteryChanged();
    void tabletTapRequested(const QString &tab);
    void downloadsChanged();

private Q_SLOTS:
    void tabletModeChanged(bool on)
    {
        if (on == m_tablet) return;
        m_tablet = on;
        // first the windows (KWin script: maximise and back), while the bar and sides are as before.
        // The rooms let go of them before and take them again after.
        if (on) invokeKWinShortcut(QStringLiteral("RasterRoomsTabletOn"));
        invokeKWinShortcut(on ? QStringLiteral("RasterTabletOn") : QStringLiteral("RasterTabletOff"));
        if (!on) invokeKWinShortcut(QStringLiteral("RasterRoomsTabletOff"));
        if (on) setOpen(false);
        apply(false);                                // the ruler goes too
        Q_EMIT rulersChanged();
        announce(QStringLiteral("tablet"), m_tablet);
        // the right side: closed while folded, opened again only if it was open before
        if (on && m_rightOpen) { toggleRightSide(); m_rightByTablet = true; }
        else if (!on && m_rightByTablet) { toggleRightSide(); m_rightByTablet = false; }
        applyTablet();
    }

    void readBattery()
    {
        QDBusInterface dev(QStringLiteral("org.freedesktop.UPower"), QStringLiteral("/org/freedesktop/UPower/devices/DisplayDevice"),
                           QStringLiteral("org.freedesktop.UPower.Device"), QDBusConnection::systemBus());
        const bool present = dev.isValid() && dev.property("IsPresent").toBool();
        const int pct = present ? qRound(dev.property("Percentage").toDouble()) : -1;
        const uint state = dev.property("State").toUInt();                  // 1 charging, 4 full
        const bool charging = present && (state == 1 || state == 4 || state == 5);
        if (pct == m_battery && charging == m_charging) return;
        m_battery = pct;
        m_charging = charging;
        Q_EMIT batteryChanged();
    }

private:
    static QScreen *builtInScreen()
    {
        for (QScreen *s : QGuiApplication::screens())
            if (s->name() == QLatin1String(SCREEN_NAME)) return s;
        return nullptr;
    }

    static bool defaultPlus(const QString &app)
    {
        for (const Role &r : ROLES)
            if (app == QLatin1String(r.app)) return r.plus;
        const QString path = desktopPath(app);
        if (path.isEmpty()) return false;
        KDesktopFile df(path);
        for (const QString &action : NEW_WINDOW_ACTIONS)
            if (df.hasActionGroup(action)) return true;
        return false;
    }
    bool hasPlus(const QString &app) const
    {
        return m_plusOn.contains(app) || (!m_plusOff.contains(app) && defaultPlus(app));
    }

    void rebuildTools()
    {
        m_tools.clear();
        for (const QString &app : m_apps) {
            const QString path = desktopPath(app);
            if (path.isEmpty()) continue;                  // uninstalled: hidden, kept in the list
            KDesktopFile df(path);
            QString label;
            for (const Role &r : ROLES)
                if (app == QLatin1String(r.app)) label = r.label.toString();
            if (label.isEmpty()) label = df.readName();
            const QString icon = df.readIcon();
            m_tools.append(QVariantMap{{QStringLiteral("label"), label}, {QStringLiteral("app"), app},
                                       {QStringLiteral("icon"), evenIcon(icon.isEmpty() ? app : icon)},
                                       {QStringLiteral("plus"), hasPlus(app)}});
        }
        Q_EMIT toolsChanged();
        announce(QStringLiteral("apps"), appsJson());
    }

    // Qt does not send PropertiesChanged by itself; the panel's widgets listen for it.
    static void announce(const QString &property, const QVariant &value)
    {
        QDBusMessage m = QDBusMessage::createSignal(QLatin1String(PATH), QStringLiteral("org.freedesktop.DBus.Properties"),
                                                    QStringLiteral("PropertiesChanged"));
        m << QLatin1String(IFACE) << QVariantMap{{property, value}} << QStringList();
        QDBusConnection::sessionBus().send(m);
    }

    void saveTools()
    {
        m_settings.setValue(QStringLiteral("Tools/Apps"), m_apps);
        m_settings.sync();
        rebuildTools();
    }

public:
    QVariantMap rooms() const { return m_rooms; }
    QRect veil() const { return m_veil; }
    // The minimap asks rasterrooms for something: {op: "in" | "alone" | "all" | "dock" | "undock", win,
    // target, side}. The script fetches it with takeRoomsRequest().
    Q_INVOKABLE void roomsRequest(const QVariantMap &req)
    {
        // One after the other, nothing is lost; only the newest preview and divider place count.
        const QString json = QString::fromUtf8(QJsonDocument(QJsonObject::fromVariantMap(req)).toJson(QJsonDocument::Compact));
        const QString op = req.value(QStringLiteral("op")).toString();
        const bool newestOnly = op == QLatin1String("preview") || op == QLatin1String("divide");
        if (newestOnly && !m_roomsRequests.isEmpty() && m_roomsRequests.constLast().contains(QStringLiteral("\"op\":\"%1\"").arg(op)))
            m_roomsRequests.last() = json;
        else
            m_roomsRequests << json;
        invokeKWinShortcut(QStringLiteral("RasterRoomsRequest"));
    }
private:
    // Ask rasterrooms for the rooms as they are (nothing waiting: it only reports). No answer:
    // it is not loaded (any more), so what it said before does not count and the minimap goes,
    // until it is loaded again and reports.
    void askRooms()
    {
        m_roomsAnswer.start();
        invokeKWinShortcut(QStringLiteral("RasterRoomsRequest"));
    }
    void roomsGone()
    {
        m_roomsRequests.clear();                     // not to be done much later
        if (m_rooms.isEmpty()) return;
        m_rooms.clear();
        Q_EMIT roomsChanged();
    }

    // Ask the KWin script to fetch and apply m_request (its shortcut has no key).
    void invokeApply() { invokeKWinShortcut(QStringLiteral("RasterApplyWindowOrder")); }

    void invokeKWinShortcut(const QString &name)
    {
        QDBusMessage m = QDBusMessage::createMethodCall(QStringLiteral("org.kde.kglobalaccel"), QStringLiteral("/component/kwin"),
                                                        QStringLiteral("org.kde.kglobalaccel.Component"), QStringLiteral("invokeShortcut"));
        m << name;
        QDBusConnection::sessionBus().asyncCall(m);
    }

    // Height of Plasma's panels at the top (logical px), asked from plasmashell; 36 if it cannot say.
    static int topPanelHeight()
    {
        QDBusInterface shell(QStringLiteral("org.kde.plasmashell"), QStringLiteral("/PlasmaShell"), QStringLiteral("org.kde.PlasmaShell"));
        shell.setTimeout(1000);
        const QDBusReply<QString> r = shell.call(QStringLiteral("evaluateScript"),
            QStringLiteral("print(panels().filter(p => p.location === 'top').reduce((h, p) => h + p.height, 0))"));
        bool ok = false;
        const int h = r.isValid() ? r.value().trimmed().toInt(&ok) : 0;
        return ok ? h : 36;
    }

    // The right side's own toggle, the same desktop file its other ways use.
    static void toggleRightSide()
    {
        QProcess::startDetached(QStringLiteral("kstart"), {QStringLiteral("--application"), QStringLiteral("net.local.kitten")});
    }

    // Tablet bar: shown only in tablet mode, on eDP-1, as high as the panel it covers.
    void applyTablet()
    {
        QScreen *s = builtInScreen();
        const bool want = m_tablet && s;
        if (!want) {
            if (m_tabletBar) m_tabletBar->hide();
            return;
        }
        m_tabletBarHeight = topPanelHeight();
        Q_EMIT rulersChanged();
        if (!m_tabletBar || m_tabletBar->screen() != s) {
            m_tabletBar = std::make_unique<QQuickView>();
            m_tabletBar->setScreen(s);
            m_tabletBar->setColor(Qt::black);
            m_tabletBar->setFlags(Qt::FramelessWindowHint);
            LS *ls = LS::get(m_tabletBar.get());
            ls->setScreen(s);
            ls->setLayer(LS::LayerOverlay);                  // over the Plasma panel
            ls->setKeyboardInteractivity(LS::KeyboardInteractivityNone);
            // KWin type dock, like the panel it covers: no effect animates it, and KWin's "show
            // desktop" (the Desktop tab) leaves docks in place (a utility would go with it)
            ls->setScope(QStringLiteral("dock"));
            ls->setAnchors(LS::Anchors(LS::AnchorTop | LS::AnchorLeft | LS::AnchorRight));
            ls->setExclusiveZone(-1);                        // at the very top; the panel holds the zone
            m_tabletBar->setResizeMode(QQuickView::SizeRootObjectToView);
            KLocalization::setupLocalizedContext(m_tabletBar->engine());
            m_tabletBar->rootContext()->setContextProperty(QStringLiteral("rasterLeft"), this);
            m_tabletBar->setSource(QUrl(QStringLiteral("qrc:/raster-left/TabletBar.qml")));
            for (const auto &e : m_tabletBar->errors()) qWarning("raster-left: %s", qPrintable(e.toString()));
        }
        LS::get(m_tabletBar.get())->setDesiredSize(QSize(0, m_tabletBarHeight));
        m_tabletBar->resize(s->geometry().width(), m_tabletBarHeight);
        m_tabletBar->show();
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
        // The namespace sets KWin's window type: "dock", like Plasma's panel. No effect but
        // rasterslide animates docks (Scale and Fade take normal windows and dialogs; they only
        // look whether another effect grabbed the window first, so the order would decide).
        ls->setScope(QStringLiteral("dock"));
        ls->setAnchors(LS::Anchors(LS::AnchorLeft | LS::AnchorTop | LS::AnchorBottom));
        m_view->setResizeMode(QQuickView::SizeRootObjectToView);
        KLocalization::setupLocalizedContext(m_view->engine());   // i18n() in QML
        m_view->rootContext()->setContextProperty(QStringLiteral("rasterLeft"), this);
        // Test: show the previews of the first windows without hovering (look, load, streams).
        m_view->rootContext()->setContextProperty(QStringLiteral("previewTest"), qEnvironmentVariableIntValue("RASTER_LEFT_PREVIEW_TEST"));
        m_view->setSource(QUrl(QStringLiteral("qrc:/raster-left/Main.qml")));
        for (const auto &e : m_view->errors()) qWarning("raster-left: %s", qPrintable(e.toString()));
    }

    // The preview column: its own surface in the overlay layer, right of the bar, ignoring the
    // zones (it floats like a tooltip, over the left ruler). Clicks go through it.
    void ensurePreview(QScreen *s)
    {
        if (m_preview && m_preview->screen() == s) return;
        m_preview = std::make_unique<QQuickView>();
        m_preview->setScreen(s);
        m_preview->setColor(Qt::black);
        m_preview->setFlags(Qt::FramelessWindowHint | Qt::WindowTransparentForInput);
        LS *ls = LS::get(m_preview.get());
        ls->setScreen(s);
        ls->setLayer(LS::LayerOverlay);
        ls->setKeyboardInteractivity(LS::KeyboardInteractivityNone);
        ls->setScope(QStringLiteral("utility"));        // KWin type utility: no effect animates it
        ls->setAnchors(LS::Anchors(LS::AnchorLeft | LS::AnchorTop));
        ls->setExclusiveZone(-1);
        m_preview->setResizeMode(QQuickView::SizeRootObjectToView);
        m_preview->rootContext()->setContextProperty(QStringLiteral("rasterLeft"), this);
        m_preview->setSource(QUrl(QStringLiteral("qrc:/raster-left/Preview.qml")));
        for (const auto &e : m_preview->errors()) qWarning("raster-left: %s", qPrintable(e.toString()));
    }

    // The veil: the whole screen, in the overlay layer, ignoring the zones, transparent; clicks
    // and drags go through it to the windows below.
    void ensureVeil(QScreen *s)
    {
        if (m_veilView && m_veilView->screen() == s) return;
        m_veilView = std::make_unique<QQuickView>();
        m_veilView->setScreen(s);
        m_veilView->setColor(Qt::transparent);
        m_veilView->setFlags(Qt::FramelessWindowHint | Qt::WindowTransparentForInput);
        LS *ls = LS::get(m_veilView.get());
        ls->setScreen(s);
        ls->setLayer(LS::LayerOverlay);
        ls->setKeyboardInteractivity(LS::KeyboardInteractivityNone);
        ls->setScope(QStringLiteral("utility"));        // no effect animates it
        ls->setAnchors(LS::Anchors(LS::AnchorLeft | LS::AnchorTop | LS::AnchorRight | LS::AnchorBottom));
        ls->setExclusiveZone(-1);
        m_veilView->setResizeMode(QQuickView::SizeRootObjectToView);
        m_veilView->rootContext()->setContextProperty(QStringLiteral("rasterLeft"), this);
        m_veilView->setSource(QUrl(QStringLiteral("qrc:/raster-left/Veil.qml")));
        for (const auto &e : m_veilView->errors()) qWarning("raster-left: %s", qPrintable(e.toString()));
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

    // ---- downloads (*.part) ----------------------------------------------------------------
    void watchDownloads()
    {
        m_downloadDir = QStandardPaths::writableLocation(QStandardPaths::DownloadLocation);
        if (m_downloadDir.isEmpty() || !QFileInfo(m_downloadDir).isDir()) return;
        m_downloadWatch = new QFileSystemWatcher({m_downloadDir}, this);
        connect(m_downloadWatch, &QFileSystemWatcher::directoryChanged, this, &Left::scanDownloads);
        m_downloadTick.setInterval(1000);            // files grow without a directory change
        connect(&m_downloadTick, &QTimer::timeout, this, &Left::scanDownloads);
        scanDownloads();
    }
    void scanDownloads()
    {
        static constexpr qint64 STALE_MS = 2 * 60 * 1000;
        const qint64 now = QDateTime::currentMSecsSinceEpoch();
        QHash<QString, Part> seen;
        QVariantList list;
        const QFileInfoList files = QDir(m_downloadDir).entryInfoList({QStringLiteral("*.part")}, QDir::Files | QDir::Hidden, QDir::Time);
        for (const QFileInfo &fi : files) {
            const QString path = fi.absoluteFilePath();
            // first seen: it last grew when it was last written
            Part p = m_parts.value(path, Part{fi.size(), now, 0, fi.lastModified().toMSecsSinceEpoch()});
            if (fi.size() != p.size) {               // grew: speed over the time since last time
                const qint64 dt = qMax<qint64>(1, now - p.at);
                const double v = (fi.size() - p.size) * 1000.0 / dt;
                p.speed = p.speed > 0 ? 0.5 * p.speed + 0.5 * v : v;
                p.size = fi.size();
                p.at = now;
                p.grew = now;
            } else if (now - p.grew > 3000) {
                p.speed = 0;                         // standing still
            }
            if (now - qMax(p.grew, fi.lastModified().toMSecsSinceEpoch()) > STALE_MS) continue;
            seen.insert(path, p);
            QString name = fi.fileName();
            name.chop(5);                            // ".part"
            list << QVariantMap{{QStringLiteral("id"), QStringLiteral("part:") + path},
                                {QStringLiteral("name"), name},
                                {QStringLiteral("state"), 1},
                                {QStringLiteral("processed"), p.size},
                                {QStringLiteral("total"), 0},
                                {QStringLiteral("speed"), qRound64(p.speed)},
                                {QStringLiteral("dest"), QUrl::fromLocalFile(m_downloadDir).toString()}};
        }
        m_parts = seen;
        if (m_parts.isEmpty()) m_downloadTick.stop(); else if (!m_downloadTick.isActive()) m_downloadTick.start();
        if (list == m_downloads) return;
        m_downloads = list;
        Q_EMIT downloadsChanged();
    }

    // $XDG_RUNTIME_DIR/raster-left/pins.json: gone with the session, like the window ids.
    static QString pinsFile()
    {
        const QString dir = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
        return dir.isEmpty() ? QString() : dir + QStringLiteral("/raster-left/pins.json");
    }
    void loadPins()
    {
        QFile f(pinsFile());
        if (!f.open(QIODevice::ReadOnly)) return;
        const QJsonObject o = QJsonDocument::fromJson(f.readAll()).object();
        auto list = [&o](const char *key) {
            QStringList out;
            for (const QJsonValue &v : o.value(QLatin1String(key)).toArray()) out << v.toString();
            return out;
        };
        m_pins = list("pins");
        m_held = list("held");
        m_above = list("above");
    }
    void savePins()
    {
        const QString path = pinsFile();
        if (path.isEmpty()) return;
        QDir().mkpath(QFileInfo(path).path());
        QFile f(path);
        if (f.open(QIODevice::WriteOnly | QIODevice::Truncate)) f.write(pinState().toUtf8());
    }

    void loadWidgets()
    {
        const QStringList known = knownWidgets();
        QStringList order;
        for (const QString &id : m_settings.value(QStringLiteral("Widgets/Order")).toStringList())
            if (known.contains(id) && !order.contains(id)) order << id;
        for (const QString &id : known) if (!order.contains(id)) order << id;
        m_widgetOrder = order;
        m_widgetsHidden.clear();
        for (const QString &id : m_settings.value(QStringLiteral("Widgets/Hidden")).toStringList())
            if (known.contains(id)) m_widgetsHidden << id;
    }
    void saveWidgets()
    {
        m_settings.setValue(QStringLiteral("Widgets/Order"), m_widgetOrder);
        m_settings.setValue(QStringLiteral("Widgets/Hidden"), m_widgetsHidden);
        m_settings.sync();
        Q_EMIT widgetsChanged();
    }

    QSettings m_settings;
    QStringList m_widgetOrder, m_widgetsHidden;
    int m_width = DEFAULT_WIDTH;
    QStringList m_apps;
    QStringList m_plusOn, m_plusOff;                 // "+" switched by the user ([Tools] Plus / NoPlus)
    QVariantList m_tools;
    QStringList m_stack;
    QStringList m_pins;
    QStringList m_held, m_above;                   // what the KWin script holds (setPinHold)
    QString m_minimizeTarget;
    QVariantList m_transfers;
    struct Part { qint64 size; qint64 at; double speed; qint64 grew; };   // a .part as last measured
    QString m_downloadDir;
    QFileSystemWatcher *m_downloadWatch = nullptr;
    QTimer m_downloadTick;
    QHash<QString, Part> m_parts;
    QVariantList m_downloads;
    QDBusServiceWatcher *m_transferWatch = nullptr;
    bool m_canConstrain = true;
    QJsonObject m_request;
    QVariantMap m_rooms;
    QTimer m_roomsAnswer;                            // runs while rasterrooms owes an answer
    QRect m_veil;
    std::unique_ptr<QQuickView> m_veilView;
    QStringList m_roomsRequests;                     // for rasterrooms, oldest first
    QRect m_surface;
    QVariantList m_previewItems;
    bool m_open = false;
    bool m_tablet = false;
    bool m_rulers = true;
    bool m_fullScreen = false;
    qreal m_surfaceY = 0;
    qreal m_markY = qQNaN();
    double m_approach = 0;
    double m_cornerFrom = 120;                       // see corner()
    std::unique_ptr<QQuickView> m_view;
    std::unique_ptr<QQuickView> m_preview;
    std::unique_ptr<QQuickView> m_tabletBar;
    int m_tabletBarHeight = 36;
    bool m_rightOpen = false;                        // the right side is open (KWin script)
    bool m_rightByTablet = false;                    // tablet mode closed it: open it again after
    int m_battery = -1;
    bool m_charging = false;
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
