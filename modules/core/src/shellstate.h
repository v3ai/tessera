// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QRectF>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;
class QSettings;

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
    // Power-off slider sheet visible. W: power
    Q_PROPERTY(bool powerMenuOpen MEMBER m_powerMenuOpen NOTIFY powerMenuOpenChanged)

    // --- overlays (W: the named module; anyone may set false to dismiss) ------
    Q_PROPERTY(bool ccOpen MEMBER m_ccOpen NOTIFY ccOpenChanged)                 // W: controlcenter
    Q_PROPERTY(qreal ccProgress MEMBER m_ccProgress NOTIFY ccProgressChanged)     // W: controlcenter
    Q_PROPERTY(bool ncOpen MEMBER m_ncOpen NOTIFY ncOpenChanged)                 // W: notifications
    Q_PROPERTY(qreal ncProgress MEMBER m_ncProgress NOTIFY ncProgressChanged)     // W: notifications
    Q_PROPERTY(bool switcherOpen MEMBER m_switcherOpen NOTIFY switcherOpenChanged) // W: appswitcher
    Q_PROPERTY(qreal switcherProgress MEMBER m_switcherProgress NOTIFY switcherProgressChanged) // W: appswitcher
    Q_PROPERTY(bool searchOpen MEMBER m_searchOpen NOTIFY searchOpenChanged)     // W: homescreen (open), search (close)
    Q_PROPERTY(qreal searchProgress MEMBER m_searchProgress NOTIFY searchProgressChanged) // W: homescreen (pull), search

    // --- home screen ----------------------------------------------------------
    Q_PROPERTY(bool editMode MEMBER m_editMode NOTIFY editModeChanged)           // W: homescreen
    Q_PROPERTY(int homePage MEMBER m_homePage NOTIFY homePageChanged)            // W: homescreen
    Q_PROPERTY(bool folderOpen MEMBER m_folderOpen NOTIFY folderOpenChanged)     // W: homescreen
    Q_PROPERTY(bool appLibraryOpen MEMBER m_appLibraryOpen NOTIFY appLibraryOpenChanged) // W: homescreen
    // Scene rect of the icon/row that launched the current app (zoom origin). R: appswitcher.
    // W: whoever launches, right before AppModel.launch: homescreen, applibrary, search,
    //    notifications, controlcenter
    Q_PROPERTY(QRectF launchOrigin MEMBER m_launchOrigin NOTIFY launchOriginChanged)
    Q_PROPERTY(QString launchingAppId MEMBER m_launchingAppId NOTIFY launchingAppIdChanged) // W: as launchOrigin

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
    Q_PROPERTY(bool darkMode MEMBER m_darkMode NOTIFY darkModeChanged)           // W: controlcenter, setup
    Q_PROPERTY(bool doNotDisturb MEMBER m_doNotDisturb NOTIFY doNotDisturbChanged) // W: controlcenter
    Q_PROPERTY(bool rotationLocked MEMBER m_rotationLocked NOTIFY rotationLockedChanged) // W: controlcenter
    Q_PROPERTY(bool lowPowerMode MEMBER m_lowPowerMode NOTIFY lowPowerModeChanged) // W: controlcenter, power
    Q_PROPERTY(bool reduceMotion MEMBER m_reduceMotion NOTIFY reduceMotionChanged) // W: setup (later: settings)
    Q_PROPERTY(bool setupComplete MEMBER m_setupComplete NOTIFY setupCompleteChanged) // W: setup

    // --- orientation ----------------------------------------------------------
    // Degrees the UI is rotated: 0 (portrait), 90, 180, 270. W: services (Rotation) unless rotationLocked
    Q_PROPERTY(int orientation MEMBER m_orientation NOTIFY orientationChanged)

    // --- gesture arbitration --------------------------------------------------
    // Name of the system gesture currently tracking a finger ("" = none).
    // W: EdgeSwipeArea (core) only. Other EdgeSwipeAreas stay passive while set.
    Q_PROPERTY(QString activeGesture MEMBER m_activeGesture NOTIFY activeGestureChanged)

public:
    static ShellState *instance();
    static ShellState *create(QQmlEngine *, QJSEngine *);

    QString foregroundAppId() const { return m_foregroundAppId; }
    bool appVisible() const { return m_appVisible; }
    bool appFullscreen() const { return m_appFullscreen; }
    // Called by AppWindowModel only.
    void setForeground(const QString &appId, bool visible, bool fullscreen);

    // Close CC, NC, search, switcher, folders, app library, power menu.
    Q_INVOKABLE void dismissOverlays();
    // dismissOverlays() + leave edit mode + minimize all app windows.
    Q_INVOKABLE void goHome();
    // Lock the device (also dismisses overlays).
    Q_INVOKABLE void lock();
    // Apply several properties at once; returns names that do not exist.
    Q_INVOKABLE QStringList apply(const QVariantMap &values);
    // Restore all defaults (tests).
    Q_INVOKABLE void reset();

Q_SIGNALS:
    void lockedChanged();
    void lockProgressChanged();
    void screenOnChanged();
    void powerMenuOpenChanged();
    void ccOpenChanged();
    void ccProgressChanged();
    void ncOpenChanged();
    void ncProgressChanged();
    void switcherOpenChanged();
    void switcherProgressChanged();
    void searchOpenChanged();
    void searchProgressChanged();
    void editModeChanged();
    void homePageChanged();
    void folderOpenChanged();
    void appLibraryOpenChanged();
    void launchOriginChanged();
    void launchingAppIdChanged();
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
    void persist();

    bool m_locked = true;
    qreal m_lockProgress = 0;
    bool m_screenOn = true;
    bool m_powerMenuOpen = false;
    bool m_ccOpen = false;
    qreal m_ccProgress = 0;
    bool m_ncOpen = false;
    qreal m_ncProgress = 0;
    bool m_switcherOpen = false;
    qreal m_switcherProgress = 0;
    bool m_searchOpen = false;
    qreal m_searchProgress = 0;
    bool m_editMode = false;
    int m_homePage = 0;
    bool m_folderOpen = false;
    bool m_appLibraryOpen = false;
    QRectF m_launchOrigin;
    QString m_launchingAppId;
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
};
