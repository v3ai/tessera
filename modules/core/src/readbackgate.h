// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QElapsedTimer>
#include <QHash>
#include <QObject>
#include <QPointer>
#include <QTimer>
#include <QtQml/qqmlregistration.h>

#include <atomic>
#include <functional>

class QQmlEngine;
class QJSEngine;
class QQuickWindow;

// ReadbackGate — keeps GPU readbacks (grabToImage and friends) out of busy moments.
//
// A grab stalls the render thread and the GPU pipeline until the pixels are on the CPU.
// Done mid-gesture or mid-transition that is a dropped frame (or ten on the phone). Every
// piece of shell code that reads pixels back goes through the gate:
//
//   ReadbackGate::instance()->runWhenIdle(QStringLiteral("barsampler"), [] { grab(); });
//
// The shell is idle when no finger is down on a watched window and no frame was drawn or
// animated for `quietMs` (nothing is drawn while nothing moves, so a settled spring or
// fade shows up as silence). A callback queued while busy runs on the first idle poll;
// queueing under a key that is already waiting replaces the older callback. A poll that
// comes late (the GUI thread was stalled by a heavy frame) counts as activity, so a long
// frame in the middle of an animation is not mistaken for rest.
//
// Windows are watched as soon as a client names them (watch()); with no watched window
// (headless unit tests) the gate is always idle.
//
// Test hooks: `readbackCount` counts noteReadback() calls, `violations` those made while
// the gate was not idle (always 0 when everything goes through runWhenIdle).
class ReadbackGate : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(int quietMs READ quietMs WRITE setQuietMs NOTIFY quietMsChanged)
    Q_PROPERTY(int readbackCount READ readbackCount NOTIFY readbackCountChanged)
    Q_PROPERTY(int violations READ violations NOTIFY readbackCountChanged)
    Q_PROPERTY(int pending READ pending NOTIFY pendingChanged)

public:
    static ReadbackGate *instance();
    static ReadbackGate *create(QQmlEngine *, QJSEngine *);

    // Start watching `window` for touches and frames (idempotent, ignores null).
    void watch(QQuickWindow *window);

    Q_INVOKABLE bool idle() const;
    int quietMs() const { return m_quietMs; }
    void setQuietMs(int ms);
    int readbackCount() const { return m_count; }
    int violations() const { return m_violations; }
    int pending() const { return int(m_waiting.size()); }

    // Run `fn` now when idle, else on the first idle poll. `key` dedupes (latest wins).
    void runWhenIdle(const QString &key, std::function<void()> fn);
    void cancel(const QString &key);
    // Call right before a readback is issued (counts it, flags it if not idle).
    void noteReadback();
    // Tests: forget counters and pending callbacks.
    Q_INVOKABLE void reset();
    // Mark activity by hand (tests, custom animations the gate cannot see).
    Q_INVOKABLE void noteActivity();

    bool eventFilter(QObject *watched, QEvent *event) override;

Q_SIGNALS:
    void quietMsChanged();
    void readbackCountChanged();
    void pendingChanged();

private:
    explicit ReadbackGate(QObject *parent = nullptr);
    void poll();
    qint64 sinceActivity() const;

    QList<QPointer<QQuickWindow>> m_windows;
    QHash<QString, std::function<void()>> m_waiting;
    QList<QString> m_order;
    QTimer m_poll;
    qint64 m_lastPoll = 0;
    int m_quietMs = 100;
    int m_down = 0;                          // fingers/buttons currently down
    int m_count = 0;
    int m_violations = 0;
    // Time of the last frame / animation tick (render thread writes too): ms on the steady clock.
    std::atomic<qint64> m_lastActivity{0};
};
