// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QAbstractListModel>
#include <QElapsedTimer>
#include <QHash>
#include <QJsonObject>
#include <QTimer>
#include <QtQml/qqmlregistration.h>
#include <functional>

#include "desktopentry.h"

class QQmlEngine;
class QJSEngine;
class QFileSystemWatcher;

// Installed applications from XDG .desktop files (or a fixed mock list when
// Session.mock). Sorted by display name. Launching sets WAYLAND_DISPLAY to our
// compositor socket and strips compositor-only environment.
//
// Sources: every Type=Application entry in $XDG_DATA_HOME/applications and
// $XDG_DATA_DIRS/*/applications (earlier dirs win for the same desktop id; a Hidden entry
// there masks the later ones), filtered by NoDisplay, Hidden, OnlyShowIn/NotShowIn against
// $XDG_CURRENT_DESKTOP (default and always including "Tessera") and TryExec. The directories
// (and their subdirectories; for a missing one, its nearest existing parent) are watched, so
// installs and removals show up live (500 ms debounce; no model reset when nothing changed).
//
// Android apps (Waydroid): waydroid writes ~/.local/share/applications/waydroid.<package>.desktop
// with Exec=waydroid app launch <package>. Those entries get isAndroid = true and androidPackage;
// a missing Icon= falls back to ~/.local/share/waydroid/data/icons/<package>.png. Their windows
// are mapped back by app_id (resolveAppId): an app_id of "waydroid.<package>", "<package>", or
// either followed by "." / "/" / ":" and more (activity names, task suffixes), maps to the entry
// with the longest matching package.
//
// Launch audit + shutdown safeguard: every process started here is logged at info level
// (category tessera.launch: desktop id, pid, argv). A command that would power off, reboot,
// halt or suspend the phone (LaunchGuard, also behind env / sh -c / terminal wrappers) is never
// started: it is logged as a warning and reported through launchFailed / launchRefused. Only the
// power module's slider powers off, through logind.
//
// Single instance: launch() of an app that already has a window activates that window. Windows
// match by resolved desktop id, Wayland app_id == desktop id or StartupWMClass (case-insensitive),
// or the Android prefix rule above. A launch whose process is still starting (alive, no window
// yet, younger than pendingLaunchMs) is not started a second time either.
//
// Roles: appId, name, genericName, comment, icon (theme name or path),
//        iconSource ("image://tessera/appicon/<appId>"), categories, keywords,
//        desktopFile, terminal, color (mock tint), glyph (mock symbolic icon),
//        addedAt, lastLaunched, launchCount,
//        actions ([{id, name, icon}] from the .desktop file's [Desktop Action x] groups),
//        isAndroid, androidPackage, dynamicIcon ("date" for the Calendar: AppIcon draws today's date)
class AppModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(int count READ count NOTIFY countChanged)
    Q_PROPERTY(bool mock READ mock CONSTANT)
    // ms a started process counts as "still starting" for the single-instance rule (default 20000).
    Q_PROPERTY(int pendingLaunchMs READ pendingLaunchMs WRITE setPendingLaunchMs NOTIFY pendingLaunchMsChanged)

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
        IsAndroidRole,    // bool: a Waydroid (Android) app
        AndroidPackageRole, // "com.example.app" for Android apps, else ""
        DynamicIconRole,  // "date" (Calendar: weekday + day drawn live) or ""
    };
    Q_ENUM(Roles)

    struct App {
        DesktopEntry entry;
        QString color;
        QString glyph;
        qint64 addedAt = 0;
        QString androidPackage; // non-empty = Android (Waydroid) app
        QString dynamicIcon;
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
    // Start an arbitrary command line inside our session (dev/tests). Logged and guarded like launches.
    Q_INVOKABLE bool launchCommand(const QString &commandLine);
    // Root window (windowId) of a running instance of appId, -1 if none (see "Single instance").
    Q_INVOKABLE int windowFor(const QString &appId) const;
    Q_INVOKABLE bool isAndroid(const QString &appId) const;
    Q_INVOKABLE void reload();
    // Show `icon` (icon name, file or resource path) for the Android app `package` instead of the
    // icon Waydroid exported for it; "" removes the override. Used by Tessera.Android for the
    // bundled app store, whose launcher entry carries Tessera's own artwork.
    void setAndroidIconOverride(const QString &package, const QString &icon);
    // Usage data shared by home screen, app library and search.
    Q_INVOKABLE int launchCount(const QString &appId) const;
    Q_INVOKABLE qint64 lastLaunched(const QString &appId) const;
    // Most recently launched apps first (installed ones only).
    Q_INVOKABLE QStringList recentApps(int limit = 8) const;
    // Forget all usage data (tests, privacy reset).
    Q_INVOKABLE void clearUsage();

    // Drop the pid -> app mapping (its windows are gone; pids get recycled).
    void forgetPid(qint64 pid)
    {
        m_pidToApp.remove(pid);
        m_startedAt.remove(pid);
    }
    // Milliseconds since startCommand() started `pid` (-1: not started here, or already taken).
    // take = true forgets it (AppWindowModel's launch trace takes it at the first frame).
    qint64 msSinceStart(qint64 pid, bool take = false);
    // Map a Wayland client (pid, app_id) back to a desktop id, "" if unknown.
    QString resolveAppId(qint64 pid, const QString &waylandAppId) const;
    const App *find(const QString &appId) const;
    // Environment for child processes.
    static QStringList childEnvironment();
    // childEnvironment() plus, for an edge-to-edge app (isEdgeToEdge), TESSERA_SAFE_AREA="t,r,b,l":
    // the safe-area insets of a full-screen window in the client's own units (surface units,
    // AppWindowModel.safeAreaInsets). startCommand() starts an app with this.
    QStringList environmentFor(const QString &appId) const;
    // A first-party Kit app (X-Tessera-App=true, or a mock stand-in for one): its windows are
    // configured full screen and it keeps its content inside the safe-area insets itself.
    Q_INVOKABLE bool isEdgeToEdge(const QString &appId) const;
    // An app that keeps a background process of its own (desktop key X-Tessera-Prewarm=true: the
    // browser's web engine). Its process is not ended when its last window closes.
    Q_INVOKABLE bool keepsBackgroundProcess(const QString &appId) const;
    // Starts `Exec --background` of every such app that has no window (no window appears, no
    // launch is recorded; the app's own launcher makes a second start harmless). Called by the
    // shell once at idle after boot. Returns how many were started; nothing in mock mode.
    Q_INVOKABLE int startBackgroundApps();
    // Start argv detached in the app environment, logged and refused for power commands. For C++
    // modules that start helpers (e.g. a URL opener): use this instead of QProcess::startDetached.
    // Returns the pid, or -1 (refused or failed; appId's launchFailed is emitted when appId is set).
    qint64 startCommand(const QStringList &argv, const QString &appId = QString());
    // The prewarmed host program for first-party apps ("" = none): $TESSERA_APPHOST, else
    // tessera-apphost next to the executable of an app that names its module, else in PATH.
    QString appHostProgram() const;
    // The launch message for AppPrewarmer when `argv` starts appId's own executable and the app
    // can be hosted (X-Tessera-Module, no window yet); an empty object otherwise.
    QJsonObject hostMessage(const QString &appId, const QStringList &argv) const;
    // Android package of a Waydroid desktop entry ("" when it is not one): Exec=waydroid app launch <pkg>,
    // or a desktop id "waydroid.<pkg>".
    static QString androidPackageOf(const DesktopEntry &e);
    // Tests: replace the process start (argv -> pid, -1 = failure); nullptr restores QProcess.
    using ProcessStarter = std::function<qint64(const QStringList &argv)>;
    void setProcessStarter(ProcessStarter starter) { m_starter = std::move(starter); }
    // Tests: let a ready AppPrewarmer host take launches although a process starter is set.
    void setHostInTests(bool on) { m_hostInTests = on; }
    // The environment a prewarmed host is started with: that of every edge-to-edge app.
    QStringList hostEnvironment() const;
    int pendingLaunchMs() const { return m_pendingLaunchMs; }
    void setPendingLaunchMs(int ms);
    // Desktop names OnlyShowIn/NotShowIn are matched against: $XDG_CURRENT_DESKTOP (':' list) + "Tessera".
    static QStringList currentDesktops();
    // Directories watched for changes (tests).
    QStringList watchedPaths() const;
    // Testing hook: override application directories (else XDG dirs / $TESSERA_APPLICATIONS_DIRS).
    void setApplicationDirs(const QStringList &dirs);

Q_SIGNALS:
    void countChanged();
    void launched(const QString &appId);
    void actionLaunched(const QString &appId, const QString &actionId);
    void launchCountChanged(const QString &appId);
    void launchFailed(const QString &appId, const QString &reason);
    // A launch was refused by the shutdown safeguard (reason e.g. "systemctl poweroff").
    void launchRefused(const QString &appId, const QStringList &argv, const QString &reason);
    // A process was started (after the audit log line).
    void processStarted(const QString &appId, const QStringList &argv, qint64 pid);
    void pendingLaunchMsChanged();

private:
    explicit AppModel(QObject *parent = nullptr);
    QStringList applicationDirs() const;
    void loadMock();
    void recordLaunch(const QString &appId);
    void loadUsage();
    bool startProcess(const QStringList &argv, const QString &appId);
    void watchDirectories(const QStringList &dirs);
    bool sameApps(const QList<App> &a, const QList<App> &b) const;
    QList<App> scanDesktopFiles();
    QHash<QString, QString> m_androidIcons; // package -> icon override
    // A started process of appId that has no window yet (see pendingLaunchMs).
    bool launchPending(const QString &appId);

    bool m_mock = false;
    QList<App> m_apps;
    QStringList m_dirsOverride;
    QHash<qint64, QString> m_pidToApp;
    // pid -> m_clock time of its start, until its first window shows a frame (launch latency).
    QHash<qint64, qint64> m_startedAt;
    QElapsedTimer m_clock;
    struct Pending {
        qint64 pid = 0;
        qint64 startedAt = 0;
    };
    QHash<QString, Pending> m_pending;
    int m_pendingLaunchMs = 20000;
    ProcessStarter m_starter;
    bool m_hostInTests = false;
    QFileSystemWatcher *m_watcher = nullptr;
    QTimer m_reloadTimer;
    struct Usage {
        int count = 0;
        qint64 last = 0;
    };
    QHash<QString, Usage> m_usage;
};
