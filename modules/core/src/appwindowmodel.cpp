// SPDX-License-Identifier: GPL-3.0-or-later
#include "appwindowmodel.h"

#include "appmodel.h"
#include "shellstate.h"

#include <QJSEngine>
#include <QtWaylandCompositor/QWaylandClient>
#include <QtWaylandCompositor/QWaylandCompositor>
#include <QtWaylandCompositor/QWaylandSeat>
#include <QtWaylandCompositor/QWaylandSurface>
#include <QtWaylandCompositor/QWaylandXdgSurface>
#include <QtWaylandCompositor/QWaylandXdgToplevel>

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

int AppWindowModel::rowOf(int windowId) const
{
    for (int i = 0; i < m_windows.size(); ++i)
        if (m_windows.at(i).id == windowId)
            return i;
    return -1;
}

int AppWindowModel::findByAppId(const QString &appId) const
{
    for (const Window &w : m_windows)
        if (w.appId == appId || (!w.waylandAppId.isEmpty() && w.waylandAppId == appId))
            return w.id;
    return -1;
}

void AppWindowModel::setWindowSize(const QSizeF &size)
{
    if (m_windowSize == size)
        return;
    m_windowSize = size;
    Q_EMIT windowSizeChanged();
    for (const Window &w : std::as_const(m_windows))
        configure(w);
}

void AppWindowModel::configure(const Window &w)
{
    if (!w.toplevel || m_windowSize.isEmpty())
        return;
    QList<QWaylandXdgToplevel::State> states{QWaylandXdgToplevel::MaximizedState};
    if (w.id == m_activeId)
        states << QWaylandXdgToplevel::ActivatedState;
    w.toplevel->sendConfigure(m_windowSize.toSize(), states);
}

void AppWindowModel::insertFront(const Window &w)
{
    beginInsertRows({}, 0, 0);
    m_windows.prepend(w);
    endInsertRows();
    Q_EMIT countChanged();
    Q_EMIT windowAdded(w.id);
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
    if (w.surface && w.surface->client())
        w.pid = w.surface->client()->processId();
    w.appId = AppModel::instance()->resolveAppId(w.pid, w.waylandAppId);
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
        win.appId = AppModel::instance()->resolveAppId(win.pid, win.waylandAppId);
        Q_EMIT dataChanged(index(row), index(row), {AppIdRole, WaylandAppIdRole, NameRole});
        if (id == m_activeId)
            Q_EMIT activeChanged();
        ShellState::instance()->setForegroundAppId(activeAppId());
    });
    if (w.surface)
        connect(w.surface, &QWaylandSurface::surfaceDestroyed, this, [this, id] { removeWindow(id); });
    connect(xdgSurface, &QObject::destroyed, this, [this, id] { removeWindow(id); });

    insertFront(w);
    setActive(id);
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

void AppWindowModel::setActive(int windowId)
{
    if (windowId >= 0 && rowOf(windowId) < 0)
        windowId = -1;
    const int old = m_activeId;
    if (old == windowId)
        return;
    m_activeId = windowId;
    for (int id : {old, windowId}) {
        const int row = rowOf(id);
        if (row >= 0) {
            Q_EMIT dataChanged(index(row), index(row), {ActiveRole});
            configure(m_windows.at(row));
        }
    }
    if (windowId >= 0) {
        const Window &w = m_windows.at(rowOf(windowId));
        if (w.surface && w.surface->compositor() && w.surface->compositor()->defaultSeat())
            w.surface->compositor()->defaultSeat()->setKeyboardFocus(w.surface);
    }
    Q_EMIT activeChanged();
    ShellState::instance()->setForegroundAppId(activeAppId());
}

void AppWindowModel::activate(int windowId)
{
    if (rowOf(windowId) < 0)
        return;
    touch(windowId);
    setActive(windowId);
}

void AppWindowModel::minimize(int windowId)
{
    if (windowId == m_activeId)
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
    const Window &w = m_windows.at(row);
    if (w.mock || !w.toplevel) {
        removeWindow(windowId);
        return;
    }
    w.toplevel->sendClose();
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
    beginRemoveRows({}, row, row);
    m_windows.removeAt(row);
    endRemoveRows();
    Q_EMIT countChanged();
    Q_EMIT windowRemoved(windowId);
    if (windowId == m_activeId)
        setActive(-1); // closing the foreground app returns home
}
