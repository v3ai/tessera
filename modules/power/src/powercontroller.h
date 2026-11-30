// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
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
//  - DPMS: sysfs blank file when writable, otherwise a no-op (the QML layer
//    paints black either way)
//  - suspend (opt-in, TESSERA_SUSPEND=1 or suspendEnabled): logind Suspend a
//    while after blanking; skipped while inhibited or on a call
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
    Q_PROPERTY(bool suspendEnabled MEMBER m_suspendEnabled NOTIFY suspendEnabledChanged)
    Q_PROPERTY(int suspendDelayMs MEMBER m_suspendDelayMs NOTIFY suspendEnabledChanged)
    Q_PROPERTY(bool incomingCall READ incomingCall NOTIFY incomingCallChanged)
    Q_PROPERTY(QString dpmsBackend READ dpmsBackend CONSTANT)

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

public Q_SLOTS:
    void onSensorProps(const QString &iface, const QVariantMap &changed, const QStringList &invalidated);

Q_SIGNALS:
    void timeoutsChanged();
    void idleInhibitorsChanged();
    void proximityNearChanged();
    void proximityBlankedChanged();
    void suspendEnabledChanged();
    void incomingCallChanged();
    void suspendRequested(); // emitted instead of calling logind when there is no bus (mock)

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;

private:
    explicit PowerController(QObject *parent = nullptr);
    void armIdle();
    void onIdle();
    void applyScreen(bool on);
    void onCallStateChanged();
    void updateProximityBlank();
    void startProximitySensor();
    void doSuspend();
    bool callActive() const;

    bool m_started = false;
    int m_unlockedTimeoutMs = 30000;
    int m_lockedTimeoutMs = 10000;
    int m_inhibitors = 0;
    bool m_proximityNear = false;
    bool m_proximityBlanked = false;
    bool m_suspendEnabled = false;
    int m_suspendDelayMs = 15000;
    bool m_wokeOnPress = false;
    bool m_wasIncoming = false;
    QTimer m_idle;
    QTimer m_suspend;
    QString m_dpmsBackend;
    QString m_dpmsPath;
};
