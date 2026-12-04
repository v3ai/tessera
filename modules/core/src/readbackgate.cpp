// SPDX-License-Identifier: GPL-3.0-or-later
#include "readbackgate.h"

#include <QCoreApplication>
#include <QEvent>
#include <QJSEngine>
#include <QQuickWindow>
#include <QTouchEvent>

#include <chrono>

namespace {
qint64 nowMs()
{
    using namespace std::chrono;
    return duration_cast<milliseconds>(steady_clock::now().time_since_epoch()).count();
}
constexpr int PollMs = 40;
}

ReadbackGate *ReadbackGate::instance()
{
    static ReadbackGate *self = new ReadbackGate(QCoreApplication::instance());
    return self;
}

ReadbackGate *ReadbackGate::create(QQmlEngine *, QJSEngine *)
{
    auto *g = instance();
    QJSEngine::setObjectOwnership(g, QJSEngine::CppOwnership);
    return g;
}

ReadbackGate::ReadbackGate(QObject *parent)
    : QObject(parent)
{
    m_poll.setInterval(PollMs);
    connect(&m_poll, &QTimer::timeout, this, &ReadbackGate::poll);
}

void ReadbackGate::watch(QQuickWindow *window)
{
    if (!window || m_windows.contains(window))
        return;
    m_windows << window;
    window->installEventFilter(this);
    // Both signals only fire while something is animating or drawn; GUI and render thread
    // write the same atomic, nothing is queued.
    connect(window, &QQuickWindow::afterAnimating, this, [this] { m_lastActivity = nowMs(); }, Qt::DirectConnection);
    connect(window, &QQuickWindow::frameSwapped, this, [this] { m_lastActivity = nowMs(); }, Qt::DirectConnection);
    m_lastActivity = nowMs();
}

void ReadbackGate::setMaxWaitMs(int ms)
{
    ms = qMax(0, ms);
    if (ms == m_maxWaitMs)
        return;
    m_maxWaitMs = ms;
    Q_EMIT limitsChanged();
}

void ReadbackGate::setHardCapMs(int ms)
{
    ms = qMax(0, ms);
    if (ms == m_hardCapMs)
        return;
    m_hardCapMs = ms;
    Q_EMIT limitsChanged();
}

void ReadbackGate::setQuietMs(int ms)
{
    ms = qMax(0, ms);
    if (ms == m_quietMs)
        return;
    m_quietMs = ms;
    Q_EMIT quietMsChanged();
}

qint64 ReadbackGate::sinceActivity() const
{
    return nowMs() - m_lastActivity.load();
}

bool ReadbackGate::idle() const
{
    static const bool disabled = qgetenv("TESSERA_READBACK_GATE") == "0"; // A/B measurements
    if (disabled || m_windows.isEmpty())
        return true;
    return m_down <= 0 && sinceActivity() >= m_quietMs;
}

void ReadbackGate::noteActivity()
{
    m_lastActivity = nowMs();
}

bool ReadbackGate::eventFilter(QObject *watched, QEvent *event)
{
    Q_UNUSED(watched)
    switch (event->type()) {
    case QEvent::TouchBegin:
    case QEvent::TouchUpdate:
    case QEvent::TouchEnd:
    case QEvent::TouchCancel: {
        const auto *te = static_cast<QTouchEvent *>(event);
        int down = 0;
        if (event->type() != QEvent::TouchCancel) {
            for (const auto &p : te->points())
                if (p.state() != QEventPoint::Released)
                    ++down;
        }
        m_down = down;
        m_lastActivity = nowMs();
        break;
    }
    case QEvent::MouseButtonPress:
        m_down = 1;
        m_lastActivity = nowMs();
        break;
    case QEvent::MouseMove:
        if (m_down > 0)
            m_lastActivity = nowMs();
        break;
    case QEvent::MouseButtonRelease:
        m_down = 0;
        m_lastActivity = nowMs();
        break;
    default:
        break;
    }
    return false;
}

void ReadbackGate::runWhenIdle(const QString &key, std::function<void()> fn)
{
    if (m_waiting.isEmpty() && idle()) {
        fn();
        m_lastActivity = nowMs(); // the readback schedules a frame: wait for it before the next
        return;
    }
    if (!m_waiting.contains(key))
        m_order << key;
    // Re-queueing keeps the original time: the limit counts from the first request.
    const qint64 queuedAt = m_waiting.contains(key) ? m_waiting.value(key).queuedAt : nowMs();
    m_waiting.insert(key, {std::move(fn), queuedAt});
    if (!m_poll.isActive()) {
        m_lastPoll = nowMs();
        m_poll.start();
    }
    Q_EMIT pendingChanged();
}

void ReadbackGate::cancel(const QString &key)
{
    if (m_waiting.remove(key)) {
        m_order.removeAll(key);
        Q_EMIT pendingChanged();
    }
    if (m_waiting.isEmpty())
        m_poll.stop();
}

void ReadbackGate::poll()
{
    const qint64 now = nowMs();
    // A poll that arrives much later than scheduled: the GUI thread was stuck in a heavy
    // frame, which is a busy moment even though no frame signal fired in between.
    const bool late = now - m_lastPoll > PollMs * 2 + 20;
    m_lastPoll = now;
    if (late)
        m_lastActivity = now;
    bool forced = false;
    if (!idle()) {
        // Starvation: the oldest waiter has been held back long enough.
        qint64 oldest = now;
        for (const QString &k : std::as_const(m_order))
            oldest = qMin(oldest, m_waiting.value(k).queuedAt);
        const qint64 waited = now - oldest;
        const bool allowed = m_down > 0 ? waited >= m_hardCapMs : waited >= m_maxWaitMs;
        if (!allowed)
            return;
        forced = true;
    }
    // One readback per poll: the next waits until the frame the first one caused is quiet.
    if (m_order.isEmpty()) {
        m_poll.stop();
        return;
    }
    const QString key = m_order.takeFirst();
    const Waiting w = m_waiting.take(key);
    if (m_waiting.isEmpty())
        m_poll.stop();
    Q_EMIT pendingChanged();
    if (w.fn) {
        if (forced) {
            ++m_forced;
            Q_EMIT readbackCountChanged();
        }
        m_forcing = forced;
        w.fn();
        m_forcing = false;
        // The readback itself schedules a frame; stay quiet until that has settled.
        m_lastActivity = nowMs();
    }
}

void ReadbackGate::noteReadback()
{
    ++m_count;
    if (!m_forcing && !idle())
        ++m_violations;
    Q_EMIT readbackCountChanged();
}

void ReadbackGate::reset()
{
    m_waiting.clear();
    m_order.clear();
    m_poll.stop();
    m_count = 0;
    m_violations = 0;
    m_forced = 0;
    Q_EMIT readbackCountChanged();
    Q_EMIT pendingChanged();
}
