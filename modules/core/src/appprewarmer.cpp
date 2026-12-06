// SPDX-License-Identifier: GPL-3.0-or-later
#include "appprewarmer.h"

#include <QCoreApplication>
#include <QDir>
#include <QElapsedTimer>
#include <QFileInfo>
#include <QJsonDocument>
#include <QLoggingCategory>
#include <QProcess>
#include <QSocketNotifier>

#include <cerrno>
#include <csignal>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <sys/socket.h>
#include <sys/wait.h>
#include <unistd.h>
#include <vector>

Q_DECLARE_LOGGING_CATEGORY(lcLaunch)

namespace {

// Room for the app's command line in the host's argument area (/proc/<pid>/cmdline).
constexpr int kCmdlinePadding = 480;

// Start `program` detached (own session, reparented to init) with `sock` as its standard input.
// Returns its pid, or -1. Only async-signal-safe calls between fork and exec.
qint64 spawnDetached(const QByteArray &program, const QList<QByteArray> &args, const QList<QByteArray> &env,
                     const QByteArray &cwd, int sock)
{
    std::vector<char *> argv;
    for (const QByteArray &a : args)
        argv.push_back(const_cast<char *>(a.constData()));
    argv.push_back(nullptr);
    std::vector<char *> envp;
    for (const QByteArray &e : env)
        envp.push_back(const_cast<char *>(e.constData()));
    envp.push_back(nullptr);

    int report[2];
    if (::pipe2(report, O_CLOEXEC) != 0)
        return -1;
    const pid_t child = ::fork();
    if (child < 0) {
        ::close(report[0]);
        ::close(report[1]);
        return -1;
    }
    if (child == 0) {
        ::setsid();
        const pid_t grandchild = ::fork();
        if (grandchild != 0) {
            // Intermediate process: report the pid (or -1) and go, so the host is nobody's zombie.
            const qint64 pid = grandchild;
            [[maybe_unused]] const ssize_t n = ::write(report[1], &pid, sizeof pid);
            ::_exit(0);
        }
        ::dup2(sock, STDIN_FILENO);
        // Like every app: ahead of the compositor when the kernel has to kill something.
        const int oom = ::open("/proc/self/oom_score_adj", O_WRONLY | O_CLOEXEC);
        if (oom >= 0) {
            [[maybe_unused]] const ssize_t n = ::write(oom, "200", 3);
            ::close(oom);
        }
        if (::chdir(cwd.constData()) != 0) {
            // keep the shell's directory
        }
        ::execve(program.constData(), argv.data(), envp.data());
        ::_exit(127);
    }
    ::close(report[1]);
    qint64 pid = -1;
    ssize_t n;
    do {
        n = ::read(report[0], &pid, sizeof pid);
    } while (n < 0 && errno == EINTR);
    ::close(report[0]);
    int status = 0;
    while (::waitpid(child, &status, 0) < 0 && errno == EINTR) { }
    return n == ssize_t(sizeof pid) && pid > 0 ? pid : -1;
}

// The same through QProcess with vfork semantics: the child borrows the shell's address space
// until it execs instead of copying its page tables, which held the shell's GUI thread for
// 10-15 ms per spawn on a desktop host (a respawn comes while the person uses the app just
// launched). QProcess::startDetached leaves nobody's zombie behind, like the double fork above.
// The modifier only makes system calls (vfork-safe). TESSERA_LAUNCH_VFORK=0 uses the fork above.
qint64 spawnDetachedVfork(const QString &program, const QStringList &args, const QStringList &env, int sock)
{
    QProcess p;
    p.setProgram(program);
    p.setArguments(args);
    p.setEnvironment(env);
    p.setWorkingDirectory(QDir::homePath());
    QProcess::UnixProcessParameters params;
    params.flags = QProcess::UnixProcessFlag::UseVFork | QProcess::UnixProcessFlag::CreateNewSession;
    p.setUnixProcessParameters(params);
    p.setChildProcessModifier([sock] {
        ::dup2(sock, STDIN_FILENO);
        // Like every app: ahead of the compositor when the kernel has to kill something.
        const int oom = ::open("/proc/self/oom_score_adj", O_WRONLY | O_CLOEXEC);
        if (oom >= 0) {
            [[maybe_unused]] const ssize_t n = ::write(oom, "200", 3);
            ::close(oom);
        }
    });
    qint64 pid = -1;
    return p.startDetached(&pid) && pid > 0 ? pid : -1;
}

} // namespace

AppPrewarmer *AppPrewarmer::instance()
{
    static AppPrewarmer *self = new AppPrewarmer(QCoreApplication::instance());
    return self;
}

AppPrewarmer::AppPrewarmer(QObject *parent)
    : QObject(parent)
{
    m_timer.setSingleShot(true);
    connect(&m_timer, &QTimer::timeout, this, [this] { spawnNow(); });
}

AppPrewarmer::~AppPrewarmer()
{
    closeControl(); // the idle host reads end of input and exits
}

void AppPrewarmer::setEnabled(bool on)
{
    if (m_enabled == on)
        return;
    m_enabled = on;
    m_failures = 0;
    if (on)
        schedule(m_startDelayMs);
    else {
        m_timer.stop();
        discard();
    }
    Q_EMIT enabledChanged();
}

void AppPrewarmer::setSuspended(bool on)
{
    if (m_suspended == on)
        return;
    m_suspended = on;
    if (on) {
        m_timer.stop();
        discard();
    } else {
        schedule(m_respawnDelayMs);
    }
}

void AppPrewarmer::schedule(int ms)
{
    if (m_enabled && !m_suspended && m_pid <= 0)
        m_timer.start(qMax(0, ms));
}

void AppPrewarmer::closeControl()
{
    if (m_notifier) {
        m_notifier->setEnabled(false);
        m_notifier->deleteLater();
        m_notifier = nullptr;
    }
    if (m_fd >= 0)
        ::close(m_fd);
    m_fd = -1;
}

void AppPrewarmer::discard()
{
    if (m_pid <= 0)
        return;
    closeControl();
    m_pid = -1;
    Q_EMIT readyChanged();
}

bool AppPrewarmer::spawnNow()
{
    if (m_pid > 0)
        return true;
    if (m_suspended)
        return false;
    const QString program = m_program ? m_program() : QString();
    if (program.isEmpty() || !QFileInfo(program).isExecutable())
        return false;
    const QStringList env = m_environment ? m_environment() : QStringList();
    int sv[2];
    if (::socketpair(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0, sv) != 0)
        return false;
    QElapsedTimer spawnClock;
    spawnClock.start();
    const QString pad = QStringLiteral("--pad=") + QString(kCmdlinePadding, QLatin1Char('.'));
    static const bool useVfork = qEnvironmentVariable("TESSERA_LAUNCH_VFORK") != QLatin1String("0");
    qint64 pid = -1;
    if (useVfork) {
        pid = spawnDetachedVfork(program, {pad}, env, sv[1]);
    } else {
        QList<QByteArray> envBytes;
        for (const QString &e : env)
            envBytes << e.toLocal8Bit();
        const QByteArray programBytes = program.toLocal8Bit();
        pid = spawnDetached(programBytes, {programBytes, pad.toLatin1()}, envBytes, QDir::homePath().toLocal8Bit(), sv[1]);
    }
    const double spawnMs = double(spawnClock.nsecsElapsed()) / 1e6;
    ::close(sv[1]);
    if (pid <= 0) {
        ::close(sv[0]);
        qCWarning(lcLaunch, "tessera: could not start the app host %s", qPrintable(program));
        return false;
    }
    m_pid = pid;
    m_fd = sv[0];
    m_spareEnvironment = env;
    // Readable = end of file: an idle host never writes. It died (or could not start).
    m_notifier = new QSocketNotifier(m_fd, QSocketNotifier::Read, this);
    connect(m_notifier, &QSocketNotifier::activated, this, [this] {
        const qint64 lost = m_pid;
        discard();
        ++m_failures;
        qCWarning(lcLaunch, "tessera: app host pid %lld went away before it was used%s", lost,
                  m_failures >= 3 ? "; prewarming is off for this session" : "");
        Q_EMIT spareLost(lost);
        if (m_failures < 3)
            schedule(m_respawnDelayMs * (1 << m_failures));
    });
    qCInfo(lcLaunch, "tessera: app host pid %lld prewarming (%s)", pid, qPrintable(program));
    qCDebug(lcLaunch, "tessera: starting app host pid %lld took %.2f ms on the shell's GUI thread", pid, spawnMs);
    Q_EMIT readyChanged();
    return true;
}

qint64 AppPrewarmer::launch(const QJsonObject &message)
{
    if (m_pid <= 0)
        return -1;
    const qint64 pid = m_pid;
    const bool sameEnvironment = !m_environment || m_environment() == m_spareEnvironment;
    bool sent = false;
    bool partial = false;
    if (sameEnvironment && ::kill(pid_t(pid), 0) == 0) {
        const QByteArray line = QJsonDocument(message).toJson(QJsonDocument::Compact) + '\n';
        qsizetype done = 0;
        while (done < line.size()) {
            const ssize_t n = ::send(m_fd, line.constData() + done, size_t(line.size() - done), MSG_NOSIGNAL);
            if (n < 0 && errno == EINTR)
                continue;
            if (n <= 0)
                break;
            done += n;
        }
        sent = done == line.size();
        partial = !sent && done > 0;
    }
    if (partial)
        ::kill(pid_t(pid), SIGKILL); // half a message must never become an app
    // Used or not, this host is done: closing our end ends an unused one.
    closeControl();
    m_pid = -1;
    Q_EMIT readyChanged();
    if (sent)
        m_failures = 0;
    else if (!sameEnvironment)
        qCInfo(lcLaunch, "tessera: app host pid %lld has an outdated environment, not used", pid);
    schedule(m_respawnDelayMs);
    return sent ? pid : -1;
}
