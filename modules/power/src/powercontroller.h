// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QDBusUnixFileDescriptor>
#include <QObject>
#include <QPointer>
#include <QQmlEngine>
#include <QWindow>
#include <QPointF>
#include <QTimer>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

// Owner of the display power state. The only writer of ShellState.screenOn.
//
//  - power key: short press blanks + locks (or wakes when blanked); the press
//    that wakes the screen never also blanks it again
//  - idle timer: reset by touch/mouse/key input; blanks after 30 s unlocked
//    (and locks) or 10 s on the lock screen; held off while idleInhibitors > 0
//  - touching a blanked screen wakes it (the touch is swallowed)
//  - proximity: while a call is dialing/active and the sensor reports "near"
//    the screen is blanked and touches are ignored
//  - DPMS (dpmsBackend): "kms" = QPlatformScreen::setPowerState on eglfs_kms
//    (+ backlight to 0 when logind allows), "backlight" = logind
//    Session.SetBrightness only, "fbdev" = sysfs blank file, "none" = the QML
//    layer paints black and nothing else happens
//  - dim stage: `dimmed` goes true dimLeadMs before the idle blank; any input
//    clears it
//  - any call state but idle (ringing, dialing, active, held) holds the screen
//    on; the power key silences a ringing call, a second press declines it
//  - proximity sensor: claimed only while a call exists, state seeded from
//    HasProximity/ProximityNear, re-claimed when iio-sensor-proxy restarts
//  - suspend (opt-in, TESSERA_SUSPEND=1 or suspendEnabled): logind Suspend a
//    while after blanking; skipped while inhibited or on a call. A "sleep"
//    delay inhibitor is held so lock+blank settle first (PrepareForSleep);
//    after resume the suspend timer is re-armed
//  - tap to wake: a blanked panel wakes on a tap, not on any touch (pocket)
class PowerController : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(int unlockedTimeoutMs MEMBER m_unlockedTimeoutMs NOTIFY timeoutsChanged)
    Q_PROPERTY(int lockedTimeoutMs MEMBER m_lockedTimeoutMs NOTIFY timeoutsChanged)
    Q_PROPERTY(int currentTimeoutMs READ currentTimeoutMs NOTIFY timeoutsChanged)
    Q_PROPERTY(int idleInhibitors READ idleInhibitors WRITE setIdleInhibitors NOTIFY idleInhibitorsChanged)
    Q_PROPERTY(bool proximityNear READ proximityNear WRITE setProximityNear NOTIFY proximityNearChanged)
    Q_PROPERTY(bool proximityBlanked READ proximityBlanked NOTIFY proximityBlankedChanged)
    Q_PROPERTY(bool suspendEnabled READ suspendEnabled WRITE setSuspendEnabled NOTIFY suspendEnabledChanged)
    Q_PROPERTY(bool tapToWake MEMBER m_tapToWake NOTIFY tapToWakeChanged)
    Q_PROPERTY(bool dimmed READ dimmed NOTIFY dimmedChanged)
    Q_PROPERTY(int dimLeadMs MEMBER m_dimLeadMs NOTIFY timeoutsChanged)
    Q_PROPERTY(bool ringSilenced READ ringSilenced NOTIFY ringSilencedChanged)
    Q_PROPERTY(int suspendDelayMs MEMBER m_suspendDelayMs NOTIFY suspendEnabledChanged)
    Q_PROPERTY(bool incomingCall READ incomingCall NOTIFY incomingCallChanged)
    Q_PROPERTY(QString dpmsBackend READ dpmsBackend CONSTANT)
    // True while windows are hidden because the panel is off (no rendering, no
    // page flips on a dead CRTC). Automatic on kms; renderGateEnabled forces it.
    Q_PROPERTY(bool renderGated READ renderGated NOTIFY renderGatedChanged)
    Q_PROPERTY(bool renderGateEnabled MEMBER m_renderGateEnabled NOTIFY renderGatedChanged)
    // Face unlock (docs/specs/biometrics.md 3.5, task PW-1): the object told about wake intents
    // (`scan("wake")` on a power-key press while blanked, before the display ramps up) and the
    // power menu (`requirePasscode("lockdown")`). Default: services' FaceAuth singleton, else the
    // "FaceAuth" Registry entry (the lock screen's stand-in). Writable for tests.
    Q_PROPERTY(QObject *faceAuth READ faceAuth WRITE setFaceAuth NOTIFY faceAuthChanged)

public:
    static PowerController *instance();
    static PowerController *create(QQmlEngine *, QJSEngine *);

    int currentTimeoutMs() const;
    int idleInhibitors() const { return m_inhibitors; }
    void setIdleInhibitors(int n);
    bool proximityNear() const { return m_proximityNear; }
    void setProximityNear(bool near);
    bool proximityBlanked() const { return m_proximityBlanked; }
    bool incomingCall() const;
    QString dpmsBackend() const { return m_dpmsBackend; }
    bool suspendEnabled() const { return m_suspendEnabled; }
    bool renderGated() const { return m_renderGated; }
    void setSuspendEnabled(bool on);
    bool dimmed() const { return m_dimmed; }
    bool ringSilenced() const { return m_ringSilenced; }
    QObject *faceAuth() const;
    void setFaceAuth(QObject *face);

    // Hook up keys, input filter, telephony and the proximity sensor
    // (idempotent). Called by PowerLayer.
    Q_INVOKABLE void start();
    // Counted inhibit, e.g. one per IdleInhibitManagerV1 inhibitor.
    Q_INVOKABLE void inhibitIdle();
    Q_INVOKABLE void uninhibitIdle();
    // Any user input; restarts the idle timer.
    Q_INVOKABLE void userActivity();
    // Blank and lock, like the side button.
    Q_INVOKABLE void sleepNow();
    // Turn the screen on without changing the lock state.
    Q_INVOKABLE void wake();
    // Incoming notification / call: wake when blanked.
    Q_INVOKABLE void wakeForEvent();
    // Power sheet actions: logind PowerOff / Reboot. Always emit the signal;
    // without a bus (mock, tests) that is all that happens (plus a log line).
    Q_INVOKABLE void powerOff();
    Q_INVOKABLE void reboot();
    // Emergency slider on the power sheet (stub: signal only).
    Q_INVOKABLE void requestEmergency();
    // Stop the ring pattern of the current incoming call (power key, first press).
    Q_INVOKABLE void silenceRinger();

public Q_SLOTS:
    void onSensorProps(const QString &iface, const QVariantMap &changed, const QStringList &invalidated);
    void onPrepareForSleep(bool starting);

Q_SIGNALS:
    void timeoutsChanged();
    void idleInhibitorsChanged();
    void proximityNearChanged();
    void proximityBlankedChanged();
    void suspendEnabledChanged();
    void incomingCallChanged();
    void tapToWakeChanged();
    void dimmedChanged();
    void ringSilencedChanged();
    void renderGatedChanged();
    void faceAuthChanged();
    void powerOffRequested();
    void rebootRequested();
    void emergencyRequested();
    void suspendRequested(); // emitted instead of calling logind when there is no bus (mock)

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;

private:
    explicit PowerController(QObject *parent = nullptr);
    void applyAutoLock();
    void armIdle();
    void onIdle();
    void applyScreen(bool on);
    void onCallStateChanged();
    void updateProximityBlank();
    void claimProximity();
    void releaseProximity();
    void seedProximity();
    void connectLogind();
    void takeSleepInhibitor();
    void onDim();
    void setDimmed(bool on);
    void applyHardware(bool on);
    void setRenderGate(bool gated);
    void logindAction(const char *method);
    void doSuspend();
    bool callActive() const; // dialing, active or held (an ear may be on the phone)
    bool callBusy() const;   // anything but idle
    void faceCall(const char *method, const QString &arg) const;

    bool m_started = false;
    int m_unlockedTimeoutMs = 120000; // 0 = never (Settings auto-lock, default 2 min)
    int m_lockedTimeoutMs = 10000;
    int m_inhibitors = 0;
    bool m_proximityNear = false;
    bool m_proximityBlanked = false;
    bool m_suspendEnabled = false;
    int m_suspendDelayMs = 15000;
    bool m_wokeOnPress = false;
    bool m_wasIncoming = false;
    bool m_tapToWake = true;
    bool m_dimmed = false;
    int m_dimLeadMs = 5000;
    bool m_ringSilenced = false;
    bool m_sleeping = false;
    bool m_proxWanted = false;
    bool m_proxConnected = false;
    bool m_tapActive = false;
    bool m_liveTouch = false; // sequence began while the screen was on
    bool m_liveMouse = false;
    QPointF m_tapPos;
    qint64 m_tapTime = 0;
    qint64 m_lastPowerPress = 0;
    QTimer m_idle;
    QTimer m_dim;
    QTimer m_suspend;
    QTimer m_dpms;
    QString m_dpmsBackend;
    QString m_dpmsPath;
    bool m_kms = false;
    bool m_renderGateEnabled = false;
    bool m_renderGated = false;
    QList<QPointer<QWindow>> m_gatedWindows;
    QString m_backlightDev;
    QDBusUnixFileDescriptor m_sleepFd;
    QPointer<QObject> m_faceOverride;
    QPointer<QQmlEngine> m_engine;
    mutable QPointer<QObject> m_faceService;
};
