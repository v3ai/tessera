// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QAbstractListModel>
#include <QPointer>
#include <QSizeF>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;
class QWaylandXdgSurface;
class QWaylandXdgToplevel;
class QWaylandSurface;

// The window manager model: every app toplevel (xdg-shell) in MRU order
// (row 0 = most recently active). "Home" means activeWindowId == -1.
// Mock windows (no surface; drawn as placeholders by AppSurfaceView) exist so
// the switcher/launch flows work in tests and screenshots.
//
// Roles: windowId, appId (desktop id when resolvable), waylandAppId, title, name,
//        pid, surface, shellSurface (XdgSurface), toplevel, active, mock, color
class AppWindowModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(int count READ count NOTIFY countChanged)
    Q_PROPERTY(int activeWindowId READ activeWindowId NOTIFY activeChanged)
    Q_PROPERTY(QString activeAppId READ activeAppId NOTIFY activeChanged)
    // Size (logical px) sent to clients in configure events. W: appswitcher (AppWindowLayer)
    Q_PROPERTY(QSizeF windowSize READ windowSize WRITE setWindowSize NOTIFY windowSizeChanged)

public:
    enum Roles {
        WindowIdRole = Qt::UserRole + 1,
        AppIdRole,
        WaylandAppIdRole,
        TitleRole,
        NameRole,
        PidRole,
        SurfaceRole,
        ShellSurfaceRole,
        ToplevelRole,
        ActiveRole,
        MockRole,
        ColorRole,
    };
    Q_ENUM(Roles)

    static AppWindowModel *instance();
    static AppWindowModel *create(QQmlEngine *, QJSEngine *);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    int count() const { return int(m_windows.size()); }
    int activeWindowId() const { return m_activeId; }
    QString activeAppId() const;
    QSizeF windowSize() const { return m_windowSize; }
    void setWindowSize(const QSizeF &size);

    // Called by the compositor (Compositor.qml) for each new xdg toplevel.
    Q_INVOKABLE void addXdgToplevel(QObject *xdgSurface, QObject *toplevel);
    // Adds and activates a placeholder window. Returns its windowId.
    Q_INVOKABLE int addMockWindow(const QString &appId, const QString &title = QString(), const QString &color = QString());

    Q_INVOKABLE void activate(int windowId);
    Q_INVOKABLE void minimize(int windowId);
    // Go home: nothing active, windows stay alive in MRU order.
    Q_INVOKABLE void minimizeAll();
    // Politely ask the client to close (mock windows are removed at once).
    Q_INVOKABLE void close(int windowId);
    Q_INVOKABLE void closeAll();

    Q_INVOKABLE int rowOf(int windowId) const;
    Q_INVOKABLE int findByAppId(const QString &appId) const; // windowId or -1
    Q_INVOKABLE QVariantMap get(int row) const;
    Q_INVOKABLE QVariantMap window(int windowId) const { return get(rowOf(windowId)); }

Q_SIGNALS:
    void countChanged();
    void activeChanged();
    void windowSizeChanged();
    void windowAdded(int windowId);
    void windowRemoved(int windowId);

private:
    explicit AppWindowModel(QObject *parent = nullptr);
    struct Window {
        int id = 0;
        QString appId;
        QString waylandAppId;
        QString title;
        qint64 pid = 0;
        bool mock = false;
        QString color;
        QPointer<QWaylandXdgSurface> xdgSurface;
        QPointer<QWaylandXdgToplevel> toplevel;
        QPointer<QWaylandSurface> surface;
    };
    void insertFront(const Window &w);
    void removeWindow(int windowId);
    void setActive(int windowId);
    void configure(const Window &w);
    void touch(int windowId);

    QList<Window> m_windows;
    int m_nextId = 1;
    int m_activeId = -1;
    QSizeF m_windowSize;
};
