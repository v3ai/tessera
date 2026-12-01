// SPDX-License-Identifier: GPL-3.0-or-later
#include "appactivity.h"

#include <QCoreApplication>
#include <QDBusConnection>
#include <QEvent>
#include <QGuiApplication>
#include <QSocketNotifier>

#include <csignal>
#include <sys/socket.h>
#include <unistd.h>

namespace {
int g_termFds[2] = { -1, -1 };

void onTerm(int)
{
    const char b = 1;
    // Only async-signal-safe calls here; the notifier quits the event loop.
    [[maybe_unused]] const ssize_t n = ::write(g_termFds[0], &b, 1);
}
} // namespace

AppActivity::AppActivity(QObject *parent)
    : QObject(parent)
{
    m_unexposedTimer.setSingleShot(true);
    m_inactiveTimer.setSingleShot(true);
    connect(&m_unexposedTimer, &QTimer::timeout, this, &AppActivity::update);
    connect(&m_inactiveTimer, &QTimer::timeout, this, &AppActivity::update);
    if (auto *app = qobject_cast<QGuiApplication *>(QCoreApplication::instance()))
        connect(app, &QGuiApplication::applicationStateChanged, this, &AppActivity::update);
    // System suspend: never in mock mode / tests (no system bus there).
    if (qEnvironmentVariable("TESSERA_MOCK") != QLatin1String("1")) {
        QDBusConnection::systemBus().connect(QStringLiteral("org.freedesktop.login1"), QStringLiteral("/org/freedesktop/login1"),
                                             QStringLiteral("org.freedesktop.login1.Manager"), QStringLiteral("PrepareForSleep"),
                                             this, SLOT(onPrepareForSleep(bool)));
    }
    installTerminationHandler();
    update();
}

AppActivity::~AppActivity()
{
    if (m_window)
        m_window->removeEventFilter(this);
}

void AppActivity::installTerminationHandler()
{
    static bool done = false;
    if (done || !QCoreApplication::instance())
        return;
    done = true;
    struct sigaction old {};
    if (::sigaction(SIGTERM, nullptr, &old) != 0 || old.sa_handler != SIG_DFL)
        return;                                  // someone else handles it (test harness, launcher)
    if (::socketpair(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0, g_termFds) != 0)
        return;
    auto *notifier = new QSocketNotifier(g_termFds[1], QSocketNotifier::Read, QCoreApplication::instance());
    QObject::connect(notifier, &QSocketNotifier::activated, notifier, [notifier] {
        char b;
        [[maybe_unused]] const ssize_t n = ::read(g_termFds[1], &b, 1);
        notifier->setEnabled(false);
        QCoreApplication::quit();                // aboutToQuit: the recording is finalised
    });
    struct sigaction sa {};
    sa.sa_handler = onTerm;
    sigemptyset(&sa.sa_mask);
    sa.sa_flags = SA_RESTART;
    ::sigaction(SIGTERM, &sa, nullptr);
}

void AppActivity::setWindow(QWindow *w)
{
    if (w == m_window)
        return;
    if (m_window) {
        m_window->removeEventFilter(this);
        disconnect(m_window, nullptr, this, nullptr);
    }
    m_window = w;
    if (w) {
        w->installEventFilter(this);
        connect(w, &QWindow::visibleChanged, this, &AppActivity::update);
        connect(w, &QWindow::visibilityChanged, this, &AppActivity::update);
        connect(w, &QWindow::activeChanged, this, &AppActivity::update);
    }
    emit windowChanged();
    update();
}

bool AppActivity::eventFilter(QObject *watched, QEvent *event)
{
    if (watched == m_window && (event->type() == QEvent::Expose || event->type() == QEvent::Show || event->type() == QEvent::Hide))
        QMetaObject::invokeMethod(this, &AppActivity::update, Qt::QueuedConnection);
    return QObject::eventFilter(watched, event);
}

bool AppActivity::exposed() const
{
    if (m_simExposed >= 0)
        return m_simExposed == 1;
    return !m_window || m_window->isExposed();
}

bool AppActivity::active() const
{
    if (m_simActive >= 0)
        return m_simActive == 1;
    if (m_window)
        return m_window->isActive();
    return QGuiApplication::applicationState() == Qt::ApplicationActive;
}

void AppActivity::setUnexposedDelay(int ms)
{
    if (ms == m_unexposedDelay)
        return;
    m_unexposedDelay = qMax(0, ms);
    emit delaysChanged();
}

void AppActivity::setInactiveDelay(int ms)
{
    if (ms == m_inactiveDelay)
        return;
    m_inactiveDelay = qMax(0, ms);
    emit delaysChanged();
}

void AppActivity::simulate(const QString &what, bool on)
{
    const int v = on ? 1 : 0;
    if (what == QLatin1String("suspended"))
        m_simSuspended = v;
    else if (what == QLatin1String("hidden"))
        m_simHidden = v;
    else if (what == QLatin1String("exposed"))
        m_simExposed = v;
    else if (what == QLatin1String("active"))
        m_simActive = v;
    else if (what == QLatin1String("sleep"))
        m_simSleep = v;
    else
        return;
    update();
}

void AppActivity::clearSimulation()
{
    m_simSuspended = m_simHidden = m_simExposed = m_simActive = m_simSleep = -1;
    m_everActive = false;
    m_unexposedSince.invalidate();
    m_inactiveSince.invalidate();
    m_unexposedTimer.stop();
    m_inactiveTimer.stop();
    update();
}

void AppActivity::forgetActivation()
{
    m_everActive = false;
    m_inactiveSince.invalidate();
    m_inactiveTimer.stop();
    update();
}

void AppActivity::onPrepareForSleep(bool start)
{
    m_sleeping = start;
    update();
}

void AppActivity::setForeground(bool on, const QString &reason)
{
    if (on == m_foreground && reason == m_reason)
        return;
    m_foreground = on;
    m_reason = reason;
    emit foregroundChanged();
}

void AppActivity::update()
{
    const bool isExposed = exposed();
    const bool isActive = active();
    if (isActive)
        m_everActive = true;

    // Debounced inputs: a short frame-callback gap or a focus hand-over does not stop the sensor.
    const auto longEnough = [](bool cond, QElapsedTimer &since, QTimer &timer, int delay) {
        if (!cond) {
            since.invalidate();
            timer.stop();
            return false;
        }
        if (!since.isValid())
            since.start();
        const qint64 left = delay - since.elapsed();
        if (left <= 0)
            return true;
        timer.start(int(left));
        return false;
    };
    const bool unexposed = longEnough(!isExposed, m_unexposedSince, m_unexposedTimer, m_unexposedDelay);
    const bool inactive = longEnough(m_everActive && !isActive, m_inactiveSince, m_inactiveTimer, m_inactiveDelay);
    emit stateChanged();

    const Qt::ApplicationState state = QGuiApplication::applicationState();
    const bool suspended = m_simSuspended >= 0 ? m_simSuspended == 1
                                                : (state == Qt::ApplicationSuspended || state == Qt::ApplicationHidden);
    const bool hidden = m_simHidden >= 0 ? m_simHidden == 1
                                         : (m_window && (!m_window->isVisible() || m_window->visibility() == QWindow::Minimized
                                                         || m_window->visibility() == QWindow::Hidden));
    const bool sleeping = m_simSleep >= 0 ? m_simSleep == 1 : m_sleeping;

    if (suspended)
        setForeground(false, QStringLiteral("suspended"));
    else if (hidden)
        setForeground(false, QStringLiteral("hidden"));
    else if (sleeping)
        setForeground(false, QStringLiteral("sleep"));
    else if (unexposed)
        setForeground(false, QStringLiteral("unexposed"));
    else if (inactive)
        setForeground(false, QStringLiteral("inactive"));
    else
        setForeground(true, QString());
}
