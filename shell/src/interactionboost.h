// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QElapsedTimer>
#include <QObject>
#include <QString>
#include <QTimer>

class AppModel;
class QWindow;
class ShellState;

// Tells the privileged boost helper (packaging/pmos/postmarketos-ui-tessera/tessera-boostd.c,
// docs/PERF-ROADMAP.md P1) when the user is interacting, so it can raise the CPU and GPU clock
// floors for the first frames of a gesture or an app launch:
//
//   touch          a finger went down (resent every `renewMs` while any finger is down, so the
//                  helper's 2 s expiry never cuts a long drag but a hung shell stops boosting)
//   release        the last finger is up
//   launch / idle  an app launch started (ShellState.launchingAppId set, or AppModel::launched)
//                  / resolved (launchingAppId cleared: the first buffer replaced the splash)
//   animating <ms> something settles for <ms> (no global signal for it yet: callable, unwired)
//
// Never blocks and never fails loudly: a non-blocking AF_UNIX stream socket; no helper (host,
// tests, mock, OpenRC images) means connect() fails at once and every call is a cheap no-op,
// retried at most every `retryMs`. A message that cannot be written at once is dropped (it is
// only a hint). One line per event, no message per touch move.
class InteractionBoost : public QObject
{
    Q_OBJECT
public:
    static constexpr int kDefaultRenewMs = 800;
    static constexpr int kDefaultRetryMs = 3000;

    explicit InteractionBoost(const QString &socketPath, QObject *parent = nullptr);
    ~InteractionBoost() override;

    // $TESSERA_BOOST_SOCKET, else /run/tessera-boost.sock; "0" or "off" disables (empty path).
    static QString defaultSocketPath();

    // Watch touch (and real mouse) presses and releases on `window`.
    void install(QWindow *window);
    // Launch start/finish from the shell's own state (either may be null).
    void connectShell(ShellState *state, AppModel *apps);

    void touchBegan();
    void touchEnded();
    void launchStarted();
    void launchFinished();
    void animating(int ms);

    bool connected() const { return m_fd >= 0; }
    bool touching() const { return m_touching; }
    void setRenewMs(int ms);
    void setRetryMs(int ms) { m_retryMs = ms; }
    // Messages written / dropped (no helper, would block).
    int sentCount() const { return m_sent; }

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;

private:
    bool send(const char *line);
    bool ensureConnected();
    void disconnectNow();

    QString m_path;
    int m_fd = -1;
    QElapsedTimer m_lastTry;
    bool m_tried = false;
    int m_retryMs = kDefaultRetryMs;
    bool m_touching = false;
    bool m_launching = false;
    QTimer m_renew;
    QElapsedTimer m_lastLaunch;
    QElapsedTimer m_lastAnimating;
    int m_sent = 0;
};
