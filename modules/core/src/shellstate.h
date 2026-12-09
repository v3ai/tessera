// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QRectF>
#include <QTime>
#include <QTimer>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;
class QSettings;
class QFileSystemWatcher;

// The shared UI state of the shell. The writers of each property are listed in
// "W:" below; this list mirrors the "Writes:" line of each module README (the
// source of truth, enforced by ctest legal.shellstate_writes); everybody may read. Other modules that want a change call the owner's API or,
// for overlays, may only *close* them (set xxxOpen = false) or call
// dismissOverlays()/goHome(). "progress" properties are 0..1 (may overshoot)
// and track interactive gestures so other layers (wallpaper dim, status bar)
// can follow a drag frame-by-frame.
class ShellState : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    // --- lock / power --------------------------------------------------------
    // W: lockscreen (unlock), power (lock), core (lock()). Default: true on device, false in mock.
    Q_PROPERTY(bool locked MEMBER m_locked NOTIFY lockedChanged)
    // 0 = lock screen fully covering, 1 = fully swiped away. W: lockscreen
    Q_PROPERTY(qreal lockProgress MEMBER m_lockProgress NOTIFY lockProgressChanged)
    // Display on/off (blanked). W: power
    Q_PROPERTY(bool screenOn MEMBER m_screenOn NOTIFY screenOnChanged)
    // Power-off slider sheet visible. W: power, controlcenter (opens it from the power control)
    Q_PROPERTY(bool powerMenuOpen MEMBER m_powerMenuOpen NOTIFY powerMenuOpenChanged)
    // The owner was recognised (face match) while locked; notifications reveal their previews
    // (biometrics 7.4, CO-1). W: lockscreen. Only true while locked: core clears it when the device
    // unlocks or the screen turns off, and ignores a true write while unlocked or blanked.
    Q_PROPERTY(bool lockAuthenticated READ lockAuthenticated WRITE setLockAuthenticated NOTIFY lockAuthenticatedChanged)

    // --- overlays (W: the named module; anyone may set false to dismiss) ------
    Q_PROPERTY(bool ccOpen MEMBER m_ccOpen NOTIFY ccOpenChanged)                 // W: controlcenter
    Q_PROPERTY(qreal ccProgress MEMBER m_ccProgress NOTIFY ccProgressChanged)     // W: controlcenter
    Q_PROPERTY(bool ncOpen MEMBER m_ncOpen NOTIFY ncOpenChanged)                 // W: notifications
    Q_PROPERTY(qreal ncProgress MEMBER m_ncProgress NOTIFY ncProgressChanged)     // W: notifications
    // Continuous cover-sheet position while unlocked: 0 = away, 1 = covering the screen (lockscreen 11.1).
    // The lock screen draws the sheet when locked || ncShown > 0.
    Q_PROPERTY(qreal ncShown MEMBER m_ncShown NOTIFY ncShownChanged)             // W: notifications
    Q_PROPERTY(bool switcherOpen MEMBER m_switcherOpen NOTIFY switcherOpenChanged) // W: appswitcher
    Q_PROPERTY(qreal switcherProgress MEMBER m_switcherProgress NOTIFY switcherProgressChanged) // W: appswitcher
    // Vera (the voice assistant) overlay is up: listening, thinking or showing a reply. W: voice
    Q_PROPERTY(bool voiceOpen MEMBER m_voiceOpen NOTIFY voiceOpenChanged)
    Q_PROPERTY(bool searchOpen MEMBER m_searchOpen NOTIFY searchOpenChanged)     // W: homescreen (open), search (close)
    Q_PROPERTY(qreal searchProgress MEMBER m_searchProgress NOTIFY searchProgressChanged) // W: homescreen (pull), search

    // --- home screen ----------------------------------------------------------
    Q_PROPERTY(bool editMode MEMBER m_editMode NOTIFY editModeChanged)           // W: homescreen
    Q_PROPERTY(int homePage MEMBER m_homePage NOTIFY homePageChanged)            // W: homescreen
    // Continuous pager position: -1 = Today page, 0 = first app page, n-1 = last page, n = App Library;
    // fractions while swiping. Lets the wallpaper blur/dim without a module edge (homescreen CORE-4).
    Q_PROPERTY(qreal homePosition MEMBER m_homePosition NOTIFY homePositionChanged) // W: homescreen
    // How much of the App Library the pager shows, 0..1, following the finger (the wallpaper dims and
    // blurs with it instead of springing on appLibraryOpen). -1: no home screen reports it (then
    // appLibraryOpen decides). W: homescreen
    Q_PROPERTY(qreal appLibraryShown MEMBER m_appLibraryShown NOTIFY appLibraryShownChanged)
    Q_PROPERTY(bool folderOpen MEMBER m_folderOpen NOTIFY folderOpenChanged)     // W: homescreen
    Q_PROPERTY(bool appLibraryOpen MEMBER m_appLibraryOpen NOTIFY appLibraryOpenChanged) // W: homescreen
    // Scene rect of the icon/row that launched the current app (zoom origin). R: appswitcher (which also clears launchingAppId once the launch resolved).
    // W: whoever launches, right before AppModel.launch: homescreen, applibrary, search,
    //    notifications, controlcenter
    // launchSerial bumps once per launch request: on every write of a non-empty launchingAppId (even
    // when the value is the same), so readers can tell a fresh request from a stale one and can restart a
    // splash for a second launch of the same icon. Writing launchOrigin alone does not bump, and clearing
    // launchingAppId does not either. Launchers should call beginLaunch(appId, rect), which sets the origin
    // first and then the id, so both are consistent when launchSerialChanged is emitted.
    Q_PROPERTY(QRectF launchOrigin MEMBER m_launchOrigin WRITE setLaunchOrigin NOTIFY launchOriginChanged)
    Q_PROPERTY(QString launchingAppId MEMBER m_launchingAppId WRITE setLaunchingAppId NOTIFY launchingAppIdChanged) // W: as launchOrigin
    Q_PROPERTY(int launchSerial READ launchSerial NOTIFY launchSerialChanged) // R: appswitcher; W: core
    // App to open once the device is unlocked ("" = none). W: notifications, lockscreen (set by the one
    // that asks to unlock, cleared by lockscreen after it launched the app or when the unlock is cancelled).
    Q_PROPERTY(QString pendingLaunchAppId MEMBER m_pendingLaunchAppId NOTIFY pendingLaunchAppIdChanged)

    // --- calls ------------------------------------------------------------------
    // A phone call exists (ringing, dialing, active, held). W: shell (bound to Telephony.callState).
    Q_PROPERTY(bool callActive MEMBER m_callActive NOTIFY callActiveChanged)

    // --- apps (mirrors AppWindowModel; read-only, W: core) ---------------------
    // App id of the foreground window: its desktop id when known, else its
    // Wayland app_id, else "window:<windowId>". "" when home is in front.
    Q_PROPERTY(QString foregroundAppId READ foregroundAppId NOTIFY foregroundAppIdChanged)
    // An app window is in front (AppWindowModel.activeWindowId >= 0).
    Q_PROPERTY(bool appVisible READ appVisible NOTIFY appVisibleChanged)
    // The foreground window asked for fullscreen: status bar and home indicator hide.
    Q_PROPERTY(bool appFullscreen READ appFullscreen NOTIFY appFullscreenChanged)

    // --- keyboard -------------------------------------------------------------
    Q_PROPERTY(bool keyboardVisible MEMBER m_keyboardVisible NOTIFY keyboardVisibleChanged) // W: keyboard
    Q_PROPERTY(qreal keyboardHeight MEMBER m_keyboardHeight NOTIFY keyboardHeightChanged)   // W: keyboard

    // --- preferences (persisted unless Session.ephemeral) --------------------
    Q_PROPERTY(bool darkMode MEMBER m_darkMode NOTIFY darkModeChanged)           // W: controlcenter, setup; the Settings app through shell.conf (live)
    // "light" | "dark" | "auto". Setting it applies darkMode at once; "auto" then follows the
    // day/night schedule (dark 19:00-07:00) by flipping darkMode at each switch, so a manual
    // toggle in between holds until the next switch. W: setup; the Settings app through shell.conf (live); ShellState itself keeps it at light/dark when darkMode is written directly (not while "auto")
    Q_PROPERTY(QString appearanceMode MEMBER m_appearanceMode WRITE setAppearanceMode NOTIFY appearanceModeChanged)
    Q_PROPERTY(bool doNotDisturb MEMBER m_doNotDisturb NOTIFY doNotDisturbChanged) // W: controlcenter, core (LiveSettings Focus schedule); the Settings app through shell.conf
    Q_PROPERTY(bool rotationLocked MEMBER m_rotationLocked NOTIFY rotationLockedChanged) // W: controlcenter
    Q_PROPERTY(bool lowPowerMode MEMBER m_lowPowerMode NOTIFY lowPowerModeChanged) // W: controlcenter, power; the Settings app through shell.conf
    Q_PROPERTY(bool reduceMotion MEMBER m_reduceMotion NOTIFY reduceMotionChanged) // W: setup (later: settings)
    Q_PROPERTY(bool setupComplete MEMBER m_setupComplete NOTIFY setupCompleteChanged) // W: setup

    // --- orientation ----------------------------------------------------------
    // Degrees the UI is rotated: 0 (portrait), 90, 180, 270. W: services (Rotation) unless rotationLocked
    Q_PROPERTY(int orientation MEMBER m_orientation NOTIFY orientationChanged)

    // --- gesture arbitration --------------------------------------------------
    // Name of the system gesture currently tracking a finger ("" = none).
    // W: EdgeSwipeArea (core); homescreen ("homedrag" while an icon is lifted, cleared on drop).
    // Exclusive EdgeSwipeAreas stay passive while it names another gesture.
    Q_PROPERTY(QString activeGesture MEMBER m_activeGesture NOTIFY activeGestureChanged)

public:
    static ShellState *instance();
    static ShellState *create(QQmlEngine *, QJSEngine *);

    QString foregroundAppId() const { return m_foregroundAppId; }
    bool appVisible() const { return m_appVisible; }
    bool appFullscreen() const { return m_appFullscreen; }
    bool lockAuthenticated() const { return m_lockAuthenticated; }
    void setLockAuthenticated(bool on);
    // Called by AppWindowModel only.
    void setForeground(const QString &appId, bool visible, bool fullscreen);

    QRectF launchOrigin() const { return m_launchOrigin; }
    void setLaunchOrigin(const QRectF &r);
    QString launchingAppId() const { return m_launchingAppId; }
    void setLaunchingAppId(const QString &id);
    int launchSerial() const { return m_launchSerial; }
    QString appearanceMode() const { return m_appearanceMode; }
    void setAppearanceMode(const QString &mode);
    // True between 19:00 and 07:00 (Session.fakeTime when set).
    static bool isNight(const QTime &t);
    // Re-evaluate the "auto" schedule now (also runs every minute).
    Q_INVOKABLE void evaluateAppearance();
    // Persisted preferences live in this INI (default <configDir>/shell.conf, off under Session.ephemeral).
    // The file is watched: edits made by another process (Settings) are merged into the live state within
    // ~50 ms, and a property written here only touches its own key. Tests may point it at a temp file;
    // an empty path turns persistence off.
    Q_INVOKABLE void setConfigFile(const QString &path);
    Q_INVOKABLE QString configFile() const { return m_configPath; }
    // Re-read the file now (the watcher calls this after a short debounce).
    Q_INVOKABLE void reloadPersisted();
    // Light the screen for an event (notification, call). Power listens (shell wires it).
    Q_INVOKABLE void requestWake(const QString &reason = QString());

    // Atomic launch request: sets launchOrigin (when `origin` is a valid rect), then launchingAppId; bumps
    // launchSerial exactly once.
    Q_INVOKABLE void beginLaunch(const QString &appId, const QRectF &origin = QRectF());

    // Close CC, NC, search, switcher, folders, app library, power menu.
    Q_INVOKABLE void dismissOverlays();
    // dismissOverlays() + leave edit mode + minimize all app windows. The home page only resets to the first
    // one when this press dismissed nothing (no app, overlay, folder, edit mode or switcher): the first press
    // closes what is open, the second goes to the first page.
    Q_INVOKABLE void goHome();
    // Lock the device (also dismisses overlays).
    Q_INVOKABLE void lock();
    // Apply several properties at once; returns names that do not exist.
    Q_INVOKABLE QStringList apply(const QVariantMap &values);
    // Restore all defaults (tests).
    Q_INVOKABLE void reset();
    // Device defaults for persisted preferences (DeviceCapabilities: the performance tier, e.g.
    // reduceMotion on "minimal"). Applied to every such key shell.conf does not have, now and after
    // each load; never written to the file, so a choice the user makes always wins.
    void setTierDefaults(const QVariantMap &defaults);
    QVariantMap tierDefaults() const { return m_tierDefaults; }

Q_SIGNALS:
    void lockedChanged();
    void lockProgressChanged();
    void screenOnChanged();
    void powerMenuOpenChanged();
    void lockAuthenticatedChanged();
    void ccOpenChanged();
    void ccProgressChanged();
    void ncOpenChanged();
    void ncProgressChanged();
    void switcherOpenChanged();
    void switcherProgressChanged();
    void searchOpenChanged();
    void voiceOpenChanged();
    void searchProgressChanged();
    void editModeChanged();
    void homePageChanged();
    void folderOpenChanged();
    void appLibraryOpenChanged();
    void launchOriginChanged();
    void launchingAppIdChanged();
    void launchSerialChanged();
    void pendingLaunchAppIdChanged();
    void callActiveChanged();
    void appearanceModeChanged();
    // Something wants the display on (reason: "notification", "call", ...). W: any, R: power.
    void wakeRequested(const QString &reason);
    // goHome() with no app in front: the home screen should show its first page.
    void homeRequested();
    // The home button/gesture was used while already home with nothing open (same moment as
    // homeRequested); e.g. the control centre's home-press handling (overlays H-1).
    void homePressedWhileHome();
    void ncShownChanged();
    void homePositionChanged();
    void appLibraryShownChanged();
    void foregroundAppIdChanged();
    void appVisibleChanged();
    void appFullscreenChanged();
    void keyboardVisibleChanged();
    void keyboardHeightChanged();
    void darkModeChanged();
    void doNotDisturbChanged();
    void rotationLockedChanged();
    void lowPowerModeChanged();
    void reduceMotionChanged();
    void setupCompleteChanged();
    void orientationChanged();
    void activeGestureChanged();

private:
    explicit ShellState(QObject *parent = nullptr);
    void loadPersisted();
    void applyTierDefaults();
    void persistKey(const QByteArray &name);
    void rewatchConfig();
    void onConfigFileChanged();

    bool m_locked = true;
    qreal m_lockProgress = 0;
    bool m_screenOn = true;
    bool m_powerMenuOpen = false;
    bool m_lockAuthenticated = false;
    bool m_ccOpen = false;
    qreal m_ccProgress = 0;
    bool m_ncOpen = false;
    qreal m_ncProgress = 0;
    qreal m_ncShown = 0;
    bool m_switcherOpen = false;
    qreal m_switcherProgress = 0;
    bool m_searchOpen = false;
    bool m_voiceOpen = false;
    qreal m_searchProgress = 0;
    bool m_editMode = false;
    int m_homePage = 0;
    qreal m_homePosition = 0;
    qreal m_appLibraryShown = -1;
    bool m_folderOpen = false;
    bool m_appLibraryOpen = false;
    QRectF m_launchOrigin;
    QString m_launchingAppId;
    int m_launchSerial = 0;
    QString m_pendingLaunchAppId;
    bool m_callActive = false;
    QString m_appearanceMode = QStringLiteral("light");
    int m_lastNight = -1;
    bool m_loading = false;
    bool m_reloading = false;
    QVariantMap m_tierDefaults;
    QTimer *m_appearanceTimer = nullptr;
    QString m_foregroundAppId;
    bool m_appVisible = false;
    bool m_appFullscreen = false;
    bool m_keyboardVisible = false;
    qreal m_keyboardHeight = 0;
    bool m_darkMode = false;
    bool m_doNotDisturb = false;
    bool m_rotationLocked = false;
    bool m_lowPowerMode = false;
    bool m_reduceMotion = false;
    bool m_setupComplete = false;
    int m_orientation = 0;
    QString m_activeGesture;

    QSettings *m_settings = nullptr;
    QString m_configPath;
    QFileSystemWatcher *m_watcher = nullptr;
    QTimer *m_reloadTimer = nullptr;
};
