// SPDX-License-Identifier: GPL-3.0-or-later
#include "interactionboost.h"

#include "appmodel.h"
#include "shellstate.h"

#include <QEvent>
#include <QMouseEvent>
#include <QWindow>

#include <cerrno>
#include <cstring>
#include <fcntl.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

InteractionBoost::InteractionBoost(const QString &socketPath, QObject *parent)
    : QObject(parent), m_path(socketPath)
{
    m_renew.setInterval(kDefaultRenewMs);
    connect(&m_renew, &QTimer::timeout, this, [this] {
        if (!m_touching)
            return;
        if (m_touchStart.hasExpired(m_maxTouchMs)) { // a TouchEnd that never came
            touchEnded();
            return;
        }
        if (m_moved) { // renew only a finger that is still doing something
            m_moved = false;
            send("touch\n");
        }
    });
}

InteractionBoost::~InteractionBoost()
{
    disconnectNow(); // the helper restores what this connection boosted
}

QString InteractionBoost::defaultSocketPath()
{
    const QString env = qEnvironmentVariable("TESSERA_BOOST_SOCKET");
    if (env == QLatin1String("0") || env == QLatin1String("off"))
        return {};
    return env.isEmpty() ? QStringLiteral("/run/tessera-boost.sock") : env;
}

void InteractionBoost::setRenewMs(int ms)
{
    m_renew.setInterval(qMax(10, ms));
}

void InteractionBoost::install(QWindow *window)
{
    if (window)
        window->installEventFilter(this);
}

void InteractionBoost::connectShell(ShellState *state, AppModel *apps)
{
    if (state) {
        connect(state, &ShellState::launchingAppIdChanged, this, [this, state] {
            if (state->launchingAppId().isEmpty())
                launchFinished();
            else
                launchStarted();
        });
    }
    if (state) { // nobody is touching a dark or locked screen
        connect(state, &ShellState::screenOnChanged, this, [this, state] {
            if (!state->property("screenOn").toBool())
                touchEnded();
        });
        connect(state, &ShellState::lockedChanged, this, [this, state] {
            if (state->property("locked").toBool())
                touchEnded();
        });
    }
    if (apps)
        connect(apps, &AppModel::launched, this, [this] { launchStarted(); });
}

bool InteractionBoost::eventFilter(QObject *watched, QEvent *event)
{
    switch (event->type()) {
    case QEvent::TouchBegin:
        touchBegan();
        break;
    case QEvent::TouchUpdate:
        m_moved = true;
        break;
    case QEvent::MouseMove:
        if (m_touching && static_cast<QMouseEvent *>(event)->source() == Qt::MouseEventNotSynthesized)
            m_moved = true;
        break;
    case QEvent::TouchEnd:
    case QEvent::TouchCancel: // all points are gone in both
        touchEnded();
        break;
    case QEvent::MouseButtonPress:
        if (static_cast<QMouseEvent *>(event)->source() == Qt::MouseEventNotSynthesized)
            touchBegan(); // a real mouse (host); a touch-synthesized one is covered above
        break;
    case QEvent::MouseButtonRelease:
        if (static_cast<QMouseEvent *>(event)->source() == Qt::MouseEventNotSynthesized
            && static_cast<QMouseEvent *>(event)->buttons() == Qt::NoButton)
            touchEnded();
        break;
    default:
        break;
    }
    return QObject::eventFilter(watched, event); // never consumes
}

void InteractionBoost::touchBegan()
{
    if (!m_touching)
        m_touchStart.start();
    m_touching = true;
    m_moved = false;
    send("touch\n");
    m_renew.start();
}

void InteractionBoost::touchEnded()
{
    m_renew.stop();
    if (!m_touching)
        return;
    m_touching = false;
    send("release\n");
}

void InteractionBoost::launchStarted()
{
    // ShellState and AppModel both announce one launch within the same moment: one message.
    if (m_lastLaunch.isValid() && m_lastLaunch.elapsed() < 100)
        return;
    m_lastLaunch.start();
    m_launching = true;
    send("launch\n");
}

void InteractionBoost::launchFinished()
{
    if (!m_launching)
        return;
    m_launching = false;
    send("idle\n");
}

void InteractionBoost::animating(int ms)
{
    ms = qBound(1, ms, 2000);
    if (m_lastAnimating.isValid() && m_lastAnimating.elapsed() < 100)
        return; // a spring restarted every frame is one boost, not one message per frame
    m_lastAnimating.start();
    send(QByteArray("animating " + QByteArray::number(ms) + "\n").constData());
}

void InteractionBoost::disconnectNow()
{
    if (m_fd >= 0)
        ::close(m_fd);
    m_fd = -1;
    m_pending.clear(); // the rest of a message must never start a new connection
}

qint64 InteractionBoost::writeBytes(const char *data, qint64 len)
{
    return ::send(m_fd, data, static_cast<size_t>(len), MSG_NOSIGNAL | MSG_DONTWAIT);
}

bool InteractionBoost::ensureConnected()
{
    if (m_fd >= 0)
        return true;
    if (m_path.isEmpty())
        return false;
    if (m_tried && m_lastTry.elapsed() < m_retryMs)
        return false;
    m_tried = true;
    m_lastTry.start();
    const QByteArray path = m_path.toLocal8Bit();
    sockaddr_un addr = {};
    addr.sun_family = AF_UNIX;
    if (static_cast<size_t>(path.size()) >= sizeof addr.sun_path)
        return false;
    std::memcpy(addr.sun_path, path.constData(), static_cast<size_t>(path.size()));
    const int fd = ::socket(AF_UNIX, SOCK_STREAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
    if (fd < 0)
        return false;
    if (::connect(fd, reinterpret_cast<sockaddr *>(&addr), sizeof addr) != 0) {
        ::close(fd); // no helper (ENOENT/ECONNREFUSED), not allowed (EACCES), or backlog full
        return false;
    }
    m_fd = fd;
    return true;
}

// Finish what an earlier partial write left. False: still not through (or the link broke).
bool InteractionBoost::flushPending()
{
    while (!m_pending.isEmpty()) {
        const qint64 w = writeBytes(m_pending.constData(), m_pending.size());
        if (w > 0) {
            m_pending.remove(0, static_cast<int>(w));
            continue;
        }
        if (w < 0 && errno != EAGAIN && errno != EINTR)
            disconnectNow();
        return false;
    }
    return true;
}

bool InteractionBoost::send(const char *line)
{
    const qint64 n = static_cast<qint64>(std::strlen(line));
    for (int attempt = 0; attempt < 2; ++attempt) {
        if (!ensureConnected())
            return false;
        // A message that was only partly written is finished first; never a fragment in between.
        if (!flushPending()) {
            if (m_fd >= 0)
                return false; // still blocked: this hint is dropped
            m_tried = false; // the link broke while finishing: reconnect once
            continue;
        }
        const qint64 w = writeBytes(line, n);
        if (w == n) {
            ++m_sent;
            return true;
        }
        if (w > 0) { // partial: keep the rest, it goes out before anything else
            m_pending = QByteArray(line + w, static_cast<int>(n - w));
            ++m_sent;
            return true;
        }
        if (w == 0 || errno == EAGAIN || errno == EINTR)
            return false; // would block: a dropped hint
        // The helper went away (restarted, or its idle exit): reconnect once and resend.
        disconnectNow();
        m_tried = false;
    }
    return false;
}
