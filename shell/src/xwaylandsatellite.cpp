// SPDX-License-Identifier: GPL-3.0-or-later
#include "xwaylandsatellite.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QProcess>
#include <QSocketNotifier>
#include <QStandardPaths>
#include <QTimer>

#include <cerrno>
#include <csignal>
#include <cstddef>
#include <cstring>
#include <fcntl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

namespace {

int listenUnix(const QByteArray &path, bool abstract)
{
    const int fd = ::socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (fd < 0)
        return -1;
    sockaddr_un addr;
    std::memset(&addr, 0, sizeof addr);
    addr.sun_family = AF_UNIX;
    const size_t offset = abstract ? 1 : 0; // abstract names start with a NUL byte
    if (path.size() + offset + 1 > sizeof addr.sun_path) {
        ::close(fd);
        return -1;
    }
    std::memcpy(addr.sun_path + offset, path.constData(), size_t(path.size()));
    const socklen_t len = socklen_t(offsetof(sockaddr_un, sun_path) + offset + size_t(path.size()) + (abstract ? 0 : 1));
    if (::bind(fd, reinterpret_cast<sockaddr *>(&addr), len) != 0 || ::listen(fd, 128) != 0) {
        ::close(fd);
        return -1;
    }
    return fd;
}

bool processAlive(pid_t pid)
{
    return pid > 0 && (::kill(pid, 0) == 0 || errno == EPERM);
}

} // namespace

XWaylandSatellite::XWaylandSatellite(QObject *parent)
    : QObject(parent)
{
}

XWaylandSatellite::~XWaylandSatellite()
{
    stop();
}

QString XWaylandSatellite::findProgram()
{
    const QString env = qEnvironmentVariable("TESSERA_XWAYLAND_SATELLITE");
    if (!env.isEmpty())
        return QFileInfo(env).isExecutable() ? env : QString();
    return QStandardPaths::findExecutable(QStringLiteral("xwayland-satellite"));
}

bool XWaylandSatellite::wanted(bool mock)
{
    const QByteArray flag = qgetenv("TESSERA_XWAYLAND");
    if (flag == "0")
        return false;
    if (mock && flag != "1")
        return false;
    return !findProgram().isEmpty();
}

bool XWaylandSatellite::running() const
{
    return m_process && m_process->state() != QProcess::NotRunning;
}

qint64 XWaylandSatellite::pid() const
{
    return running() ? m_process->processId() : 0;
}

bool XWaylandSatellite::claim(int n)
{
    m_lockPath = m_lockDir + QStringLiteral("/.X%1-lock").arg(n);
    const QByteArray lock = QFile::encodeName(m_lockPath);
    for (int attempt = 0; attempt < 2; ++attempt) {
        const int fd = ::open(lock.constData(), O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0444);
        if (fd >= 0) {
            // X servers write their pid as "%10d\n".
            const QByteArray content = QByteArray::number(qint64(::getpid())).rightJustified(10, ' ') + '\n';
            const bool ok = ::write(fd, content.constData(), size_t(content.size())) == content.size();
            ::close(fd);
            if (!ok) {
                ::unlink(lock.constData());
                return false;
            }
            break;
        }
        if (errno != EEXIST)
            return false;
        // Stale lock of a dead server: take it over once.
        QFile f(m_lockPath);
        if (!f.open(QIODevice::ReadOnly))
            return false;
        const pid_t owner = pid_t(f.readAll().trimmed().toLongLong());
        f.close();
        if (processAlive(owner) || attempt > 0)
            return false;
        ::unlink(lock.constData());
    }

    const QByteArray canonical = QByteArrayLiteral("/tmp/.X11-unix/X") + QByteArray::number(n);
    if (m_abstract) {
        m_fds[1] = listenUnix(canonical, true);
        if (m_fds[1] < 0) { // someone else serves this display
            ::unlink(lock.constData());
            return false;
        }
    }
    QDir().mkpath(m_socketDir);
    if (m_socketDir == QLatin1String("/tmp/.X11-unix"))
        ::chmod("/tmp/.X11-unix", 01777); // best effort; normally created by tmpfiles
    m_socketPath = m_socketDir + QStringLiteral("/X%1").arg(n);
    const QByteArray path = QFile::encodeName(m_socketPath);
    ::unlink(path.constData()); // we hold the lock: a leftover socket is stale
    m_fds[0] = listenUnix(path, false);
    if (m_fds[0] < 0 && m_fds[1] < 0) {
        ::unlink(lock.constData());
        return false;
    }
    m_display = n;
    return true;
}

bool XWaylandSatellite::start()
{
    if (m_display >= 0)
        return true;
    if (m_program.isEmpty())
        m_program = findProgram();
    if (m_program.isEmpty())
        return false;
    for (int n = m_firstDisplay; n < m_firstDisplay + 32; ++n) {
        if (claim(n))
            break;
        release();
    }
    if (m_display < 0) {
        qWarning("tessera: no free X11 display for xwayland-satellite");
        return false;
    }
    for (int i = 0; i < 2; ++i) {
        if (m_fds[i] < 0)
            continue;
        m_notifiers[i] = new QSocketNotifier(m_fds[i], QSocketNotifier::Read, this);
        connect(m_notifiers[i], &QSocketNotifier::activated, this, [this] {
            arm(false);
            spawn();
        });
    }
    qInfo("tessera: X11 display %s ready (xwayland-satellite on demand)", qPrintable(display()));
    return true;
}

void XWaylandSatellite::arm(bool on)
{
    for (QSocketNotifier *n : m_notifiers)
        if (n)
            n->setEnabled(on);
}

void XWaylandSatellite::spawn()
{
    if (running())
        return;
    QStringList args{display()};
    for (int fd : m_fds)
        if (fd >= 0)
            args << QStringLiteral("-listenfd") << QString::number(fd);
    auto *p = new QProcess(this);
    m_process = p;
    p->setProgram(m_program);
    p->setArguments(args);
    if (!m_env.isEmpty())
        p->setEnvironment(m_env);
    p->setProcessChannelMode(QProcess::ForwardedChannels);
    p->setStandardInputFile(QProcess::nullDevice());
    const int a = m_fds[0], b = m_fds[1];
    // The listening sockets are CLOEXEC in tessera; satellite must inherit them.
    p->setChildProcessModifier([a, b] {
        for (int fd : {a, b})
            if (fd >= 0)
                ::fcntl(fd, F_SETFD, ::fcntl(fd, F_GETFD) & ~FD_CLOEXEC);
    });
    m_clock.start();
    connect(p, &QProcess::finished, this, [this, p](int code, QProcess::ExitStatus) {
        const qint64 lived = m_clock.elapsed();
        qInfo("tessera: xwayland-satellite exited (%d) after %lld ms", code, lived);
        p->deleteLater();
        Q_EMIT finished(code);
        // Watch the display again; a satellite that dies at once (missing Xwayland)
        // must not be respawned in a tight loop by a client still waiting.
        m_quickExits = lived < 2000 ? m_quickExits + 1 : 0;
        const int delay = m_quickExits == 0 ? 0 : qMin(60000, 1000 << qMin(m_quickExits, 6));
        QTimer::singleShot(delay, this, [this] { if (m_display >= 0 && !running()) arm(true); });
    });
    connect(p, &QProcess::errorOccurred, this, [this, p](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart) {
            qWarning("tessera: could not start %s", qPrintable(m_program));
            p->deleteLater();
            QTimer::singleShot(60000, this, [this] { if (m_display >= 0 && !running()) arm(true); });
        }
    });
    p->start();
    if (p->waitForStarted(5000)) {
        qInfo("tessera: started xwayland-satellite %s (pid %lld)", qPrintable(display()), p->processId());
        Q_EMIT started(p->processId());
    }
}

void XWaylandSatellite::release()
{
    for (int &fd : m_fds) {
        if (fd >= 0)
            ::close(fd);
        fd = -1;
    }
    if (!m_socketPath.isEmpty())
        ::unlink(QFile::encodeName(m_socketPath).constData());
    if (!m_lockPath.isEmpty() && m_display >= 0)
        ::unlink(QFile::encodeName(m_lockPath).constData());
    m_socketPath.clear();
    m_lockPath.clear();
    m_display = -1;
}

void XWaylandSatellite::stop()
{
    for (QSocketNotifier *&n : m_notifiers) {
        delete n;
        n = nullptr;
    }
    if (m_process) {
        m_process->disconnect(this);
        m_process->terminate();
        if (!m_process->waitForFinished(2000))
            m_process->kill();
        m_process->waitForFinished(1000);
        delete m_process;
    }
    release();
}
