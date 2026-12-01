// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QAbstractListModel>
#include <QHash>
#include <QTimer>
#include <QtQml/qqmlregistration.h>

#include "desktopentry.h"

class QQmlEngine;
class QJSEngine;
class QFileSystemWatcher;

// Installed applications from XDG .desktop files (or a fixed mock list when
// Session.mock). Sorted by display name. Launching sets WAYLAND_DISPLAY to our
// compositor socket and strips compositor-only environment.
//
// Roles: appId, name, genericName, comment, icon (theme name or path),
//        iconSource ("image://tessera/appicon/<appId>"), categories, keywords,
//        desktopFile, terminal, color (mock tint), glyph (mock symbolic icon),
//        addedAt, lastLaunched, launchCount,
//        actions ([{id, name, icon}] from the .desktop file's [Desktop Action x] groups)
class AppModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(int count READ count NOTIFY countChanged)
    Q_PROPERTY(bool mock READ mock CONSTANT)

public:
    enum Roles {
        AppIdRole = Qt::UserRole + 1,
        NameRole,
        GenericNameRole,
        CommentRole,
        IconRole,
        IconSourceRole,
        CategoriesRole,
        KeywordsRole,
        DesktopFileRole,
        TerminalRole,
        ColorRole,
        GlyphRole,
        AddedAtRole,      // qint64 ms since epoch (.desktop file birth/modification time), 0 if unknown
        LastLaunchedRole, // qint64 ms since epoch of the last launch(), 0 = never
        LaunchCountRole,  // launches through launch() (all surfaces), persisted in SettingsStore "usage"
        ActionsRole,      // QVariantList of {id, name, icon}; mock apps have 1-3
    };
    Q_ENUM(Roles)

    struct App {
        DesktopEntry entry;
        QString color;
        QString glyph;
        qint64 addedAt = 0;
    };

    static AppModel *instance();
    static AppModel *create(QQmlEngine *, QJSEngine *);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    int count() const { return int(m_apps.size()); }
    bool mock() const { return m_mock; }

    Q_INVOKABLE QVariantMap get(int row) const;
    Q_INVOKABLE QVariantMap app(const QString &appId) const;
    Q_INVOKABLE int indexOf(const QString &appId) const;
    // Case-insensitive match on name/genericName/keywords/id. Best first.
    Q_INVOKABLE QVariantList search(const QString &query, int limit = 20) const;
    // Activate a running window of this app, or start it. Mock: opens a mock window.
    Q_INVOKABLE bool launch(const QString &appId);
    // Run one of the app's desktop actions (`actions` role id), tracked like launch(). Mock: opens or
    // activates the app's mock window and emits actionLaunched. False for unknown apps/actions.
    Q_INVOKABLE bool launchAction(const QString &appId, const QString &actionId);
    Q_INVOKABLE QVariantList actions(const QString &appId) const;
    // Desktop id of the app whose .desktop file lists `mimeType` (e.g. "x-scheme-handler/tessera-settings"
    // for a URL scheme), "" if none. Mock mode has no such apps.
    Q_INVOKABLE QString handlerFor(const QString &mimeType) const;
    // Start `appId` with `url` substituted for %u/%U in its Exec line, in the compositor's session
    // environment, tracked like launch() (launch animation, switcher card). Mock: same as launch().
    Q_INVOKABLE bool launchWithUrl(const QString &appId, const QString &url);
    // Start an arbitrary command line inside our session (dev/tests).
    Q_INVOKABLE bool launchCommand(const QString &commandLine);
    Q_INVOKABLE void reload();
    // Usage data shared by home screen, app library and search.
    Q_INVOKABLE int launchCount(const QString &appId) const;
    Q_INVOKABLE qint64 lastLaunched(const QString &appId) const;
    // Most recently launched apps first (installed ones only).
    Q_INVOKABLE QStringList recentApps(int limit = 8) const;
    // Forget all usage data (tests, privacy reset).
    Q_INVOKABLE void clearUsage();

    // Drop the pid -> app mapping (its windows are gone; pids get recycled).
    void forgetPid(qint64 pid) { m_pidToApp.remove(pid); }
    // Map a Wayland client (pid, app_id) back to a desktop id, "" if unknown.
    QString resolveAppId(qint64 pid, const QString &waylandAppId) const;
    const App *find(const QString &appId) const;
    // Environment for child processes.
    static QStringList childEnvironment();
    // Testing hook: override application directories (else XDG dirs / $TESSERA_APPLICATIONS_DIRS).
    void setApplicationDirs(const QStringList &dirs);

Q_SIGNALS:
    void countChanged();
    void launched(const QString &appId);
    void actionLaunched(const QString &appId, const QString &actionId);
    void launchCountChanged(const QString &appId);
    void launchFailed(const QString &appId, const QString &reason);

private:
    explicit AppModel(QObject *parent = nullptr);
    QStringList applicationDirs() const;
    void loadMock();
    void loadDesktopFiles();
    void recordLaunch(const QString &appId);
    void loadUsage();
    bool startProcess(const QStringList &argv, const QString &appId);

    bool m_mock = false;
    QList<App> m_apps;
    QStringList m_dirsOverride;
    QHash<qint64, QString> m_pidToApp;
    QFileSystemWatcher *m_watcher = nullptr;
    QTimer m_reloadTimer;
    struct Usage {
        int count = 0;
        qint64 last = 0;
    };
    QHash<QString, Usage> m_usage;
};
