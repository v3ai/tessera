// SPDX-License-Identifier: GPL-3.0-or-later
#include "unixsignals.h"

#include <QCoreApplication>
#include <QSocketNotifier>

#include <cerrno>
#include <csignal>
#include <cstring>
#include <sys/socket.h>
#include <unistd.h>

namespace {
int g_fd[2] = {-1, -1};

void handler(int sig)
{
    const int saved = errno;
    const unsigned char b = static_cast<unsigned char>(sig);
    // Async-signal-safe; a full pipe just drops a repeat.
    const ssize_t r = ::write(g_fd[0], &b, 1);
    (void)r;
    errno = saved;
}
}

UnixSignals::UnixSignals(QObject *parent)
    : QObject(parent)
{
    if (::socketpair(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC | SOCK_NONBLOCK, 0, g_fd) != 0) {
        qWarning("tessera: signal pipe: %s", strerror(errno));
        return;
    }
    m_notifier = new QSocketNotifier(g_fd[1], QSocketNotifier::Read, this);
    connect(m_notifier, &QSocketNotifier::activated, this, &UnixSignals::onReadable);
}

void UnixSignals::onReadable()
{
    unsigned char buf[16];
    ssize_t n;
    while ((n = ::read(g_fd[1], buf, sizeof buf)) > 0) {
        for (ssize_t i = 0; i < n; ++i)
            Q_EMIT received(buf[i]);
    }
}

UnixSignals *UnixSignals::install(const QList<int> &sigs)
{
    static UnixSignals *self = new UnixSignals(QCoreApplication::instance());
    if (!self->m_notifier)
        return self;
    for (int sig : sigs) {
        struct sigaction sa;
        std::memset(&sa, 0, sizeof sa);
        sigemptyset(&sa.sa_mask);
        sa.sa_handler = handler;
        sa.sa_flags = SA_RESTART;
        ::sigaction(sig, &sa, nullptr);
    }
    return self;
}

UnixSignals *UnixSignals::quitOnTermination()
{
    static bool connected = false;
    UnixSignals *u = install({SIGTERM, SIGINT, SIGHUP});
    if (!connected) {
        connected = true;
        connect(u, &UnixSignals::received, QCoreApplication::instance(), [](int sig) {
            qInfo("tessera: signal %d, quitting", sig);
            QCoreApplication::quit();
        });
    }
    return u;
}
