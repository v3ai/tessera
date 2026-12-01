// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QElapsedTimer>
#include <QObject>
#include <QPointer>
#include <QTimer>
#include <QWindow>
#include <QtQml/qqmlregistration.h>

// Whether the app is really in front, so the camera only streams then (biometrics spec CA-1: the
// sensor was kept busy in the background, ~50 % of a core through the software ISP, and the face
// unlock scan found it taken).
//
// Not in front when any of these holds:
//   * the application is Suspended / Hidden, or the window is hidden or minimised;
//   * the window is not exposed for `unexposedDelay` ms: an xdg-shell `suspended` toplevel, or a
//     compositor that stopped sending frame callbacks (home screen, switcher, screen off);
//   * the window was active once and has been inactive for `inactiveDelay` ms (focus moved to the
//     home screen, the lock screen or another app). A compositor that never activates the window
//     does not stop the camera this way;
//   * the system prepares for sleep (logind PrepareForSleep; not in mock mode).
// Coming back is immediate. simulate() fakes each input for tests and tools.
//
// It also turns SIGTERM into a normal quit, so a recording is finalised and the sensor released when
// the app switcher (or a session manager) terminates the app.
class AppActivity : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QWindow *window READ window WRITE setWindow NOTIFY windowChanged)
    Q_PROPERTY(bool foreground READ foreground NOTIFY foregroundChanged)
    // "" while in front, otherwise why not: "suspended", "hidden", "unexposed", "inactive", "sleep".
    Q_PROPERTY(QString reason READ reason NOTIFY foregroundChanged)
    Q_PROPERTY(bool exposed READ exposed NOTIFY stateChanged)
    Q_PROPERTY(bool active READ active NOTIFY stateChanged)
    Q_PROPERTY(bool everActive READ everActive NOTIFY stateChanged)
    Q_PROPERTY(int unexposedDelay READ unexposedDelay WRITE setUnexposedDelay NOTIFY delaysChanged)
    Q_PROPERTY(int inactiveDelay READ inactiveDelay WRITE setInactiveDelay NOTIFY delaysChanged)

public:
    explicit AppActivity(QObject *parent = nullptr);
    ~AppActivity() override;

    QWindow *window() const { return m_window; }
    void setWindow(QWindow *w);
    bool foreground() const { return m_foreground; }
    QString reason() const { return m_reason; }
    bool exposed() const;
    bool active() const;
    bool everActive() const { return m_everActive; }
    int unexposedDelay() const { return m_unexposedDelay; }
    void setUnexposedDelay(int ms);
    int inactiveDelay() const { return m_inactiveDelay; }
    void setInactiveDelay(int ms);

    // Fakes one input: "suspended" (application state), "hidden" (window), "exposed", "active",
    // "sleep". clearSimulation() goes back to the real state.
    Q_INVOKABLE void simulate(const QString &what, bool on);
    Q_INVOKABLE void clearSimulation();
    // Forgets that the window was ever active (as if the compositor had never focused it).
    Q_INVOKABLE void forgetActivation();

signals:
    void windowChanged();
    void foregroundChanged();
    void stateChanged();
    void delaysChanged();

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;

private slots:
    // Slots (not lambdas): QtDBus can only connect signals to real slots with the exact signature.
    void onPrepareForSleep(bool start);

private:
    void update();
    void setForeground(bool on, const QString &reason);
    static void installTerminationHandler();

    QPointer<QWindow> m_window;
    bool m_foreground = true;
    QString m_reason;
    bool m_everActive = false;
    bool m_sleeping = false;
    int m_unexposedDelay = 500;
    int m_inactiveDelay = 1500;
    QTimer m_unexposedTimer;
    QTimer m_inactiveTimer;
    QElapsedTimer m_unexposedSince;
    QElapsedTimer m_inactiveSince;
    // Simulated inputs (-1 = real).
    int m_simSuspended = -1;
    int m_simHidden = -1;
    int m_simExposed = -1;
    int m_simActive = -1;
    int m_simSleep = -1;
};
