// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QAbstractListModel>
#include <QColor>
#include <QMarginsF>
#include <QPointer>
#include <QSet>
#include <QSizeF>
#include <functional>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;
class QWaylandCompositor;
class QWaylandXdgSurface;
class QWaylandXdgToplevel;
class QWaylandSurface;
class QDBusMessage;

// The window manager model: every app toplevel (xdg-shell) in MRU order
// (row 0 = most recently active). "Home" means activeWindowId == -1.
// Mock windows (no surface; drawn as placeholders by AppSurfaceView) exist so
// the switcher/launch flows work in tests and screenshots.
//
// App windows vs dialogs: a toplevel with an xdg parent (file chooser, About,
// preferences) is a *child*. activeWindowId is always a root (parentless)
// window - the app on screen; its children are drawn above it and the newest
// one gets keyboard focus (focusWindowId). Switchers show roots only
// (parentWindowId < 0). Closing a dialog returns to its parent, closing an app
// window falls back to another window of the same app, then home.
//
// Sizes: windowSize / fullscreenSize are in shell logical points. Clients are
// configured in surface units = points / surfaceScale (Compositor.qml sets
// surfaceScale = output.scaleFactor / devicePixelRatio; FP4: 3 / 2.75).
//
// Edge to edge (docs/specs/foundations.md 2.3): the app windows of first-party Kit apps
// (AppModel.isEdgeToEdge: X-Tessera-App=true) are configured to the whole screen
// (fullscreenSize, with the maximized state) and draw under the status bar and the home
// indicator; they keep their content out of those regions with the safe-area insets the shell
// hands them (`safeArea`, points; `safeAreaInsets()` is the same in the client's units):
//   - at launch: TESSERA_SAFE_AREA="top,right,bottom,left" in the environment (AppModel),
//   - live: the D-Bus signal org.tessera.Shell1.SafeAreaChanged(s insets) from /org/tessera/Shell1
//     whenever they change (the keyboard replaces the bottom inset while it is up), and the method
//     org.tessera.Shell1.SafeArea(s appId) for a Kit app started without the variable
//     (shell/src/appbus.h).
// Every other client (GTK/Qt desktop apps, Android, X11) keeps the app area below the status bar
// (windowSize); the shell fills the strip above it with the colour of the client's top edge
// (`topColor`, sampled by EdgeColorSampler in AppSurfaceView).
//
// Status bar style (`barStyle` role, `activeBarStyle`): the colour of the status bar content over
// the window, "dark" (dark glyphs, light app top) or "light". Kit apps report theirs
// (setStatusBarStyle, D-Bus org.tessera.Shell1.SetStatusBarStyle); before a report and for
// windows that never report it follows the appearance (light content in dark mode). Other
// clients: the luminance of their sampled top colour.
//
// Idle inhibit: idleInhibitors counts windows of the active root (and its dialogs)
// whose surface holds a zwp_idle_inhibitor_v1 (none while locked: the app is hidden); shell/Main.qml mirrors it into
// PowerController.inhibitIdle()/uninhibitIdle(), so video playback keeps the screen on.
//
// Keyboard focus: the focus window gets the seat's keyboard focus unless the
// shell is locked or a shell text overlay (search) is open. Qt focus/text-input
// focus is moved by AppWindowLayer (ShellSurfaceItem.takeFocus()).
//
// Roles: windowId, appId (desktop id when resolvable), waylandAppId, title, name,
//        pid, surface, shellSurface (XdgSurface), toplevel, active (root on screen),
//        focused, parentWindowId (-1 = app window), rootWindowId, fullscreen,
//        mock, color, isAndroid (a Waydroid app window, AppModel.isAndroid),
//        edgeToEdge (configured full screen, see above), topColor (sampled colour of the client's
//        top edge, invalid until sampled; mock windows: their tint), barStyle ("dark" | "light";
//        mock Kit windows report the one legible over their tint)
class AppWindowModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(int count READ count NOTIFY countChanged)
    // Root window on screen, -1 = home.
    Q_PROPERTY(int activeWindowId READ activeWindowId NOTIFY activeChanged)
    Q_PROPERTY(QString activeAppId READ activeAppId NOTIFY activeChanged)
    // Window with keyboard focus: the active root or its newest dialog, -1 = none.
    Q_PROPERTY(int focusWindowId READ focusWindowId NOTIFY focusChanged)
    // The active root window is fullscreen (client request).
    Q_PROPERTY(bool activeFullscreen READ activeFullscreen NOTIFY activeChanged)
    // Size (logical points) of normal app windows. W: appswitcher (AppWindowLayer)
    Q_PROPERTY(QSizeF windowSize READ windowSize WRITE setWindowSize NOTIFY windowSizeChanged)
    // Size (logical points) of fullscreen windows. W: appswitcher (AppWindowLayer)
    Q_PROPERTY(QSizeF fullscreenSize READ fullscreenSize WRITE setFullscreenSize NOTIFY fullscreenSizeChanged)
    // Safe-area insets of an edge-to-edge window, points: {top, right, bottom, left}. Bottom is 0
    // while the keyboard shortens the windows. W: appswitcher (AppWindowLayer)
    Q_PROPERTY(QVariantMap safeArea READ safeArea WRITE setSafeArea NOTIFY safeAreaChanged)
    // Status bar content over the active root window: "dark", "light", or "" (home, fullscreen).
    Q_PROPERTY(QString activeBarStyle READ activeBarStyle NOTIFY activeBarStyleChanged)
    // Item units per client surface unit. W: core (Compositor.qml)
    Q_PROPERTY(qreal surfaceScale READ surfaceScale WRITE setSurfaceScale NOTIFY surfaceScaleChanged)
    // ms to wait after close() before SIGTERM/SIGKILL of an unresponsive client.
    // Number of idle inhibitors held by windows on screen (the active root and its
    // dialogs): zwp_idle_inhibitor_v1 surfaces (video players), plus setIdleInhibit()
    // on mock windows. The shell forwards it to PowerController (Main.qml).
    Q_PROPERTY(int idleInhibitors READ idleInhibitors NOTIFY idleInhibitorsChanged)
    Q_PROPERTY(int killTimeoutMs READ killTimeoutMs WRITE setKillTimeoutMs NOTIFY killTimeoutMsChanged)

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
        FocusedRole,
        ParentWindowIdRole,
        RootWindowIdRole,
        FullscreenRole,
        IsAndroidRole,
        EdgeToEdgeRole,
        TopColorRole,
        BarStyleRole,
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
    int focusWindowId() const { return m_focusId; }
    bool activeFullscreen() const;
    QSizeF windowSize() const { return m_windowSize; }
    void setWindowSize(const QSizeF &size);
    QSizeF fullscreenSize() const { return m_fullscreenSize; }
    void setFullscreenSize(const QSizeF &size);
    qreal surfaceScale() const { return m_surfaceScale; }
    void setSurfaceScale(qreal scale);
    QVariantMap safeArea() const;
    void setSafeArea(const QVariantMap &insets);
    QMarginsF safeAreaMargins() const { return m_safeArea; }
    // The insets in the client's units (points / surfaceScale, rounded up), "top,right,bottom,left";
    // the value of TESSERA_SAFE_AREA and of the D-Bus signal. "" while no safe area is set.
    Q_INVOKABLE QString safeAreaInsets() const;
    QString activeBarStyle() const;
    int idleInhibitors() const { return m_idleInhibitors; }
    int killTimeoutMs() const { return m_killTimeoutMs; }
    void setKillTimeoutMs(int ms);

    // Called by the compositor (Compositor.qml) for each new xdg toplevel.
    Q_INVOKABLE void addXdgToplevel(QObject *xdgSurface, QObject *toplevel);
    // Adds and activates a placeholder window. Returns its windowId.
    Q_INVOKABLE int addMockWindow(const QString &appId, const QString &title = QString(), const QString &color = QString());

    // Bring a window (or, for a dialog, its app window) to the front.
    Q_INVOKABLE void activate(int windowId);
    Q_INVOKABLE void minimize(int windowId);
    // Go home: nothing active, windows stay alive in MRU order.
    Q_INVOKABLE void minimizeAll();
    // Politely ask the client to close (mock windows are removed at once). If the
    // window is still there after killTimeoutMs and shows no dialog, the client
    // process gets SIGTERM, then SIGKILL.
    // A client that serves windows of several apps (xwayland-satellite: every X11 window) or
    // still has other windows is never signalled: when such a window ignores close(), it is only
    // dropped from the model.
    //
    // The same holds for Android: every Android window belongs to one client, Waydroid's
    // display service (the hardware composer inside the container), and that process runs
    // under the session user's own uid, so a signal from the shell does reach it. Ending it
    // restarts Android's whole display stack and with it every Android app. A client is taken
    // for that (and marked shared by itself) when one of its windows has an Android app id
    // ("waydroid.<package>", "Waydroid") or when its process lives in another PID namespace
    // (a container: processInContainer()).
    Q_INVOKABLE void close(int windowId);
    Q_INVOKABLE void closeAll();
    // Mark a client process as shared (the shell does this for xwayland-satellite).
    Q_INVOKABLE void setSharedClientPid(qint64 pid, bool shared);
    Q_INVOKABLE bool isSharedClientPid(qint64 pid) const { return m_sharedPids.contains(pid); }
    // True when process `pid` runs in a PID namespace below ours (LXC: Waydroid). Read from the
    // "NSpid:" line of /proc/<pid>/status, which lists one pid per nested namespace and is
    // readable for every process. False when the process is gone or the kernel has no such line.
    static bool processInContainer(qint64 pid);
    // The same from the text of a /proc/<pid>/status file (tests).
    static bool nestedPidNamespace(const QByteArray &procStatus);
    // An app id only Waydroid's windows carry.
    static bool isAndroidWindowAppId(const QString &waylandAppId);
    // Idle inhibit of a mock window (stands in for a client's zwp_idle_inhibitor_v1).
    Q_INVOKABLE void setIdleInhibit(int windowId, bool inhibit);
    // Sampled colour of a window's top edge (AppSurfaceView); an invalid colour forgets it.
    Q_INVOKABLE void setTopColor(int windowId, const QColor &color);
    // Status bar style a Kit app reports for its windows: "dark", "light", or "" (follow the
    // appearance). By process (the D-Bus caller's pid) or by window (tests, mock windows).
    // Returns the number of windows it applied to.
    Q_INVOKABLE int setStatusBarStyle(qint64 pid, const QString &style);
    Q_INVOKABLE bool setWindowStatusBarStyle(int windowId, const QString &style);
    // Insets for appId's windows ("" when the app does not draw edge to edge).
    Q_INVOKABLE QString safeAreaInsetsFor(const QString &appId) const;
    // Pure helpers (unit tests): the status bar content over a colour (luma > 0.6: "dark"), and the
    // insets string of `points` margins at `surfaceScale`.
    static QString barStyleOver(const QColor &color);
    static QString insetsString(const QMarginsF &points, qreal surfaceScale);

    Q_INVOKABLE int rowOf(int windowId) const;
    // Status bar tap (motion spec 3.7): asks the foreground app to scroll its primary list to the top.
    // Sends org.tessera.Shell1.ScrollToTop(s appId) on the session bus from /org/tessera/Shell1 when an
    // app is in the foreground (not in mock mode unless a test sender is installed), and always emits
    // scrollToTopRequested(appId) for shell surfaces ("" = no app: e.g. Notification Center's list).
    // Returns true when the bus signal was sent.
    Q_INVOKABLE bool requestScrollToTop();
    // Tests: replace the session-bus send (nullptr restores it).
    using BusSender = std::function<bool(const QDBusMessage &)>;
    void setBusSender(BusSender sender) { m_busSender = std::move(sender); }
    // Root (app) window of appId or -1.
    Q_INVOKABLE int findByAppId(const QString &appId) const;
    // First root window (MRU order) for which match(appId, waylandAppId, pid) is true, -1 if none.
    using RootMatcher = std::function<bool(const QString &appId, const QString &waylandAppId, qint64 pid)>;
    int findRoot(const RootMatcher &match) const;
    Q_INVOKABLE QVariantMap get(int row) const;
    Q_INVOKABLE QVariantMap window(int windowId) const { return get(rowOf(windowId)); }
    // Root window of windowId (itself for app windows), -1 if unknown.
    Q_INVOKABLE int rootOf(int windowId) const;

Q_SIGNALS:
    void countChanged();
    void activeChanged();
    void focusChanged();
    void windowSizeChanged();
    void fullscreenSizeChanged();
    void surfaceScaleChanged();
    void killTimeoutMsChanged();
    void idleInhibitorsChanged();
    void windowAdded(int windowId);
    void windowRemoved(int windowId);
    // close(windowId) was called: the client is about to be asked to close (AppSuspender
    // continues a frozen one so that it can answer).
    void closeRequested(int windowId);
    void scrollToTopRequested(const QString &appId);
    void safeAreaChanged();
    void activeBarStyleChanged();

private:
    explicit AppWindowModel(QObject *parent = nullptr);
    struct Window {
        int id = 0;
        int parentId = -1;
        QString appId;
        QString waylandAppId;
        QString title;
        qint64 pid = 0;
        bool mock = false;
        bool fullscreen = false;
        bool mockInhibit = false;
        bool edgeToEdge = false;
        QString color;
        QColor topColor;
        QString reportedBarStyle;
        QPointer<QWaylandXdgSurface> xdgSurface;
        QPointer<QWaylandXdgToplevel> toplevel;
        QPointer<QWaylandSurface> surface;
    };
    void insertFront(const Window &w);
    void removeWindow(int windowId);
    // Make windowId's root the active window and focus windowId (or, for a root,
    // its newest child). -1 = home.
    void setActive(int windowId);
    void configure(const Window &w);
    QString barStyleOf(const Window &w) const;
    void updateActiveBarStyle();
    void updateEdgeToEdge(int windowId);
    void sendSafeArea();
    void configureAll();
    void touch(int windowId);
    void emitRowChanged(int windowId, const QList<int> &roles);
    void updateSeatFocus();
    void reassertSeatFocus();
    void updateForeground();
    void updateIdleInhibitors();
    void setParent(int windowId, QWaylandXdgToplevel *parentToplevel);
    int windowIdOf(const QWaylandXdgToplevel *toplevel) const;
    int newestChildOf(int windowId) const;
    bool focusAllowed() const;

    QList<Window> m_windows;
    int m_nextId = 1;
    int m_activeId = -1;
    int m_focusId = -1;
    // Window that appeared while locked; activated on unlock.
    int m_pendingId = -1;
    QSizeF m_windowSize;
    QSizeF m_fullscreenSize;
    qreal m_surfaceScale = 1.0;
    QMarginsF m_safeArea;
    bool m_hasSafeArea = false;
    QString m_activeBarStyle;
    QString m_sentInsets;
    // Status bar styles reported by processes (pid -> style), also before their first window maps.
    QHash<qint64, QString> m_pidBarStyle;
    bool m_appModelHooked = false;
    void hookAppModel();
    int m_killTimeoutMs = 3000;
    QSet<qint64> m_sharedPids;
    void protectAndroidClient(qint64 pid, const QString &waylandAppId);
    int m_idleInhibitors = 0;
    QPointer<QWaylandCompositor> m_compositor;
    BusSender m_busSender;
};
