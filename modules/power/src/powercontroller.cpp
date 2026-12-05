// SPDX-License-Identifier: GPL-3.0-or-later
#include "powercontroller.h"

#include "display.h"
#include "hardwarekeys.h"
#include "livesettings.h"
#include "registry.h"
#include "session.h"
#include "settingsstore.h"
#include "shellstate.h"
#include "telephony.h"

#ifdef TESSERA_HAVE_QPA
#include <qpa/qplatformscreen.h>
#endif

#include <QCoreApplication>
#include <QDateTime>
#include <QDBusConnection>
#include <QDBusServiceWatcher>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QEvent>
#include <QDir>
#include <QFile>
#include <QGuiApplication>
#include <QMouseEvent>
#include <QScreen>
#include <QTouchEvent>
#include <QJSEngine>
#include <QKeyEvent>
#include <QPointer>
#include <QQuickWindow>

namespace {
bool flag(const char *name) { return ShellState::instance()->property(name).toBool(); }

const QString kLogin = QStringLiteral("org.freedesktop.login1");
const QString kSensorSvc = QStringLiteral("net.hadess.SensorProxy");
const QString kSensorPath = QStringLiteral("/net/hadess/SensorProxy");
constexpr int kTapMaxMs = 300;
constexpr qreal kTapSlop = 10;
constexpr int kDpmsDelayMs = 400; // lets the QML fade-to-black finish before the panel goes

QString firstBacklight()
{
    const QDir d(QStringLiteral("/sys/class/backlight"));
    const auto names = d.entryList(QDir::Dirs | QDir::NoDotAndDotDot);
    return names.isEmpty() ? QString() : names.first();
}
}

PowerController *PowerController::instance()
{
    static PowerController *s = new PowerController;
    return s;
}

PowerController *PowerController::create(QQmlEngine *engine, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    if (!s->m_engine)
        s->m_engine = engine;
    return s;
}

QObject *PowerController::faceAuth() const
{
    if (m_faceOverride)
        return m_faceOverride;
    // services' FaceAuth (looked up by name: it may not exist in this build), else whatever
    // registered itself as "FaceAuth" (the lock screen's stand-in).
    if (!m_faceService && m_engine)
        m_faceService = m_engine->singletonInstance<QObject *>(QLatin1String("Tessera.Services"), QLatin1String("FaceAuth"));
    if (m_faceService)
        return m_faceService;
    return Registry::instance()->object(QStringLiteral("FaceAuth"));
}

void PowerController::setFaceAuth(QObject *face)
{
    if (m_faceOverride == face)
        return;
    m_faceOverride = face;
    Q_EMIT faceAuthChanged();
}

// face->method(arg) for a C++ invokable taking QString or a QML function (QVariant).
void PowerController::faceCall(const char *method, const QString &arg) const
{
    QObject *face = faceAuth();
    if (!face)
        return;
    const QMetaObject *mo = face->metaObject();
    const QByteArray m(method);
    if (mo->indexOfMethod((m + "(QString)").constData()) >= 0)
        QMetaObject::invokeMethod(face, method, Qt::DirectConnection, Q_ARG(QString, arg));
    else if (mo->indexOfMethod((m + "(QVariant)").constData()) >= 0)
        QMetaObject::invokeMethod(face, method, Qt::DirectConnection, Q_ARG(QVariant, QVariant(arg)));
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
    // Settings > Display & Brightness > Auto-Lock (display.autoLock, seconds, 0 = never), live.
    applyAutoLock();
    connect(LiveSettings::instance(), &LiveSettings::autoLockSecondsChanged, this, &PowerController::applyAutoLock);
    m_dim.setSingleShot(true);
    connect(&m_dim, &QTimer::timeout, this, &PowerController::onDim);
    m_dpms.setSingleShot(true);
    m_dpms.setInterval(kDpmsDelayMs);
    connect(&m_dpms, &QTimer::timeout, this, [this] { applyHardware(false); });

    // Display power backends, best first (reported honestly in dpmsBackend):
    //  kms       eglfs_kms connector DPMS through the QPA screen
    //  backlight logind Session.SetBrightness (works unprivileged on elogind)
    //  fbdev     /sys/class/graphics/fb0/blank when we can write it
    //  none      nothing; the QML layer paints black
    if (!Session::instance()->mock()) {
#ifdef TESSERA_HAVE_QPA
        m_kms = QGuiApplication::platformName() == QLatin1String("eglfs");
#endif
        m_backlightDev = firstBacklight();
        if (!QDBusConnection::systemBus().isConnected())
            m_backlightDev.clear();
        const QString p = QStringLiteral("/sys/class/graphics/fb0/blank");
        QFile f(p);
        if (f.exists() && f.open(QIODevice::WriteOnly))
            m_dpmsPath = p;
        if (m_kms)
            m_dpmsBackend = QStringLiteral("kms");
        else if (!m_backlightDev.isEmpty())
            m_dpmsBackend = QStringLiteral("backlight");
        else if (!m_dpmsPath.isEmpty())
            m_dpmsBackend = QStringLiteral("fbdev");
    }
}

void PowerController::applyAutoLock()
{
    const int ms = LiveSettings::instance()->autoLockSeconds() * 1000;
    if (ms == m_unlockedTimeoutMs)
        return;
    m_unlockedTimeoutMs = ms;
    Q_EMIT timeoutsChanged();
}

int PowerController::currentTimeoutMs() const
{
    return flag("locked") ? m_lockedTimeoutMs : m_unlockedTimeoutMs;
}

bool PowerController::callActive() const
{
    const QString s = Telephony::instance()->property("callState").toString();
    return s == QLatin1String("active") || s == QLatin1String("dialing") || s == QLatin1String("held");
}

bool PowerController::callBusy() const
{
    return Telephony::instance()->property("callState").toString() != QLatin1String("idle");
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
        m_lastPowerPress = QDateTime::currentMSecsSinceEpoch();
        if (!flag("screenOn")) {
            m_wokeOnPress = true;
            // Wake intent: the face scan starts with the press, in parallel with the display
            // ramp (biometrics spec 2.3, PW-1). FaceAuth ignores it when not locked / not allowed.
            faceCall("scan", QStringLiteral("wake"));
            wake();
        }
    });
    connect(keys, &HardwareKeys::powerShortPress, this, [this] {
        if (m_wokeOnPress) {
            m_wokeOnPress = false;
            return;
        }
        if (flag("powerMenuOpen")) {
            // The power sheet is open: the press cancels it and does not also lock.
            ShellState::instance()->setProperty("powerMenuOpen", false);
            userActivity();
            return;
        }
        if (incomingCall()) {
            // First press silences the ringer, the second declines.
            if (!m_ringSilenced) {
                silenceRinger();
                userActivity();
            } else {
                Telephony::instance()->hangup();
            }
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
    connect(state, &ShellState::powerMenuOpenChanged, this, [this] {
        // Opening the power menu is the quick "passcode next time" gesture (5.1 rule 5).
        if (flag("powerMenuOpen"))
            faceCall("requirePasscode", QStringLiteral("lockdown"));
        armIdle();
    });
    connect(this, &PowerController::idleInhibitorsChanged, this, [this] { armIdle(); });
    connect(this, &PowerController::timeoutsChanged, this, [this] { armIdle(); });

    connect(Telephony::instance(), &Telephony::callStateChanged, this, &PowerController::onCallStateChanged);

    if (auto *app = QCoreApplication::instance())
        app->installEventFilter(this);
    connectLogind();
    onCallStateChanged();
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
    m_dim.stop();
    setDimmed(false);
    if (!flag("screenOn"))
        return;
    const int t = currentTimeoutMs();
    if (t <= 0)
        return; // auto-lock "never" (only reachable while unlocked)
    m_idle.start(t);
    if (m_dimLeadMs > 0 && t > m_dimLeadMs + 1000)
        m_dim.start(t - m_dimLeadMs);
}

void PowerController::setDimmed(bool on)
{
    if (on == m_dimmed)
        return;
    m_dimmed = on;
    Q_EMIT dimmedChanged();
}

void PowerController::onDim()
{
    if (m_inhibitors > 0 || callBusy() || flag("powerMenuOpen") || !flag("screenOn"))
        return;
    setDimmed(true);
}

void PowerController::userActivity()
{
    if (flag("screenOn"))
        armIdle();
}

void PowerController::onIdle()
{
    // Inhibitors (video, calls, the power sheet) hold the screen on; look again later.
    if (m_inhibitors > 0 || callBusy() || flag("powerMenuOpen")) {
        if (currentTimeoutMs() > 0)
            m_idle.start(currentTimeoutMs());
        setDimmed(false);
        return;
    }
    sleepNow();
}

void PowerController::sleepNow()
{
    auto *state = ShellState::instance();
    state->setProperty("powerMenuOpen", false);
    // While the setup assistant is running nothing is locked: a lock screen would be waiting
    // under it when it finishes. The screen still turns off.
    if (!flag("locked") && flag("setupComplete"))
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
    if (on) {
        m_dpms.stop();
        applyHardware(true);
        m_suspend.stop();
        armIdle();
    } else {
        m_idle.stop();
        m_dim.stop();
        setDimmed(false);
        // The QML cover fades to black first; the panel follows shortly after.
        if (m_proximityBlanked)
            applyHardware(false);
        else
            m_dpms.start();
        if (m_suspendEnabled && !callBusy() && m_inhibitors == 0)
            m_suspend.start(m_suspendDelayMs);
    }
}

void PowerController::setSuspendEnabled(bool on)
{
    if (on == m_suspendEnabled)
        return;
    m_suspendEnabled = on;
    Q_EMIT suspendEnabledChanged();
    if (!on)
        m_suspend.stop();
    else if (!flag("screenOn") && !callBusy() && m_inhibitors == 0)
        m_suspend.start(m_suspendDelayMs);
}

// Switch the physical panel. Never touches ShellState.
void PowerController::applyHardware(bool on)
{
    // Scene-graph rendering must stop before the CRTC goes inactive: the kernel
    // rejects atomic commits that ask for a flip event on an off CRTC (-EINVAL),
    // which wedges Qt's flip wait and leaks GBM buffers. Resume after power-on.
    if (!on)
        setRenderGate(true);
#ifdef TESSERA_HAVE_QPA
    if (m_kms) {
        if (QScreen *s = QGuiApplication::primaryScreen()) {
            if (auto *h = s->handle())
                h->setPowerState(on ? QPlatformScreen::PowerStateOn : QPlatformScreen::PowerStateOff);
        }
    }
#endif
    // The backlight itself belongs to Display (single writer); we only ask.
    if (!m_backlightDev.isEmpty())
        DisplayService::instance()->setPanelBlanked(!on);
    if (m_dpmsBackend == QLatin1String("fbdev") && !m_dpmsPath.isEmpty()) {
        QFile f(m_dpmsPath);
        if (f.open(QIODevice::WriteOnly))
            f.write(on ? "0" : "4"); // FB_BLANK_UNBLANK / FB_BLANK_POWERDOWN
    }
    if (on)
        setRenderGate(false);
}

// Hide every visible QQuickWindow (stops rendering and page flips) while the
// panel is off, and show the same windows again on wake. Only active on the
// kms backend (or when renderGateEnabled is set, for tests).
void PowerController::setRenderGate(bool gated)
{
    if (!m_renderGateEnabled && !m_kms)
        return;
    if (gated == m_renderGated)
        return;
    if (gated) {
        m_gatedWindows.clear();
        const auto wins = QGuiApplication::topLevelWindows();
        for (QWindow *w : wins) {
            if (qobject_cast<QQuickWindow *>(w) && w->isVisible()) {
                m_gatedWindows.append(w);
                w->setVisible(false);
            }
        }
    } else {
        for (const QPointer<QWindow> &w : std::as_const(m_gatedWindows)) {
            if (w)
                w->setVisible(true);
        }
        m_gatedWindows.clear();
    }
    m_renderGated = gated;
    Q_EMIT renderGatedChanged();
}

void PowerController::logindAction(const char *method)
{
    QDBusConnection bus = QDBusConnection::systemBus();
    if (Session::instance()->mock() || !bus.isConnected()) {
        qInfo("tessera: %s requested (no system bus / mock: not executed)", method);
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(
        kLogin, QStringLiteral("/org/freedesktop/login1"),
        QStringLiteral("org.freedesktop.login1.Manager"), QString::fromLatin1(method));
    msg << false; // not interactive
    auto *w = new QDBusPendingCallWatcher(bus.asyncCall(msg), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [method](QDBusPendingCallWatcher *watcher) {
        QDBusPendingReply<> r = *watcher;
        if (r.isError())
            qWarning("tessera: logind %s failed: %s", method, qPrintable(r.error().message()));
        watcher->deleteLater();
    });
}

void PowerController::powerOff()
{
    SettingsStore::instance()->flush(); // the system goes down: deferred writes must not wait
    Q_EMIT powerOffRequested();
    logindAction("PowerOff");
}

void PowerController::reboot()
{
    SettingsStore::instance()->flush();
    Q_EMIT rebootRequested();
    logindAction("Reboot");
}

void PowerController::requestEmergency() { Q_EMIT emergencyRequested(); }

void PowerController::silenceRinger()
{
    if (m_ringSilenced || !incomingCall())
        return;
    m_ringSilenced = true;
    Q_EMIT ringSilencedChanged();
}

void PowerController::connectLogind()
{
    QDBusConnection bus = QDBusConnection::systemBus();
    if (Session::instance()->mock() || !bus.isConnected())
        return;
    bus.connect(kLogin, QStringLiteral("/org/freedesktop/login1"), QStringLiteral("org.freedesktop.login1.Manager"),
                QStringLiteral("PrepareForSleep"), this, SLOT(onPrepareForSleep(bool)));
    takeSleepInhibitor();
}

// A "delay" inhibitor gives us the time to lock + blank before the kernel sleeps.
void PowerController::takeSleepInhibitor()
{
    if (m_sleepFd.isValid())
        return;
    QDBusMessage msg = QDBusMessage::createMethodCall(
        kLogin, QStringLiteral("/org/freedesktop/login1"), QStringLiteral("org.freedesktop.login1.Manager"),
        QStringLiteral("Inhibit"));
    msg << QStringLiteral("sleep") << QStringLiteral("Tessera") << QStringLiteral("Lock and blank before sleep")
        << QStringLiteral("delay");
    auto *w = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(msg), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *watcher) {
        QDBusPendingReply<QDBusUnixFileDescriptor> r = *watcher;
        if (!r.isError() && !m_sleeping)
            m_sleepFd = r.value();
        watcher->deleteLater();
    });
}

void PowerController::onPrepareForSleep(bool starting)
{
    m_sleeping = starting;
    if (starting) {
        // Settle lock + blank, then let the system go.
        if (flag("screenOn") || !flag("locked"))
            sleepNow();
        m_dpms.stop();
        applyHardware(false);
        m_sleepFd = QDBusUnixFileDescriptor();
        return;
    }
    // Resumed. A power-key wake is a wake for the user too; any other source
    // (RTC, modem, SMS) leaves the screen off and goes back to sleep soon.
    takeSleepInhibitor();
    if (QDateTime::currentMSecsSinceEpoch() - m_lastPowerPress < 1500) {
        wake();
    } else if (!flag("screenOn")) {
        applyHardware(false);
        if (m_suspendEnabled && !callBusy() && m_inhibitors == 0)
            m_suspend.start(m_suspendDelayMs);
    }
}

void PowerController::doSuspend()
{
    if (flag("screenOn") || callBusy() || m_inhibitors > 0)
        return;
    QDBusConnection bus = QDBusConnection::systemBus();
    if (Session::instance()->mock() || !bus.isConnected()) {
        Q_EMIT suspendRequested();
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(
        kLogin, QStringLiteral("/org/freedesktop/login1"),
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
        if (m_ringSilenced) {
            m_ringSilenced = false;
            Q_EMIT ringSilencedChanged();
        }
        if (incoming)
            wakeForEvent();
    }
    if (callBusy())
        setDimmed(false);
    else
        userActivity(); // a call that ends starts the idle clock afresh
    m_proxWanted = callBusy();
    if (m_proxWanted)
        claimProximity();
    else
        releaseProximity();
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

// iio-sensor-proxy; absent on most desktops and in tests: silently skipped.
// Claimed only while a call exists so the sensor can power down otherwise.
void PowerController::claimProximity()
{
    if (Session::instance()->mock())
        return;
    QDBusConnection bus = QDBusConnection::systemBus();
    if (!bus.isConnected())
        return;
    if (!m_proxConnected) {
        m_proxConnected = true;
        bus.connect(kSensorSvc, kSensorPath, QStringLiteral("org.freedesktop.DBus.Properties"),
                    QStringLiteral("PropertiesChanged"), this,
                    SLOT(onSensorProps(QString, QVariantMap, QStringList)));
        // The proxy forgets claims when it restarts: claim again if a call is up.
        auto *watcher = new QDBusServiceWatcher(kSensorSvc, bus, QDBusServiceWatcher::WatchForOwnerChange, this);
        connect(watcher, &QDBusServiceWatcher::serviceOwnerChanged, this,
                [this](const QString &, const QString &, const QString &newOwner) {
                    if (!newOwner.isEmpty() && m_proxWanted)
                        claimProximity();
                });
    }
    QDBusMessage claim = QDBusMessage::createMethodCall(kSensorSvc, kSensorPath, kSensorSvc, QStringLiteral("ClaimProximity"));
    claim.setAutoStartService(false);
    auto *w = new QDBusPendingCallWatcher(bus.asyncCall(claim), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *watcher) {
        QDBusPendingReply<> r = *watcher;
        watcher->deleteLater();
        if (!r.isError() && m_proxWanted)
            seedProximity();
    });
}

void PowerController::seedProximity()
{
    QDBusMessage get = QDBusMessage::createMethodCall(kSensorSvc, kSensorPath, QStringLiteral("org.freedesktop.DBus.Properties"),
                                                      QStringLiteral("GetAll"));
    get.setAutoStartService(false);
    get << kSensorSvc;
    auto *w = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(get), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *watcher) {
        QDBusPendingReply<QVariantMap> r = *watcher;
        watcher->deleteLater();
        if (r.isError() || !m_proxWanted)
            return;
        const QVariantMap m = r.value();
        if (m.value(QStringLiteral("HasProximity")).toBool())
            setProximityNear(m.value(QStringLiteral("ProximityNear")).toBool());
    });
}

void PowerController::releaseProximity()
{
    setProximityNear(false);
    if (Session::instance()->mock() || !m_proxConnected)
        return;
    QDBusMessage rel = QDBusMessage::createMethodCall(kSensorSvc, kSensorPath, kSensorSvc, QStringLiteral("ReleaseProximity"));
    rel.setAutoStartService(false);
    QDBusConnection::systemBus().asyncCall(rel);
}

void PowerController::onSensorProps(const QString &iface, const QVariantMap &changed, const QStringList &)
{
    if (iface == QLatin1String("net.hadess.SensorProxy") && changed.contains(QStringLiteral("ProximityNear")))
        setProximityNear(changed.value(QStringLiteral("ProximityNear")).toBool());
}

bool PowerController::eventFilter(QObject *watched, QEvent *event)
{
    Q_UNUSED(watched)
    const auto t = event->type();
    switch (t) {
    case QEvent::MouseButtonPress:
    case QEvent::MouseButtonRelease:
    case QEvent::MouseMove:
    case QEvent::TouchBegin:
    case QEvent::TouchUpdate:
    case QEvent::TouchEnd:
    case QEvent::TouchCancel: {
        // A touch/mouse sequence that began while the screen was on must see its
        // end, or the handler holding the grab never deactivates (stuck edge
        // gesture, stuck touch in a client). Let it through, wake logic aside.
        bool &live = (t >= QEvent::TouchBegin && t <= QEvent::TouchCancel) ? m_liveTouch : m_liveMouse;
        const bool isEnd = t == QEvent::MouseButtonRelease || t == QEvent::TouchEnd || t == QEvent::TouchCancel;
        const bool isBegin = t == QEvent::MouseButtonPress || t == QEvent::TouchBegin;
        if (flag("screenOn")) {
            if (isBegin)
                live = true;
            else if (isEnd)
                live = false;
        } else if (live) {
            if (isEnd)
                live = false;
            return false;
        }
        if (!flag("screenOn")) {
            // A blanked panel wakes on a tap (press and release close together
            // in time and place), not on every touch: a pocket must not light
            // it up. Nothing reaches the UI either way.
            QPointF pos;
            if (auto *me = dynamic_cast<QMouseEvent *>(event))
                pos = me->globalPosition();
            else if (auto *te = dynamic_cast<QTouchEvent *>(event); te && !te->points().isEmpty())
                pos = te->points().first().globalPosition();
            if (t == QEvent::MouseButtonPress || t == QEvent::TouchBegin) {
                m_tapActive = true;
                m_tapPos = pos;
                m_tapTime = QDateTime::currentMSecsSinceEpoch();
            } else if (t == QEvent::MouseMove || t == QEvent::TouchUpdate) {
                if ((pos - m_tapPos).manhattanLength() > kTapSlop)
                    m_tapActive = false;
            } else if (t == QEvent::MouseButtonRelease || t == QEvent::TouchEnd) {
                const bool tap = m_tapActive && QDateTime::currentMSecsSinceEpoch() - m_tapTime <= kTapMaxMs
                                 && (pos - m_tapPos).manhattanLength() <= kTapSlop;
                m_tapActive = false;
                if (tap && m_tapToWake && !m_proximityNear)
                    wakeForEvent();
            } else {
                m_tapActive = false;
            }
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
