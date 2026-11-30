// SPDX-License-Identifier: GPL-3.0-or-later
#include "powercontroller.h"

#include "hardwarekeys.h"
#include "session.h"
#include "shellstate.h"
#include "telephony.h"

#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QEvent>
#include <QFile>
#include <QJSEngine>
#include <QKeyEvent>

namespace {
bool flag(const char *name) { return ShellState::instance()->property(name).toBool(); }
}

PowerController *PowerController::instance()
{
    static PowerController *s = new PowerController;
    return s;
}

PowerController *PowerController::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

PowerController::PowerController(QObject *parent)
    : QObject(parent)
    , m_dpmsBackend(QStringLiteral("none"))
{
    m_idle.setSingleShot(true);
    connect(&m_idle, &QTimer::timeout, this, &PowerController::onIdle);
    m_suspend.setSingleShot(true);
    connect(&m_suspend, &QTimer::timeout, this, &PowerController::doSuspend);
    m_suspendEnabled = qgetenv("TESSERA_SUSPEND") == "1";

    // DPMS: fbdev-style blank file. Anything else (KMS without it, offscreen,
    // nested) degrades to a no-op; the shell paints black itself.
    if (!Session::instance()->mock()) {
        const QString p = QStringLiteral("/sys/class/graphics/fb0/blank");
        QFile f(p);
        if (f.exists() && f.open(QIODevice::WriteOnly)) {
            m_dpmsPath = p;
            m_dpmsBackend = QStringLiteral("fbdev");
        }
    }
}

int PowerController::currentTimeoutMs() const
{
    return flag("locked") ? m_lockedTimeoutMs : m_unlockedTimeoutMs;
}

bool PowerController::callActive() const
{
    const QString s = Telephony::instance()->property("callState").toString();
    return s == QLatin1String("active") || s == QLatin1String("dialing");
}

bool PowerController::incomingCall() const
{
    return Telephony::instance()->property("callState").toString() == QLatin1String("ringing");
}

void PowerController::start()
{
    if (m_started)
        return;
    m_started = true;
    auto *state = ShellState::instance();
    auto *keys = HardwareKeys::instance();

    connect(keys, &HardwareKeys::powerPressed, this, [this] {
        // Wake on press (not release); the matching short press must then
        // not blank again.
        m_wokeOnPress = false;
        if (!flag("screenOn")) {
            m_wokeOnPress = true;
            wake();
        }
    });
    connect(keys, &HardwareKeys::powerShortPress, this, [this] {
        if (m_wokeOnPress) {
            m_wokeOnPress = false;
            return;
        }
        sleepNow();
    });
    connect(keys, &HardwareKeys::powerLongPress, this, [this] {
        m_wokeOnPress = false;
        userActivity();
    });
    connect(keys, &HardwareKeys::volumeUp, this, &PowerController::userActivity);
    connect(keys, &HardwareKeys::volumeDown, this, &PowerController::userActivity);

    connect(state, &ShellState::lockedChanged, this, [this] {
        Q_EMIT timeoutsChanged();
        armIdle();
    });
    connect(state, &ShellState::screenOnChanged, this, [this] { armIdle(); });
    connect(state, &ShellState::powerMenuOpenChanged, this, [this] { armIdle(); });
    connect(this, &PowerController::idleInhibitorsChanged, this, [this] { armIdle(); });
    connect(this, &PowerController::timeoutsChanged, this, [this] { armIdle(); });

    connect(Telephony::instance(), &Telephony::callStateChanged, this, &PowerController::onCallStateChanged);

    if (auto *app = QCoreApplication::instance())
        app->installEventFilter(this);
    startProximitySensor();
    armIdle();
}

void PowerController::inhibitIdle() { setIdleInhibitors(m_inhibitors + 1); }
void PowerController::uninhibitIdle() { setIdleInhibitors(qMax(0, m_inhibitors - 1)); }

void PowerController::setIdleInhibitors(int n)
{
    n = qMax(0, n);
    if (n == m_inhibitors)
        return;
    m_inhibitors = n;
    Q_EMIT idleInhibitorsChanged();
}

void PowerController::armIdle()
{
    m_idle.stop();
    if (!flag("screenOn"))
        return;
    m_idle.start(currentTimeoutMs());
}

void PowerController::userActivity()
{
    if (flag("screenOn"))
        armIdle();
}

void PowerController::onIdle()
{
    // Inhibitors (video, calls, the power sheet) hold the screen on; look again later.
    if (m_inhibitors > 0 || callActive() || flag("powerMenuOpen")) {
        m_idle.start(currentTimeoutMs());
        return;
    }
    sleepNow();
}

void PowerController::sleepNow()
{
    auto *state = ShellState::instance();
    state->setProperty("powerMenuOpen", false);
    if (!flag("locked"))
        state->lock();
    applyScreen(false);
}

void PowerController::wake()
{
    applyScreen(true);
}

void PowerController::wakeForEvent()
{
    if (!flag("screenOn"))
        wake();
}

void PowerController::applyScreen(bool on)
{
    auto *state = ShellState::instance();
    if (on && m_proximityBlanked)
        return;
    if (flag("screenOn") != on)
        state->setProperty("screenOn", on);
    if (!m_dpmsPath.isEmpty()) {
        QFile f(m_dpmsPath);
        if (f.open(QIODevice::WriteOnly))
            f.write(on ? "0" : "4"); // FB_BLANK_UNBLANK / FB_BLANK_POWERDOWN
    }
    if (on) {
        m_suspend.stop();
        armIdle();
    } else {
        m_idle.stop();
        if (m_suspendEnabled && !callActive() && m_inhibitors == 0)
            m_suspend.start(m_suspendDelayMs);
    }
}

void PowerController::doSuspend()
{
    if (flag("screenOn") || callActive() || m_inhibitors > 0)
        return;
    QDBusConnection bus = QDBusConnection::systemBus();
    if (Session::instance()->mock() || !bus.isConnected()) {
        Q_EMIT suspendRequested();
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.freedesktop.login1"), QStringLiteral("/org/freedesktop/login1"),
        QStringLiteral("org.freedesktop.login1.Manager"), QStringLiteral("Suspend"));
    msg << false; // not interactive
    auto *w = new QDBusPendingCallWatcher(bus.asyncCall(msg), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [](QDBusPendingCallWatcher *watcher) {
        QDBusPendingReply<> r = *watcher;
        if (r.isError())
            qWarning("tessera: logind Suspend failed: %s", qPrintable(r.error().message()));
        watcher->deleteLater();
    });
}

void PowerController::onCallStateChanged()
{
    const bool incoming = incomingCall();
    if (incoming != m_wasIncoming) {
        m_wasIncoming = incoming;
        Q_EMIT incomingCallChanged();
        if (incoming)
            wakeForEvent();
    }
    updateProximityBlank();
}

void PowerController::setProximityNear(bool near)
{
    if (near == m_proximityNear)
        return;
    m_proximityNear = near;
    Q_EMIT proximityNearChanged();
    updateProximityBlank();
}

void PowerController::updateProximityBlank()
{
    const bool blank = m_proximityNear && callActive();
    if (blank == m_proximityBlanked)
        return;
    m_proximityBlanked = blank;
    Q_EMIT proximityBlankedChanged();
    // Blank without locking (the call UI stays); restore when the ear moves away.
    applyScreen(!blank);
}

void PowerController::startProximitySensor()
{
    // iio-sensor-proxy; absent on most desktops and in tests: silently skipped.
    if (Session::instance()->mock())
        return;
    QDBusConnection bus = QDBusConnection::systemBus();
    if (!bus.isConnected())
        return;
    const QString svc = QStringLiteral("net.hadess.SensorProxy");
    const QString path = QStringLiteral("/net/hadess/SensorProxy");
    QDBusMessage claim = QDBusMessage::createMethodCall(svc, path, svc, QStringLiteral("ClaimProximity"));
    claim.setAutoStartService(false);
    auto *w = new QDBusPendingCallWatcher(bus.asyncCall(claim), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, svc, path](QDBusPendingCallWatcher *watcher) {
        QDBusPendingReply<> r = *watcher;
        watcher->deleteLater();
        if (r.isError())
            return;
        QDBusConnection::systemBus().connect(
            svc, path, QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("PropertiesChanged"),
            this, SLOT(onSensorProps(QString, QVariantMap, QStringList)));
    });
}

void PowerController::onSensorProps(const QString &iface, const QVariantMap &changed, const QStringList &)
{
    if (iface == QLatin1String("net.hadess.SensorProxy") && changed.contains(QStringLiteral("ProximityNear")))
        setProximityNear(changed.value(QStringLiteral("ProximityNear")).toBool());
}

bool PowerController::eventFilter(QObject *watched, QEvent *event)
{
    Q_UNUSED(watched)
    switch (event->type()) {
    case QEvent::MouseButtonPress:
    case QEvent::MouseButtonRelease:
    case QEvent::MouseMove:
    case QEvent::TouchBegin:
    case QEvent::TouchUpdate:
    case QEvent::TouchEnd:
    case QEvent::TouchCancel: {
        if (!flag("screenOn")) {
            // Touching a blanked screen wakes it (not at an ear); the touch
            // itself must not reach the UI.
            const auto t = event->type();
            if (t == QEvent::MouseButtonPress || t == QEvent::TouchBegin)
                wakeForEvent();
            return true;
        }
        userActivity();
        break;
    }
    case QEvent::KeyPress: {
        const int k = static_cast<QKeyEvent *>(event)->key();
        if (k != Qt::Key_PowerOff && k != Qt::Key_PowerDown)
            userActivity();
        break;
    }
    default:
        break;
    }
    return false;
}
