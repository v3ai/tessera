// SPDX-License-Identifier: GPL-3.0-or-later
#include "appwindowmodel.h"

#include "appmodel.h"
#include "session.h"
#include "shellstate.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QFile>

#include <QJSEngine>
#include <QTimer>
#include <QtWaylandCompositor/QWaylandClient>
#include <QtWaylandCompositor/QWaylandCompositor>
#include <QtWaylandCompositor/QWaylandSeat>
#include <QtWaylandCompositor/QWaylandSurface>
#include <QtWaylandCompositor/QWaylandXdgSurface>
#include <QtWaylandCompositor/QWaylandXdgToplevel>

#include <cmath>
#include <csignal>
#include <memory>

AppWindowModel *AppWindowModel::instance()
{
    static AppWindowModel *m = new AppWindowModel;
    return m;
}

AppWindowModel *AppWindowModel::create(QQmlEngine *, QJSEngine *)
{
    auto *m = instance();
    QJSEngine::setObjectOwnership(m, QJSEngine::CppOwnership);
    return m;
}

AppWindowModel::AppWindowModel(QObject *parent)
    : QAbstractListModel(parent)
{
    ShellState *st = ShellState::instance();
    connect(st, &ShellState::lockedChanged, this, [this] {
        if (!ShellState::instance()->property("locked").toBool() && m_pendingId >= 0) {
            const int id = m_pendingId;
            m_pendingId = -1;
            activate(id);
        }
        updateSeatFocus();
        updateIdleInhibitors();
    });
    connect(st, &ShellState::searchOpenChanged, this, &AppWindowModel::updateSeatFocus);
    // Windows that follow the appearance change their status bar style with it.
    connect(st, &ShellState::darkModeChanged, this, [this] {
        if (!m_windows.isEmpty())
            Q_EMIT dataChanged(index(0), index(int(m_windows.size()) - 1), {BarStyleRole});
        updateActiveBarStyle();
    });
}

// Not in the constructor: AppModel's own construction reaches AppWindowModel::instance().
void AppWindowModel::hookAppModel()
{
    if (m_appModelHooked)
        return;
    m_appModelHooked = true;
    // Installed apps changed (an entry gained or lost X-Tessera-App): re-check every window.
    auto recheck = [this] {
        const QList<Window> copy = m_windows;
        for (const Window &w : copy)
            updateEdgeToEdge(w.id);
    };
    connect(AppModel::instance(), &QAbstractItemModel::modelReset, this, recheck);
    connect(AppModel::instance(), &AppModel::countChanged, this, recheck);
}

void AppWindowModel::updateEdgeToEdge(int windowId)
{
    const int row = rowOf(windowId);
    if (row < 0)
        return;
    Window &w = m_windows[row];
    const bool edge = AppModel::instance()->isEdgeToEdge(w.appId);
    if (w.edgeToEdge == edge)
        return;
    w.edgeToEdge = edge;
    Q_EMIT dataChanged(index(row), index(row), {EdgeToEdgeRole, BarStyleRole});
    configure(m_windows.at(row));
    if (windowId == m_activeId)
        updateActiveBarStyle();
}

int AppWindowModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_windows.size());
}

QHash<int, QByteArray> AppWindowModel::roleNames() const
{
    return {
        {WindowIdRole, "windowId"},
        {AppIdRole, "appId"},
        {WaylandAppIdRole, "waylandAppId"},
        {TitleRole, "title"},
        {NameRole, "name"},
        {PidRole, "pid"},
        {SurfaceRole, "surface"},
        {ShellSurfaceRole, "shellSurface"},
        {ToplevelRole, "toplevel"},
        {ActiveRole, "active"},
        {MockRole, "mock"},
        {ColorRole, "color"},
        {FocusedRole, "focused"},
        {ParentWindowIdRole, "parentWindowId"},
        {RootWindowIdRole, "rootWindowId"},
        {FullscreenRole, "fullscreen"},
        {IsAndroidRole, "isAndroid"},
        {EdgeToEdgeRole, "edgeToEdge"},
        {TopColorRole, "topColor"},
        {BarStyleRole, "barStyle"},
    };
}

QVariant AppWindowModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_windows.size())
        return {};
    const Window &w = m_windows.at(index.row());
    switch (role) {
    case WindowIdRole: return w.id;
    case AppIdRole: return w.appId;
    case WaylandAppIdRole: return w.waylandAppId;
    case Qt::DisplayRole:
    case TitleRole: return w.title;
    case NameRole: {
        const AppModel::App *a = AppModel::instance()->find(w.appId);
        return a ? a->entry.name : (w.title.isEmpty() ? w.appId : w.title);
    }
    case PidRole: return w.pid;
    case SurfaceRole: return QVariant::fromValue<QObject *>(w.surface.data());
    case ShellSurfaceRole: return QVariant::fromValue<QObject *>(w.xdgSurface.data());
    case ToplevelRole: return QVariant::fromValue<QObject *>(w.toplevel.data());
    case ActiveRole: return w.id == m_activeId;
    case MockRole: return w.mock;
    case ColorRole: return w.color;
    case FocusedRole: return w.id == m_focusId;
    case ParentWindowIdRole: return w.parentId;
    case RootWindowIdRole: return rootOf(w.id);
    case FullscreenRole: return w.fullscreen;
    case IsAndroidRole: return AppModel::instance()->isAndroid(w.appId.isEmpty() ? w.waylandAppId : w.appId);
    case EdgeToEdgeRole: return w.edgeToEdge && w.parentId < 0;
    case TopColorRole: return w.topColor;
    case BarStyleRole: return barStyleOf(w);
    default: return {};
    }
}

QVariantMap AppWindowModel::get(int row) const
{
    QVariantMap m;
    if (row < 0 || row >= m_windows.size())
        return m;
    const auto roles = roleNames();
    for (auto it = roles.cbegin(); it != roles.cend(); ++it)
        m.insert(QString::fromUtf8(it.value()), data(index(row), it.key()));
    return m;
}

QString AppWindowModel::activeAppId() const
{
    const int row = rowOf(m_activeId);
    return row < 0 ? QString() : m_windows.at(row).appId;
}

bool AppWindowModel::activeFullscreen() const
{
    const int row = rowOf(m_activeId);
    return row >= 0 && m_windows.at(row).fullscreen;
}

int AppWindowModel::rowOf(int windowId) const
{
    if (windowId < 0)
        return -1;
    for (int i = 0; i < m_windows.size(); ++i)
        if (m_windows.at(i).id == windowId)
            return i;
    return -1;
}

int AppWindowModel::rootOf(int windowId) const
{
    int row = rowOf(windowId);
    // Bounded walk: parent links come from clients and must not loop us forever.
    for (int guard = 0; row >= 0 && guard < 64; ++guard) {
        const int parent = m_windows.at(row).parentId;
        const int parentRow = rowOf(parent);
        if (parentRow < 0)
            return m_windows.at(row).id;
        row = parentRow;
    }
    return -1;
}

int AppWindowModel::findByAppId(const QString &appId) const
{
    for (const Window &w : m_windows)
        if (w.parentId < 0 && (w.appId == appId || (!w.waylandAppId.isEmpty() && w.waylandAppId == appId)))
            return w.id;
    return -1;
}

int AppWindowModel::findRoot(const RootMatcher &match) const
{
    for (const Window &w : m_windows)
        if (w.parentId < 0 && match(w.appId, w.waylandAppId, w.pid))
            return w.id;
    return -1;
}

int AppWindowModel::windowIdOf(const QWaylandXdgToplevel *toplevel) const
{
    if (!toplevel)
        return -1;
    for (const Window &w : m_windows)
        if (w.toplevel == toplevel)
            return w.id;
    return -1;
}

int AppWindowModel::newestChildOf(int windowId) const
{
    // MRU order: the first descendant found is the newest/most recently focused.
    for (const Window &w : m_windows)
        if (w.id != windowId && rootOf(w.id) == windowId)
            return w.id;
    return -1;
}

void AppWindowModel::emitRowChanged(int windowId, const QList<int> &roles)
{
    const int row = rowOf(windowId);
    if (row >= 0)
        Q_EMIT dataChanged(index(row), index(row), roles);
}

void AppWindowModel::setWindowSize(const QSizeF &size)
{
    if (m_windowSize == size)
        return;
    m_windowSize = size;
    Q_EMIT windowSizeChanged();
    configureAll();
}

void AppWindowModel::setFullscreenSize(const QSizeF &size)
{
    if (m_fullscreenSize == size)
        return;
    m_fullscreenSize = size;
    Q_EMIT fullscreenSizeChanged();
    configureAll();
}

void AppWindowModel::setSurfaceScale(qreal scale)
{
    if (scale <= 0 || qFuzzyCompare(m_surfaceScale, scale))
        return;
    m_surfaceScale = scale;
    Q_EMIT surfaceScaleChanged();
    configureAll();
    sendSafeArea();
}

QVariantMap AppWindowModel::safeArea() const
{
    return {{QStringLiteral("top"), m_safeArea.top()},
            {QStringLiteral("right"), m_safeArea.right()},
            {QStringLiteral("bottom"), m_safeArea.bottom()},
            {QStringLiteral("left"), m_safeArea.left()}};
}

void AppWindowModel::setSafeArea(const QVariantMap &insets)
{
    const QMarginsF m(insets.value(QStringLiteral("left")).toReal(), insets.value(QStringLiteral("top")).toReal(),
                      insets.value(QStringLiteral("right")).toReal(), insets.value(QStringLiteral("bottom")).toReal());
    if (m_hasSafeArea && m == m_safeArea)
        return;
    m_safeArea = m;
    m_hasSafeArea = true;
    Q_EMIT safeAreaChanged();
    sendSafeArea();
}

QString AppWindowModel::insetsString(const QMarginsF &points, qreal surfaceScale)
{
    const qreal s = surfaceScale > 0 ? surfaceScale : 1;
    // Rounded up: content kept at the inset never reaches into the region by a fraction.
    auto unit = [s](qreal pt) { return QString::number(qMax(0, int(std::ceil(pt / s - 0.001)))); };
    return QStringList{unit(points.top()), unit(points.right()), unit(points.bottom()), unit(points.left())}
        .join(QLatin1Char(','));
}

QString AppWindowModel::safeAreaInsets() const
{
    return m_hasSafeArea ? insetsString(m_safeArea, m_surfaceScale) : QString();
}

QString AppWindowModel::safeAreaInsetsFor(const QString &appId) const
{
    return AppModel::instance()->isEdgeToEdge(appId) ? safeAreaInsets() : QString();
}

void AppWindowModel::sendSafeArea()
{
    const QString insets = safeAreaInsets();
    if (insets.isEmpty() || insets == m_sentInsets)
        return;
    m_sentInsets = insets;
    QDBusMessage msg = QDBusMessage::createSignal(QStringLiteral("/org/tessera/Shell1"),
                                                  QStringLiteral("org.tessera.Shell1"), QStringLiteral("SafeAreaChanged"));
    msg << insets;
    if (m_busSender) {
        m_busSender(msg);
        return;
    }
    if (Session::instance()->mock())
        return;
    QDBusConnection::sessionBus().send(msg);
}

QString AppWindowModel::barStyleOver(const QColor &color)
{
    if (!color.isValid())
        return {};
    const qreal luma = 0.2126 * color.redF() + 0.7152 * color.greenF() + 0.0722 * color.blueF();
    return luma > 0.6 ? QStringLiteral("dark") : QStringLiteral("light");
}

QString AppWindowModel::barStyleOf(const Window &w) const
{
    if (w.fullscreen)
        return {};
    const bool dark = ShellState::instance()->property("darkMode").toBool();
    const QString appearance = dark ? QStringLiteral("light") : QStringLiteral("dark");
    if (w.edgeToEdge && w.parentId < 0)
        return w.reportedBarStyle.isEmpty() ? appearance : w.reportedBarStyle;
    const QString sampled = barStyleOver(w.topColor);
    return sampled.isEmpty() ? appearance : sampled;
}

QString AppWindowModel::activeBarStyle() const
{
    return m_activeBarStyle;
}

void AppWindowModel::updateActiveBarStyle()
{
    const int row = rowOf(m_activeId);
    const QString style = row < 0 ? QString() : barStyleOf(m_windows.at(row));
    if (style == m_activeBarStyle)
        return;
    m_activeBarStyle = style;
    Q_EMIT activeBarStyleChanged();
}

void AppWindowModel::setTopColor(int windowId, const QColor &color)
{
    const int row = rowOf(windowId);
    if (row < 0 || m_windows.at(row).topColor == color)
        return;
    m_windows[row].topColor = color;
    Q_EMIT dataChanged(index(row), index(row), {TopColorRole, BarStyleRole});
    if (windowId == m_activeId)
        updateActiveBarStyle();
}

static QString normalizedBarStyle(const QString &style)
{
    const QString s = style.trimmed().toLower();
    return s == QLatin1String("dark") || s == QLatin1String("light") ? s : QString();
}

int AppWindowModel::setStatusBarStyle(qint64 pid, const QString &style)
{
    if (pid <= 0)
        return 0;
    const QString s = normalizedBarStyle(style);
    // Remembered for windows the process maps later (a Kit app reports before its first frame).
    if (m_pidBarStyle.size() > 64 && !m_pidBarStyle.contains(pid))
        m_pidBarStyle.clear();
    m_pidBarStyle.insert(pid, s);
    int n = 0;
    for (int row = 0; row < m_windows.size(); ++row) {
        Window &w = m_windows[row];
        if (w.pid != pid)
            continue;
        ++n;
        if (w.reportedBarStyle == s)
            continue;
        w.reportedBarStyle = s;
        Q_EMIT dataChanged(index(row), index(row), {BarStyleRole});
    }
    updateActiveBarStyle();
    return n;
}

bool AppWindowModel::setWindowStatusBarStyle(int windowId, const QString &style)
{
    const int row = rowOf(windowId);
    if (row < 0)
        return false;
    const QString s = normalizedBarStyle(style);
    if (m_windows.at(row).reportedBarStyle != s) {
        m_windows[row].reportedBarStyle = s;
        Q_EMIT dataChanged(index(row), index(row), {BarStyleRole});
        updateActiveBarStyle();
    }
    return true;
}

void AppWindowModel::setKillTimeoutMs(int ms)
{
    if (m_killTimeoutMs == ms)
        return;
    m_killTimeoutMs = ms;
    Q_EMIT killTimeoutMsChanged();
}

void AppWindowModel::configureAll()
{
    for (const Window &w : std::as_const(m_windows))
        configure(w);
}

void AppWindowModel::configure(const Window &w)
{
    if (!w.toplevel)
        return;
    QList<QWaylandXdgToplevel::State> states;
    if (w.id == m_focusId)
        states << QWaylandXdgToplevel::ActivatedState;
    if (w.parentId >= 0) {
        // Dialogs choose their own size; AppWindowLayer centres them over the parent.
        w.toplevel->sendConfigure(QSize(0, 0), states);
        return;
    }
    // Fullscreen clients and edge-to-edge (Kit) app windows get the whole screen; the others the
    // app area below the status bar.
    const QSizeF logical = (w.fullscreen || w.edgeToEdge) ? m_fullscreenSize : m_windowSize;
    if (logical.isEmpty())
        return;
    states << (w.fullscreen ? QWaylandXdgToplevel::FullscreenState : QWaylandXdgToplevel::MaximizedState);
    // Points -> surface units: the item shows one surface unit as surfaceScale points.
    w.toplevel->sendConfigure((logical / m_surfaceScale).toSize(), states);
}

void AppWindowModel::insertFront(const Window &w)
{
    beginInsertRows({}, 0, 0);
    m_windows.prepend(w);
    endInsertRows();
    Q_EMIT countChanged();
    Q_EMIT windowAdded(w.id);
}

void AppWindowModel::setParent(int windowId, QWaylandXdgToplevel *parentToplevel)
{
    const int row = rowOf(windowId);
    if (row < 0)
        return;
    int parentId = windowIdOf(parentToplevel);
    // Ignore parent links that would create a cycle.
    for (int p = parentId, guard = 0; p >= 0 && guard < 64; ++guard) {
        if (p == windowId) {
            parentId = -1;
            break;
        }
        const int prow = rowOf(p);
        p = prow < 0 ? -1 : m_windows.at(prow).parentId;
    }
    if (m_windows.at(row).parentId == parentId)
        return;
    m_windows[row].parentId = parentId;
    emitRowChanged(windowId, {ParentWindowIdRole, RootWindowIdRole, EdgeToEdgeRole, BarStyleRole});
    // Children of this window changed root too.
    for (const Window &w : std::as_const(m_windows))
        if (w.id != windowId && w.parentId >= 0)
            emitRowChanged(w.id, {RootWindowIdRole});
    configure(m_windows.at(row));
    // A window that turned into a dialog must not stay "the app on screen".
    if (windowId == m_activeId || windowId == m_focusId)
        setActive(windowId);
}

void AppWindowModel::addXdgToplevel(QObject *xdgSurfaceObj, QObject *toplevelObj)
{
    auto *xdgSurface = qobject_cast<QWaylandXdgSurface *>(xdgSurfaceObj);
    auto *toplevel = qobject_cast<QWaylandXdgToplevel *>(toplevelObj);
    if (!xdgSurface || !toplevel) {
        qWarning("AppWindowModel::addXdgToplevel: invalid arguments");
        return;
    }
    Window w;
    w.id = m_nextId++;
    w.xdgSurface = xdgSurface;
    w.toplevel = toplevel;
    w.surface = xdgSurface->surface();
    w.waylandAppId = toplevel->appId();
    w.title = toplevel->title();
    w.parentId = windowIdOf(toplevel->parentToplevel());
    if (w.surface) {
        if (w.surface->client())
            w.pid = w.surface->client()->processId();
        if (!m_compositor)
            m_compositor = w.surface->compositor();
    }
    protectAndroidClient(w.pid, w.waylandAppId);
    w.appId = AppModel::instance()->resolveAppId(w.pid, w.waylandAppId);
    hookAppModel();
    w.edgeToEdge = AppModel::instance()->isEdgeToEdge(w.appId);
    w.reportedBarStyle = m_pidBarStyle.value(w.pid);
    const int id = w.id;

    connect(toplevel, &QWaylandXdgToplevel::titleChanged, this, [this, id, toplevel] {
        const int row = rowOf(id);
        if (row < 0)
            return;
        m_windows[row].title = toplevel->title();
        Q_EMIT dataChanged(index(row), index(row), {TitleRole, NameRole});
    });
    connect(toplevel, &QWaylandXdgToplevel::appIdChanged, this, [this, id, toplevel] {
        const int row = rowOf(id);
        if (row < 0)
            return;
        Window &win = m_windows[row];
        win.waylandAppId = toplevel->appId();
        protectAndroidClient(win.pid, win.waylandAppId);
        win.appId = AppModel::instance()->resolveAppId(win.pid, win.waylandAppId);
        Q_EMIT dataChanged(index(row), index(row), {AppIdRole, WaylandAppIdRole, NameRole});
        if (id == m_activeId)
            Q_EMIT activeChanged();
        updateForeground();
        updateEdgeToEdge(id);
    });
    // Clients send set_parent right after get_toplevel, i.e. after this call.
    connect(toplevel, &QWaylandXdgToplevel::parentToplevelChanged, this,
            [this, id, toplevel] { setParent(id, toplevel->parentToplevel()); });

    // Maximize/fullscreen requests. ShellSurfaceItem's built-in integration
    // answers them itself (with the output's availableGeometry/geometry, which
    // Compositor.qml keeps equal to our sizes); the queued re-configure makes
    // sure our state and size are the last word.
    auto setFullscreen = [this, id](bool on) {
        const int row = rowOf(id);
        if (row < 0)
            return;
        if (m_windows.at(row).fullscreen != on && m_windows.at(row).parentId < 0) {
            m_windows[row].fullscreen = on;
            emitRowChanged(id, {FullscreenRole, BarStyleRole});
            if (id == m_activeId) {
                Q_EMIT activeChanged();
                updateForeground();
                updateActiveBarStyle();
            }
        }
        configure(m_windows.at(row));
    };
    connect(toplevel, &QWaylandXdgToplevel::setFullscreen, this, [setFullscreen] { setFullscreen(true); },
            Qt::QueuedConnection);
    connect(toplevel, &QWaylandXdgToplevel::unsetFullscreen, this, [setFullscreen] { setFullscreen(false); },
            Qt::QueuedConnection);
    auto reconfigure = [this, id] {
        const int row = rowOf(id);
        if (row >= 0)
            configure(m_windows.at(row));
    };
    connect(toplevel, &QWaylandXdgToplevel::setMaximized, this, reconfigure, Qt::QueuedConnection);
    connect(toplevel, &QWaylandXdgToplevel::unsetMaximized, this, reconfigure, Qt::QueuedConnection);
    connect(toplevel, &QWaylandXdgToplevel::setMinimized, this, [this, id] { minimize(id); });

    if (w.surface) {
        connect(w.surface, &QWaylandSurface::surfaceDestroyed, this, [this, id] { removeWindow(id); });
        connect(w.surface, &QWaylandSurface::inhibitsIdleChanged, this, [this] { updateIdleInhibitors(); });
    }
    connect(xdgSurface, &QObject::destroyed, this, [this, id] { removeWindow(id); });
    // A client may destroy only the role object (xdg_toplevel) and keep the surface.
    connect(toplevel, &QObject::destroyed, this, [this, id] { removeWindow(id); });

    // Launch latency on the log: process start -> toplevel -> first buffer on the surface
    // ("tessera: window N of pid P: toplevel after X ms, first frame after Y ms"). Only for
    // processes the shell started, once per process (its first window).
    if (w.surface && w.pid > 0) {
        const qint64 toplevelMs = AppModel::instance()->msSinceStart(w.pid);
        if (toplevelMs >= 0) {
            const qint64 pid = w.pid;
            QWaylandSurface *surface = w.surface;
            auto report = [id, pid, toplevelMs] {
                const qint64 frameMs = AppModel::instance()->msSinceStart(pid, true);
                if (frameMs >= 0)
                    qInfo("tessera: window %d of pid %lld: toplevel after %lld ms, first frame after %lld ms", id,
                          pid, toplevelMs, frameMs);
            };
            if (surface->hasContent()) {
                report();
            } else {
                auto conn = std::make_shared<QMetaObject::Connection>();
                *conn = connect(surface, &QWaylandSurface::hasContentChanged, this, [conn, surface, report] {
                    if (!surface->hasContent())
                        return;
                    QObject::disconnect(*conn);
                    report();
                });
            }
        }
    }

    insertFront(w);
    updateIdleInhibitors();
    // get_toplevel and set_parent normally arrive in one request batch, i.e.
    // after this call. Activate and configure only once the batch has been
    // processed, so a dialog is never briefly activated as a root app window.
    QMetaObject::invokeMethod(this, [this, id] {
        const int row = rowOf(id);
        if (row < 0)
            return;
        if (ShellState::instance()->property("locked").toBool()) {
            // Never take focus or the foreground behind the lock screen; show it on unlock.
            m_pendingId = id;
            configure(m_windows.at(row));
        } else {
            setActive(id);
        }
    }, Qt::QueuedConnection);
}

int AppWindowModel::addMockWindow(const QString &appId, const QString &title, const QString &color)
{
    Window w;
    w.id = m_nextId++;
    w.appId = appId;
    w.mock = true;
    const AppModel::App *a = AppModel::instance()->find(appId);
    w.title = !title.isEmpty() ? title : (a ? a->entry.name : appId);
    w.color = !color.isEmpty() ? color : (a && !a->color.isEmpty() ? a->color : QStringLiteral("#808890"));
    hookAppModel();
    w.edgeToEdge = AppModel::instance()->isEdgeToEdge(appId);
    // The placeholder's gradient starts at the tint lightened by 35 % (AppSurfaceView).
    w.topColor = QColor(w.color).lighter(135);
    // A mock Kit app "reports" the style that stays legible over its placeholder, as the real app
    // does over its own top (the tint does not follow dark mode).
    if (w.edgeToEdge)
        w.reportedBarStyle = barStyleOver(w.topColor);
    insertFront(w);
    setActive(w.id);
    return w.id;
}

void AppWindowModel::touch(int windowId)
{
    const int row = rowOf(windowId);
    if (row <= 0)
        return;
    beginMoveRows({}, row, row, {}, 0);
    m_windows.move(row, 0);
    endMoveRows();
}

bool AppWindowModel::focusAllowed() const
{
    const ShellState *st = ShellState::instance();
    return !st->property("locked").toBool() && !st->property("searchOpen").toBool();
}

void AppWindowModel::reassertSeatFocus()
{
    if (!focusAllowed())
        updateSeatFocus();
}

void AppWindowModel::updateSeatFocus()
{
    if (!m_compositor || !m_compositor->defaultSeat())
        return;
    QWaylandSurface *target = nullptr;
    const int row = rowOf(m_focusId);
    if (row >= 0 && focusAllowed())
        target = m_windows.at(row).surface;
    QWaylandSeat *seat = m_compositor->defaultSeat();
    // While input is not allowed (lock screen, search), nobody may re-grant
    // the seat focus, e.g. a surface item reacting to a key press. A member
    // slot, not a lambda: Qt::UniqueConnection only de-duplicates member
    // functions, and this runs on every focus update.
    connect(seat, &QWaylandSeat::keyboardFocusChanged, this, &AppWindowModel::reassertSeatFocus,
            Qt::UniqueConnection);
    if (seat->keyboardFocus() != target)
        seat->setKeyboardFocus(target);
}

void AppWindowModel::setIdleInhibit(int windowId, bool inhibit)
{
    const int row = rowOf(windowId);
    if (row < 0 || m_windows.at(row).mockInhibit == inhibit)
        return;
    m_windows[row].mockInhibit = inhibit;
    updateIdleInhibitors();
}

// Only windows the user can see keep the screen awake: the active root and its
// dialogs. A video app sent home, covered by the lock screen or gone stops
// inhibiting (zwp_idle_inhibit_v1: not honored for a surface that is not visible).
void AppWindowModel::updateIdleInhibitors()
{
    int n = 0;
    const bool locked = ShellState::instance()->property("locked").toBool();
    for (const Window &w : std::as_const(m_windows)) {
        if (locked)
            break;
        if (m_activeId < 0 || rootOf(w.id) != m_activeId)
            continue;
        if (w.mockInhibit || (w.surface && w.surface->inhibitsIdle()))
            ++n;
    }
    if (n == m_idleInhibitors)
        return;
    m_idleInhibitors = n;
    qInfo("tessera: idle inhibitors %d", n);
    Q_EMIT idleInhibitorsChanged();
}

void AppWindowModel::updateForeground()
{
    QString appId;
    const int row = rowOf(m_activeId);
    if (row >= 0) {
        const Window &w = m_windows.at(row);
        appId = !w.appId.isEmpty() ? w.appId
              : !w.waylandAppId.isEmpty() ? w.waylandAppId
              : QStringLiteral("window:%1").arg(w.id);
    }
    ShellState::instance()->setForeground(appId, row >= 0, activeFullscreen());
}

void AppWindowModel::setActive(int windowId)
{
    int root = windowId >= 0 ? rootOf(windowId) : -1;
    int focus = -1;
    if (root >= 0) {
        // A root brings its newest dialog along; a dialog is focused itself.
        focus = windowId != root ? windowId : newestChildOf(root);
        if (focus < 0)
            focus = root;
    }
    const int oldRoot = m_activeId;
    const int oldFocus = m_focusId;
    if (oldRoot == root && oldFocus == focus)
        return;
    m_activeId = root;
    m_focusId = focus;
    if (m_pendingId >= 0 && root >= 0)
        m_pendingId = -1;
    for (int id : {oldRoot, root, oldFocus, focus}) {
        const int row = rowOf(id);
        if (row >= 0) {
            Q_EMIT dataChanged(index(row), index(row), {ActiveRole, FocusedRole});
            configure(m_windows.at(row));
        }
    }
    updateSeatFocus();
    updateIdleInhibitors();
    if (oldRoot != root)
        Q_EMIT activeChanged();
    if (oldFocus != focus)
        Q_EMIT focusChanged();
    updateForeground();
    updateActiveBarStyle();
}

void AppWindowModel::activate(int windowId)
{
    if (rowOf(windowId) < 0)
        return;
    const int root = rootOf(windowId);
    touch(root);
    if (windowId != root)
        touch(windowId); // newest child = the one being activated
    setActive(windowId);
}

void AppWindowModel::minimize(int windowId)
{
    if (rootOf(windowId) == m_activeId)
        setActive(-1);
}

void AppWindowModel::minimizeAll()
{
    setActive(-1);
}

void AppWindowModel::close(int windowId)
{
    const int row = rowOf(windowId);
    if (row < 0)
        return;
    Q_EMIT closeRequested(windowId);
    const Window &w = m_windows.at(row);
    if (w.mock || !w.toplevel) {
        removeWindow(windowId);
        return;
    }
    w.toplevel->sendClose();
    if (m_killTimeoutMs <= 0 || !w.surface || !w.surface->client())
        return;
    QPointer<QWaylandClient> client = w.surface->client();
    QTimer::singleShot(m_killTimeoutMs, this, [this, windowId, client] {
        // Gone, or it answered with a dialog ("Save changes?"): leave it alone.
        if (rowOf(windowId) < 0 || newestChildOf(windowId) >= 0 || !client)
            return;
        // A shared client (xwayland-satellite) or one with other windows: signalling it would take
        // those down too. Only this window leaves the model.
        // Android's display service: also when this is its only window, and also when the window
        // only now turned out to be one of its.
        if (const int r = rowOf(windowId); r >= 0)
            protectAndroidClient(client->processId(), m_windows.at(r).waylandAppId);
        bool others = m_sharedPids.contains(client->processId());
        for (const Window &o : std::as_const(m_windows))
            others = others || (o.id != windowId && o.surface && o.surface->client() == client);
        if (others) {
            qInfo("tessera: window %d ignored close; pid %lld is shared, dropping the window only", windowId,
                  client->processId());
            removeWindow(windowId);
            return;
        }
        qInfo("tessera: window %d ignored close, sending SIGTERM to pid %lld", windowId, client->processId());
        client->kill(SIGTERM);
        QTimer::singleShot(m_killTimeoutMs, this, [this, windowId, client] {
            if (rowOf(windowId) >= 0 && client) {
                qInfo("tessera: pid %lld still alive, sending SIGKILL", client->processId());
                client->kill(SIGKILL);
            }
        });
    });
}

bool AppWindowModel::nestedPidNamespace(const QByteArray &procStatus)
{
    // "NSpid:\t4242\t17": the pid in our namespace, then in each namespace below it.
    for (const QByteArray &line : procStatus.split('\n')) {
        if (!line.startsWith("NSpid:"))
            continue;
        const QList<QByteArray> pids = line.mid(6).simplified().split(' ');
        int n = 0;
        for (const QByteArray &p : pids)
            n += p.isEmpty() ? 0 : 1;
        return n > 1;
    }
    return false;
}

bool AppWindowModel::processInContainer(qint64 pid)
{
    if (pid <= 0)
        return false;
    QFile f(QStringLiteral("/proc/%1/status").arg(pid));
    if (!f.open(QIODevice::ReadOnly))
        return false;
    return nestedPidNamespace(f.readAll());
}

bool AppWindowModel::isAndroidWindowAppId(const QString &waylandAppId)
{
    return waylandAppId.startsWith(QLatin1String("waydroid."), Qt::CaseInsensitive)
        || waylandAppId.compare(QLatin1String("Waydroid"), Qt::CaseInsensitive) == 0;
}

// Waydroid's display service must never be signalled (see close() in the header): remember its
// pid as shared as soon as one of its windows shows what it is.
void AppWindowModel::protectAndroidClient(qint64 pid, const QString &waylandAppId)
{
    if (pid <= 0 || m_sharedPids.contains(pid))
        return;
    const bool android = isAndroidWindowAppId(waylandAppId);
    if (!android && !processInContainer(pid))
        return;
    qInfo("tessera: pid %lld %s: its windows are closed, the process is never signalled", pid,
          android ? "shows Android windows" : "runs in a container");
    m_sharedPids.insert(pid);
}

void AppWindowModel::setSharedClientPid(qint64 pid, bool shared)
{
    if (pid <= 0)
        return;
    if (shared)
        m_sharedPids.insert(pid);
    else
        m_sharedPids.remove(pid);
}

void AppWindowModel::closeAll()
{
    const QList<Window> copy = m_windows;
    for (const Window &w : copy)
        close(w.id);
}

void AppWindowModel::removeWindow(int windowId)
{
    const int row = rowOf(windowId);
    if (row < 0)
        return;
    const Window removed = m_windows.at(row);
    beginRemoveRows({}, row, row);
    m_windows.removeAt(row);
    endRemoveRows();
    if (m_pendingId == windowId)
        m_pendingId = -1;
    // Orphaned dialogs move up to the removed window's parent (or become app windows).
    QList<int> promoted;
    for (Window &w : m_windows) {
        if (w.parentId == windowId) {
            w.parentId = removed.parentId;
            if (w.parentId < 0)
                promoted << w.id;
            emitRowChanged(w.id, {ParentWindowIdRole, RootWindowIdRole, EdgeToEdgeRole, BarStyleRole});
            configure(w);
        }
    }
    if (removed.pid > 0) {
        bool pidInUse = false;
        for (const Window &w : std::as_const(m_windows))
            pidInUse = pidInUse || w.pid == removed.pid;
        if (!pidInUse) {
            AppModel::instance()->forgetPid(removed.pid);
            m_pidBarStyle.remove(removed.pid);
        }
    }
    Q_EMIT countChanged();
    Q_EMIT windowRemoved(windowId);
    updateIdleInhibitors();

    if (windowId != m_activeId && windowId != m_focusId)
        return;
    int next = -1;
    if (removed.parentId >= 0) {
        next = removed.parentId; // dialog closed: back to its parent
    } else if (!promoted.isEmpty()) {
        next = promoted.first();
    } else if (!removed.appId.isEmpty()) {
        // App window closed: another window of the same app (MRU), else home.
        for (const Window &w : std::as_const(m_windows)) {
            if (w.parentId < 0 && w.appId == removed.appId) {
                next = w.id;
                break;
            }
        }
    }
    setActive(next);
}

bool AppWindowModel::requestScrollToTop()
{
    ShellState *st = ShellState::instance();
    const QString appId = st->property("appVisible").toBool() ? st->property("foregroundAppId").toString() : QString();
    Q_EMIT scrollToTopRequested(appId);
    if (appId.isEmpty())
        return false;
    QDBusMessage msg = QDBusMessage::createSignal(QStringLiteral("/org/tessera/Shell1"),
                                                  QStringLiteral("org.tessera.Shell1"), QStringLiteral("ScrollToTop"));
    msg << appId;
    if (m_busSender)
        return m_busSender(msg);
    if (Session::instance()->mock())
        return false;
    return QDBusConnection::sessionBus().send(msg);
}
