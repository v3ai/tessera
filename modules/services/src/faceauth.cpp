// SPDX-License-Identifier: GPL-3.0-or-later
#include "faceauth.h"

#include "authservice.h"
#include "authstate.h"
#include "dbussignal.h"
#include "display.h"
#include "livesettings.h"
#include "passcodeauth.h"
#include "registry.h"
#include "session.h"
#include "settingsstore.h"
#include "shellstate.h"
#include "telephony.h"

#include <QBuffer>
#include <QDBusArgument>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusServiceWatcher>
#include <QImage>
#include <QImageWriter>
#include <QLinearGradient>
#include <QMetaEnum>
#include <QPainter>
#include <QQmlEngine>

namespace {
const QString kEngineService = QStringLiteral("org.tessera.FaceEngine1");
const QString kEnginePath = QStringLiteral("/org/tessera/FaceEngine1");
const QString kEngineIface = QStringLiteral("org.tessera.FaceEngine1");
const QString kSettingsKey = QStringLiteral("faceUnlock");
constexpr qint64 kHourMs = 3600 * 1000;
constexpr int kScanGuardMs = 8000;     // the engine caps a scan at 6 s; a dead daemon must not hang us
constexpr int kAdaptiveWindowMs = 10000;

struct EngineSignal {
    const char *name;
    const char *slot;
};
const EngineSignal kEngineSignals[] = {
    {"ScanState", SLOT(onEngineScanState(QDBusMessage))},
    {"ScanResult", SLOT(onEngineScanResult(QDBusMessage))},
    {"Prepared", SLOT(onEnginePrepared(QDBusMessage))},
    {"EnrolProgress", SLOT(onEngineEnrolProgress(QDBusMessage))},
    {"EnrolPreview", SLOT(onEngineEnrolPreview(QDBusMessage))},
    {"EnrolFinished", SLOT(onEngineEnrolFinished(QDBusMessage))},
};

qint64 clock(const QString &key)
{
    const QVariant v = AuthState::instance()->value(key);
    return v.isValid() ? v.toLongLong() : -1;
}

bool locked()
{
    return ShellState::instance()->property("locked").toBool();
}

bool screenOn()
{
    return ShellState::instance()->property("screenOn").toBool();
}

bool automatic(const QString &reason)
{
    return reason == QLatin1String("wake") || reason == QLatin1String("event");
}
} // namespace

FaceAuth::FaceAuth(QObject *parent)
    : QObject(parent)
{
    auto *session = Session::instance();
    if (session->mock())
        m_backend = QStringLiteral("mock");
    else
        m_backend = QDBusConnection::sessionBus().isConnected() ? QStringLiteral("engine") : QStringLiteral("unavailable");

    m_mockTimer.setSingleShot(true);
    connect(&m_mockTimer, &QTimer::timeout, this, &FaceAuth::mockScan);
    m_mockEnrolTimer.setInterval(100);
    connect(&m_mockEnrolTimer, &QTimer::timeout, this, &FaceAuth::mockEnrolTick);
    m_scanGuard.setSingleShot(true);
    connect(&m_scanGuard, &QTimer::timeout, this, [this] {
        if (m_state == FaceScanning || m_state == FaceAwaitingBlink) {
            qWarning("services: face engine did not answer the scan");
            if (m_engineScanId)
                callEngine(QStringLiteral("CancelScan"), {m_engineScanId});
            finish(QStringLiteral("cameraError"));
        }
    });
    m_releaseTimer.setSingleShot(true);
    m_releaseTimer.setInterval(kReleaseAfterUnlockMs);
    connect(&m_releaseTimer, &QTimer::timeout, this, [this] {
        if (m_backend == QLatin1String("engine") && !locked())
            callEngine(QStringLiteral("Release"));
    });
    m_policyTimer.setInterval(60000);
    connect(&m_policyTimer, &QTimer::timeout, this, &FaceAuth::refresh);

    auto *shell = ShellState::instance();
    connect(shell, &ShellState::lockedChanged, this, &FaceAuth::onLockedChanged);
    connect(shell, &ShellState::screenOnChanged, this, &FaceAuth::onScreenOnChanged);
    connect(shell, &ShellState::powerMenuOpenChanged, this, &FaceAuth::onPowerMenuChanged);
    connect(shell, &ShellState::wakeRequested, this, [this](const QString &reason) { m_lastWakeReason = reason; });
    connect(Telephony::instance(), &Telephony::callStateChanged, this, &FaceAuth::onCallStateChanged);
    connect(DisplayService::instance(), &DisplayService::proximityChanged, this, [this] {
        // SV-5: something covers the sensor during an automatic scan (pocket, face down).
        if (scanning() && automatic(m_scanReason) && proximityNear())
            cancel();
    });
    auto *passcode = PasscodeAuth::instance();
    connect(passcode, &PasscodeAuth::passcodeSetChanged, this, &FaceAuth::refresh);
    connect(passcode, &PasscodeAuth::lockoutChanged, this, &FaceAuth::refresh);
    connect(SettingsStore::instance(), &SettingsStore::changed, this, [this](const QString &key) {
        if (key.isEmpty() || key == kSettingsKey || key.startsWith(kSettingsKey + QLatin1Char('.'))) {
            Q_EMIT optionsChanged();
            refresh();
            updateProximityHold();
        }
    });
    connect(AuthState::instance(), &AuthState::changed, this, &FaceAuth::refresh);

    if (m_backend == QLatin1String("mock") && qEnvironmentVariableIntValue("TESSERA_MOCK_FACE") == 1) {
        // Enrolled, enabled and the policy satisfied (10.1). Face needs a passcode: turn the mock one on.
        m_mockEnrolled = true;
        passcode->setPasscodeSet(true);
        setOption(QStringLiteral("enabled"), true);
        const qint64 now = AuthClock::nowMs();
        AuthState::instance()->set({{QStringLiteral("lastPasscodeUnlockMs"), now},
                                    {QStringLiteral("lastAnyUnlockMs"), now},
                                    {QStringLiteral("faceFailures"), 0},
                                    {QStringLiteral("forced"), QVariant()}});
    }
    if (m_backend == QLatin1String("engine")) {
        // The engine accepts only the Auth1 owner: use the connection AuthService exports on.
        setBus(QDBusConnection::sessionBus());
        // The shell exports org.tessera.Auth1 as soon as the face or passcode code is in use.
        if (session->compositor())
            QTimer::singleShot(0, this, [] { AuthService::instance()->start(); });
    }
    if (locked())
        m_policyTimer.start();
    m_lastReason = requireReason();
    Registry::instance()->registerObject(QStringLiteral("FaceAuth"), this);
}

FaceAuth *FaceAuth::instance()
{
    static FaceAuth *s = new FaceAuth(nullptr);
    return s;
}

FaceAuth *FaceAuth::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QQmlEngine::setObjectOwnership(s, QQmlEngine::CppOwnership);
    return s;
}

// ------------------------------------------------------------------ properties

bool FaceAuth::available() const
{
    if (m_backend == QLatin1String("mock"))
        return m_mockAvailable;
    if (m_backend != QLatin1String("engine"))
        return false;
    return m_info.value(QStringLiteral("cameraFound")).toBool() && m_info.value(QStringLiteral("modelsFound")).toBool();
}

bool FaceAuth::enrolled() const
{
    if (m_backend == QLatin1String("mock"))
        return m_mockEnrolled;
    return m_info.value(QStringLiteral("enrolled")).toBool();
}

QVariantMap FaceAuth::options() const
{
    return SettingsStore::instance()->value(kSettingsKey).toMap();
}

void FaceAuth::setOption(const QString &key, bool on)
{
    QVariantMap o = options();
    if (o.value(key).toBool() == on && o.contains(key))
        return;
    o.insert(key, on);
    SettingsStore::instance()->setValue(kSettingsKey, o);
}

bool FaceAuth::enabled() const
{
    return options().value(QStringLiteral("enabled")).toBool();
}

void FaceAuth::setEnabled(bool on)
{
    if (on == enabled())
        return;
    if (on)
        requirePasscode(QStringLiteral("settings")); // rule 6: until the next passcode unlock
    else
        cancel();
    setOption(QStringLiteral("enabled"), on);
    Q_EMIT authStateChanged();
}

bool FaceAuth::requireBlink() const
{
    return options().value(QStringLiteral("requireBlink")).toBool();
}

void FaceAuth::setRequireBlink(bool on)
{
    if (on == requireBlink())
        return;
    if (!on)
        requirePasscode(QStringLiteral("settings")); // lowering a protection is a settings change
    setOption(QStringLiteral("requireBlink"), on);
    Q_EMIT authStateChanged();
}

bool FaceAuth::openOnMatch() const
{
    return options().value(QStringLiteral("openOnMatch")).toBool();
}

void FaceAuth::setOpenOnMatch(bool on)
{
    if (on == openOnMatch())
        return;
    if (on)
        requirePasscode(QStringLiteral("settings"));
    setOption(QStringLiteral("openOnMatch"), on);
    Q_EMIT authStateChanged();
}

QString FaceAuth::reasonFor(const Facts &f)
{
    if (!f.sameBoot || f.lastPasscode < 0)
        return QStringLiteral("boot");
    if (f.lastAny < 0 || f.now - f.lastAny > kIdleMaxH * kHourMs)
        return QStringLiteral("idle");
    if (f.now - f.lastPasscode > kPasscodeMaxAgeH * kHourMs
        && (f.lastFace < 0 || f.now - f.lastFace > kFaceRecentH * kHourMs))
        return QStringLiteral("passcodeAge");
    if (f.faceFailures >= kMaxFailures)
        return QStringLiteral("faceFailures");
    if (f.forced == QLatin1String("lockdown") || f.forced == QLatin1String("settings"))
        return f.forced;
    if (f.modelMismatch)
        return QStringLiteral("model");
    if (f.lockout)
        return QStringLiteral("lockout");
    return QString();
}

QString FaceAuth::requireReason() const
{
    if (m_backend == QLatin1String("mock") && !m_mockRequireReason.isEmpty())
        return m_mockRequireReason;
    auto *st = AuthState::instance();
    Facts f;
    f.sameBoot = st->sameBoot();
    f.now = AuthClock::nowMs();
    if (f.sameBoot) {
        f.lastPasscode = clock(QStringLiteral("lastPasscodeUnlockMs"));
        f.lastAny = clock(QStringLiteral("lastAnyUnlockMs"));
        f.lastFace = clock(QStringLiteral("lastFaceUnlockMs"));
        f.faceFailures = st->value(QStringLiteral("faceFailures"), 0).toInt();
    }
    f.forced = st->value(QStringLiteral("forced")).toString();
    f.modelMismatch = needsReenrol();
    f.lockout = PasscodeAuth::instance()->lockedOut();
    return reasonFor(f);
}

bool FaceAuth::allowed() const
{
    return m_backend != QLatin1String("unavailable") && available() && enabled() && enrolled()
        && PasscodeAuth::instance()->passcodeSet() && !passcodeRequired();
}

FaceAuth::State FaceAuth::state() const
{
    if (m_backend == QLatin1String("mock") && m_mockState.isValid()) {
        bool ok = false;
        const int n = m_mockState.toInt(&ok);
        if (ok && n >= 0 && n <= FaceError)
            return State(n);
        const QMetaEnum e = QMetaEnum::fromType<State>();
        const int v = e.keyToValue(m_mockState.toString().toLatin1().constData(), &ok);
        if (ok)
            return State(v);
    }
    return m_state;
}

bool FaceAuth::matched() const
{
    return state() == FaceMatched && locked();
}

int FaceAuth::failedAttempts() const
{
    auto *st = AuthState::instance();
    if (!st->sameBoot())
        return 0;
    return qBound(0, st->value(QStringLiteral("faceFailures"), 0).toInt(), kMaxFailures);
}

void FaceAuth::setMockEnrolled(bool on)
{
    if (on == m_mockEnrolled)
        return;
    m_mockEnrolled = on;
    Q_EMIT enrolledChanged();
    Q_EMIT authStateChanged();
    refresh();
    updateProximityHold();
}

void FaceAuth::setMockAvailable(bool on)
{
    if (on == m_mockAvailable)
        return;
    m_mockAvailable = on;
    Q_EMIT availableChanged();
    Q_EMIT authStateChanged();
    refresh();
}

void FaceAuth::setMockState(const QVariant &s)
{
    QVariant v = s;
    if ((v.typeId() == QMetaType::QString && v.toString().isEmpty()) || (v.canConvert<int>() && v.toString() == QLatin1String("-1")))
        v = QVariant();
    if (v == m_mockState)
        return;
    m_mockState = v;
    Q_EMIT stateChanged();
}

void FaceAuth::setMockRequireReason(const QString &r)
{
    if (r == m_mockRequireReason)
        return;
    m_mockRequireReason = r;
    refresh();
    Q_EMIT policyChanged(); // even when the computed reason did not change
}

// ------------------------------------------------------------------ policy

void FaceAuth::refresh()
{
    const QString reason = requireReason();
    const QString sig = reason + QLatin1Char('|') + QString::number(allowed()) + QLatin1Char('|')
        + QString::number(failedAttempts());
    if (sig != m_lastReason) {
        m_lastReason = sig;
        Q_EMIT policyChanged();
        Q_EMIT authStateChanged();
        if (!allowed() && scanning())
            cancel();
    }
}

void FaceAuth::requirePasscode(const QString &reason)
{
    if (reason != QLatin1String("lockdown") && reason != QLatin1String("settings"))
        return;
    AuthState::instance()->set(QStringLiteral("forced"), reason);
    refresh();
}

void FaceAuth::recordUnlock(const QString &method)
{
    const qint64 now = AuthClock::nowMs();
    QVariantMap v{{QStringLiteral("lastAnyUnlockMs"), now}, {QStringLiteral("faceFailures"), 0}};
    if (method == QLatin1String("face"))
        v.insert(QStringLiteral("lastFaceUnlockMs"), now);
    if (method == QLatin1String("passcode")) {
        v.insert(QStringLiteral("lastPasscodeUnlockMs"), now);
        v.insert(QStringLiteral("forced"), QVariant()); // rules 5-7 clear on a passcode unlock
    }
    m_notedSinceLock = true;
    AuthState::instance()->set(v);
    refresh();
}

void FaceAuth::notePasscodeUnlock()
{
    recordUnlock(QStringLiteral("passcode"));
    // 6.9: the passcode right after a near miss teaches the engine this look.
    if (m_backend == QLatin1String("engine") && m_lastFailedScanId && m_lastFailedAt >= 0
        && AuthClock::nowMs() - m_lastFailedAt <= kAdaptiveWindowMs)
        callEngine(QStringLiteral("AddAdaptive"), {m_lastFailedScanId});
    m_lastFailedScanId = 0;
}

void FaceAuth::noteUnlock(const QString &method)
{
    if (method == QLatin1String("passcode"))
        notePasscodeUnlock();
    else
        recordUnlock(method == QLatin1String("face") ? method : QStringLiteral("none"));
}

void FaceAuth::setClockForTesting(double ms, const QString &bootId)
{
    AuthClock::setOverride(qint64(ms), bootId);
    refresh();
}

void FaceAuth::resetForTesting()
{
    m_mockTimer.stop();
    m_mockEnrolTimer.stop();
    m_scanGuard.stop();
    m_releaseTimer.stop();
    m_mockEnrolled = false;
    m_mockAvailable = true;
    m_mockResult = QStringLiteral("match");
    m_mockLatencyMs = 600;
    m_mockState = QVariant();
    m_mockRequireReason.clear();
    m_state = FaceIdle;
    m_scanReason.clear();
    m_autoScanDone = false;
    m_lastWakeReason.clear();
    m_engineScanId = 0;
    m_lastFailedScanId = 0;
    m_notedSinceLock = false;
    m_enrolSession = 0;
    m_mockEnrolWaiting = false;
    AuthState::instance()->clear();
    SettingsStore::instance()->remove(kSettingsKey);
    DisplayService::instance()->holdProximity(false);
    Q_EMIT enrolledChanged();
    Q_EMIT availableChanged();
    Q_EMIT optionsChanged();
    Q_EMIT mockChanged();
    Q_EMIT stateChanged();
    m_lastReason.clear();
    refresh();
}

// ------------------------------------------------------------------ triggers

bool FaceAuth::callBusy() const
{
    return Telephony::instance()->callState() != QLatin1String("idle");
}

bool FaceAuth::proximityNear() const
{
    auto *d = DisplayService::instance();
    return d->proximitySensor() && d->proximityNear();
}

void FaceAuth::updateProximityHold()
{
    // Claim only while the locked screen is on and a wake scan could run (the sensor costs power).
    DisplayService::instance()->holdProximity(locked() && screenOn() && enabled() && enrolled());
}

bool FaceAuth::scan(const QString &reason)
{
    if (!allowed() || !locked() || callBusy())
        return false;
    if (!screenOn() && reason != QLatin1String("wake"))
        return false;
    if (m_state == FaceScanning || m_state == FaceAwaitingBlink)
        return false;
    if (automatic(reason)) {
        if (m_autoScanDone)
            return false; // one automatic scan per wake (5.4)
        m_autoScanDone = true;
        if (proximityNear())
            return false; // SV-5: in a pocket or face down
    }
    m_scanReason = reason;
    if (m_backend == QLatin1String("mock")) {
        setState(FaceScanning);
        if (m_mockResult != QLatin1String("hang"))
            m_mockTimer.start(qMax(0, m_mockLatencyMs));
        return true;
    }
    setState(FaceScanning);
    m_engineScanId = 0;
    m_engineScanPending = true;
    m_scanGuard.start(kScanGuardMs);
    const QVariantMap opts{{QStringLiteral("requireBlink"), requireBlink()}, {QStringLiteral("reason"), reason}};
    callEngine(QStringLiteral("Scan"), {opts}, [this](const QDBusMessage &reply) {
        m_engineScanPending = false;
        if (reply.type() != QDBusMessage::ReplyMessage || reply.arguments().isEmpty()) {
            if (m_state == FaceScanning)
                finish(QStringLiteral("cameraError"));
            return;
        }
        m_engineScanId = reply.arguments().constFirst().toUInt();
    });
    return true;
}

void FaceAuth::cancel()
{
    m_mockTimer.stop();
    m_scanGuard.stop();
    if (m_state == FaceScanning || m_state == FaceAwaitingBlink) {
        if (m_backend == QLatin1String("engine") && m_engineScanId)
            callEngine(QStringLiteral("CancelScan"), {m_engineScanId});
        m_engineScanId = 0;
        setState(FaceIdle);
        Q_EMIT scanFinished(QStringLiteral("cancelled"));
    }
}

void FaceAuth::setState(State s)
{
    if (s == m_state)
        return;
    m_state = s;
    Q_EMIT stateChanged();
}

void FaceAuth::finish(const QString &result)
{
    m_mockTimer.stop();
    m_scanGuard.stop();
    State s = FaceError;
    if (result == QLatin1String("matched"))
        s = FaceMatched;
    else if (result == QLatin1String("failed"))
        s = FaceFailed;
    else if (result == QLatin1String("noFace"))
        s = FaceNoFace;
    else if (result == QLatin1String("tooDark"))
        s = FaceTooDark;
    else if (result == QLatin1String("cameraBusy"))
        s = FaceCameraBusy;
    else if (result == QLatin1String("cancelled"))
        s = FaceIdle;
    const uint id = m_engineScanId;
    m_engineScanId = 0;
    setState(s); // before the failure count: the policy update must not see a running scan
    if (result == QLatin1String("failed")) {
        // 5.4: only a scan that saw a face and never matched counts.
        auto *st = AuthState::instance();
        const int n = st->sameBoot() ? st->value(QStringLiteral("faceFailures"), 0).toInt() : 0;
        st->set(QStringLiteral("faceFailures"), qMin(n + 1, kMaxFailures));
        m_lastFailedScanId = id;
        m_lastFailedAt = AuthClock::nowMs();
    }
    Q_EMIT scanFinished(result);
    refresh();
}

void FaceAuth::mockScan()
{
    if (m_state != FaceScanning && m_state != FaceAwaitingBlink)
        return;
    const QString r = m_mockResult;
    if (r == QLatin1String("match")) {
        if (requireBlink() && m_state == FaceScanning) {
            setState(FaceAwaitingBlink);
            m_mockTimer.start(qMax(0, m_mockLatencyMs / 2));
            return;
        }
        finish(QStringLiteral("matched"));
    } else if (r == QLatin1String("nomatch")) {
        finish(QStringLiteral("failed"));
    } else if (r == QLatin1String("noface")) {
        finish(QStringLiteral("noFace"));
    } else if (r == QLatin1String("dark")) {
        finish(QStringLiteral("tooDark"));
    } else if (r == QLatin1String("busy")) {
        finish(QStringLiteral("cameraBusy"));
    } else if (r != QLatin1String("hang")) {
        finish(QStringLiteral("cameraError"));
    }
}

FaceAuth::EngineAction FaceAuth::wakeAction(bool enabled, bool haveInfo, bool enrolled, bool prewarm)
{
    if (!enabled)
        return EngineNothing;
    if (!haveInfo)
        return EngineGetInfo;
    return enrolled && prewarm ? EnginePrepare : EngineNothing;
}

void FaceAuth::onLockedChanged()
{
    if (locked()) {
        m_notedSinceLock = false;
        m_releaseTimer.stop();
        m_policyTimer.start();
        // Every call here may D-Bus-start tessera-faced (and libcamera enumerates all sensors), on
        // every lock = every screen-off. Not enabled: nothing to prepare, leave the engine alone.
        // Enabled and the cached info says enrolled: Prepare (its Prepared signal refreshes the info).
        // Enabled with no info yet: ask once.
        if (m_backend == QLatin1String("engine")) {
            switch (wakeAction(enabled(), !m_info.isEmpty(), enrolled(), LiveSettings::instance()->facePrewarm())) {
            case EngineNothing: break;
            case EngineGetInfo: refreshInfo(); break;
            case EnginePrepare: callEngine(QStringLiteral("Prepare")); break;
            }
        }
    } else {
        // Unlocked. The lock screen normally says how (noteUnlock); otherwise infer it.
        if (!m_notedSinceLock) {
            if (m_state == FaceMatched)
                recordUnlock(QStringLiteral("face"));
            else if (PasscodeAuth::instance()->passcodeSet())
                notePasscodeUnlock();
            else
                recordUnlock(QStringLiteral("none"));
        }
        cancel();
        setState(FaceIdle);
        m_policyTimer.stop();
        if (m_backend == QLatin1String("engine"))
            m_releaseTimer.start();
    }
    updateProximityHold();
    refresh();
    Q_EMIT stateChanged(); // matched depends on locked
}

void FaceAuth::onScreenOnChanged()
{
    updateProximityHold();
    if (!screenOn()) {
        cancel();
        setState(FaceIdle); // matched ends when the screen turns off (7.1)
        m_autoScanDone = false;
        return;
    }
    if (!locked())
        return;
    refresh();
    const QString why = m_lastWakeReason;
    m_lastWakeReason.clear();
    scan(why.isEmpty() || why == QLatin1String("user") ? QStringLiteral("wake") : QStringLiteral("event"));
}

void FaceAuth::onCallStateChanged()
{
    if (callBusy())
        cancel(); // no camera during calls (9)
}

void FaceAuth::onPowerMenuChanged()
{
    if (ShellState::instance()->property("powerMenuOpen").toBool()) {
        cancel();
        requirePasscode(QStringLiteral("lockdown"));
    }
}

// ------------------------------------------------------------------ engine client

void FaceAuth::setBus(const QDBusConnection &bus)
{
    if (m_engineWatcher) {
        m_engineWatcher->deleteLater();
        m_engineWatcher = nullptr;
    }
    if (m_engineConnected) {
        for (const EngineSignal &sig : kEngineSignals)
            m_bus.disconnect(kEngineService, kEnginePath, kEngineIface, QString::fromLatin1(sig.name), this, sig.slot);
        m_engineConnected = false;
    }
    m_bus = bus;
    connectEngine();
}

void FaceAuth::setBackendForTesting(const QString &backend)
{
    if (backend.isEmpty())
        m_backend = Session::instance()->mock() ? QStringLiteral("mock") : QStringLiteral("engine");
    else
        m_backend = backend;
    m_info.clear();
    Q_EMIT availableChanged();
    Q_EMIT enrolledChanged();
    m_lastReason.clear();
    refresh();
}

void FaceAuth::connectEngine()
{
    if (!m_bus.isConnected())
        return;
    bool ok = true;
    for (const EngineSignal &sig : kEngineSignals)
        ok = DBusSignal::connect(m_bus, kEngineService, kEnginePath, kEngineIface, QString::fromLatin1(sig.name), this,
                                 sig.slot)
            && ok;
    m_engineConnected = ok;
    m_engineWatcher = new QDBusServiceWatcher(kEngineService, m_bus, QDBusServiceWatcher::WatchForUnregistration, this);
    connect(m_engineWatcher, &QDBusServiceWatcher::serviceUnregistered, this, [this] {
        // The daemon exited (idle) or crashed: a running scan or enrolment cannot finish.
        if (m_state == FaceScanning || m_state == FaceAwaitingBlink)
            finish(QStringLiteral("cameraError"));
        if (m_enrolSession) {
            const uint s = m_enrolSession;
            m_enrolSession = 0;
            Q_EMIT enrolFinished(s, false, QStringLiteral("engine"));
        }
    });
}

void FaceAuth::callEngine(const QString &method, const QVariantList &args,
                          std::function<void(const QDBusMessage &)> done)
{
    if (!m_bus.isConnected()) {
        if (done)
            done(QDBusMessage::createError(QStringLiteral("org.freedesktop.DBus.Error.Disconnected"), QString()));
        return;
    }
    QDBusMessage m = QDBusMessage::createMethodCall(kEngineService, kEnginePath, kEngineIface, method);
    m.setArguments(args);
    auto *w = new QDBusPendingCallWatcher(m_bus.asyncCall(m, 15000), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [method, done](QDBusPendingCallWatcher *call) {
        call->deleteLater();
        const QDBusMessage reply = call->reply();
        if (reply.type() == QDBusMessage::ErrorMessage
            && reply.errorName() != QLatin1String("org.freedesktop.DBus.Error.ServiceUnknown"))
            qWarning().noquote() << "services: face engine" << method << "failed:" << reply.errorName();
        if (done)
            done(reply);
    });
}

void FaceAuth::refreshInfo()
{
    if (m_backend != QLatin1String("engine"))
        return;
    callEngine(QStringLiteral("GetInfo"), {}, [this](const QDBusMessage &reply) {
        QVariantMap info;
        if (reply.type() == QDBusMessage::ReplyMessage && !reply.arguments().isEmpty())
            info = qdbus_cast<QVariantMap>(reply.arguments().constFirst());
        if (info == m_info)
            return;
        const bool wasAvailable = available();
        const bool wasEnrolled = enrolled();
        m_info = info;
        if (available() != wasAvailable)
            Q_EMIT availableChanged();
        Q_EMIT enrolledChanged();
        Q_UNUSED(wasEnrolled)
        Q_EMIT authStateChanged();
        refresh();
        updateProximityHold();
    });
}

void FaceAuth::onEngineScanState(const QDBusMessage &msg)
{
    const QVariantList a = msg.arguments();
    if (a.size() < 2 || (m_engineScanId && a[0].toUInt() != m_engineScanId))
        return;
    if (m_state != FaceScanning && m_state != FaceAwaitingBlink)
        return;
    if (a[1].toString() == QLatin1String("awaitingBlink"))
        setState(FaceAwaitingBlink);
}

void FaceAuth::onEngineScanResult(const QDBusMessage &msg)
{
    const QVariantList a = msg.arguments();
    if (a.size() < 2 || m_state == FaceIdle || (m_state != FaceScanning && m_state != FaceAwaitingBlink))
        return;
    const uint id = a[0].toUInt();
    if (m_engineScanId && id != m_engineScanId)
        return;
    if (!m_engineScanId)
        m_engineScanId = id; // the result overtook the Scan reply
    finish(a[1].toString());
}

void FaceAuth::onEnginePrepared(const QDBusMessage &msg)
{
    if (!msg.arguments().isEmpty() && !msg.arguments().constFirst().toBool())
        refreshInfo();
}

void FaceAuth::onEngineEnrolProgress(const QDBusMessage &msg)
{
    const QVariantList a = msg.arguments();
    if (a.size() < 5 || a[0].toUInt() != m_enrolSession || !m_enrolSession)
        return;
    double x = 0, y = 0, w = 0, h = 0;
    const QDBusArgument box = a[4].value<QDBusArgument>();
    box.beginStructure();
    box >> x >> y >> w >> h;
    box.endStructure();
    Q_EMIT enrolProgress(m_enrolSession, a[1].toUInt(), a[2].toByteArray(), a[3].toString(), QRectF(x, y, w, h));
}

void FaceAuth::onEngineEnrolPreview(const QDBusMessage &msg)
{
    const QVariantList a = msg.arguments();
    if (a.size() < 2 || a[0].toUInt() != m_enrolSession || !m_enrolSession)
        return;
    Q_EMIT enrolPreview(m_enrolSession, a[1].toByteArray());
}

void FaceAuth::onEngineEnrolFinished(const QDBusMessage &msg)
{
    const QVariantList a = msg.arguments();
    if (a.size() < 3 || a[0].toUInt() != m_enrolSession || !m_enrolSession)
        return;
    const uint s = m_enrolSession;
    m_enrolSession = 0;
    const bool ok = a[1].toBool();
    if (ok)
        requirePasscode(QStringLiteral("settings")); // rule 6: (re-)enrolled
    refreshInfo();
    Q_EMIT enrolFinished(s, ok, a[2].toString());
}

// ------------------------------------------------------------------ enrolment

void FaceAuth::enrolBegin(const QString &previewDest, bool alternate,
                          std::function<void(uint, const QString &)> done)
{
    if (!available() || m_backend == QLatin1String("unavailable")) {
        done(0, QStringLiteral("unavailable"));
        return;
    }
    if (m_enrolSession) {
        done(0, QStringLiteral("busy"));
        return;
    }
    if (alternate && !enrolled()) {
        done(0, QStringLiteral("notEnrolled"));
        return;
    }
    cancel();
    m_enrolAlternate = alternate;
    if (m_backend == QLatin1String("mock")) {
        m_enrolSession = m_nextMockSession++;
        m_mockEnrolScan = 1;
        m_mockEnrolTicks = 0;
        m_mockEnrolWaiting = false;
        m_mockEnrolTimer.start();
        done(m_enrolSession, QString());
        return;
    }
    const QString method = alternate ? QStringLiteral("EnrolBeginAlternate") : QStringLiteral("EnrolBegin");
    callEngine(method, {previewDest}, [this, done](const QDBusMessage &reply) {
        const uint id = reply.type() == QDBusMessage::ReplyMessage && !reply.arguments().isEmpty()
            ? reply.arguments().constFirst().toUInt() : 0;
        if (!id) {
            done(0, QStringLiteral("engine"));
            return;
        }
        m_enrolSession = id;
        done(id, QString());
    });
}

void FaceAuth::enrolNextScan(uint session)
{
    if (!session || session != m_enrolSession)
        return;
    if (m_backend == QLatin1String("mock")) {
        if (m_mockEnrolScan == 1 && m_mockEnrolWaiting) {
            m_mockEnrolScan = 2;
            m_mockEnrolTicks = 0;
            m_mockEnrolWaiting = false;
            m_mockEnrolTimer.start();
        }
        return;
    }
    callEngine(QStringLiteral("EnrolNextScan"), {session});
}

void FaceAuth::enrolCommit(uint session)
{
    if (!session || session != m_enrolSession)
        return;
    if (m_backend == QLatin1String("mock")) {
        m_mockEnrolTimer.stop();
        m_enrolSession = 0;
        const bool ok = m_mockEnrolScan == 2 && m_mockEnrolWaiting;
        if (ok) {
            requirePasscode(QStringLiteral("settings"));
            setMockEnrolled(true);
        }
        Q_EMIT enrolFinished(session, ok, ok ? QString() : QStringLiteral("incomplete"));
        return;
    }
    callEngine(QStringLiteral("EnrolCommit"), {session});
}

void FaceAuth::enrolCancel(uint session)
{
    if (!session || session != m_enrolSession)
        return;
    if (m_backend == QLatin1String("mock")) {
        m_mockEnrolTimer.stop();
        m_enrolSession = 0;
        Q_EMIT enrolFinished(session, false, QStringLiteral("cancelled"));
        return;
    }
    callEngine(QStringLiteral("EnrolCancel"), {session});
}

void FaceAuth::mockEnrolTick()
{
    if (!m_enrolSession || m_mockEnrolWaiting) {
        m_mockEnrolTimer.stop();
        return;
    }
    m_mockEnrolTicks = qMin(72, m_mockEnrolTicks + 4); // a full ring in about 2 s
    QByteArray ticks(72, '\0');
    for (int i = 0; i < m_mockEnrolTicks; ++i)
        ticks[i] = 1;
    const QRectF box(0.3, 0.25, 0.4, 0.5);
    Q_EMIT enrolPreview(m_enrolSession, mockPreview());
    if (m_mockEnrolTicks >= 72) {
        m_mockEnrolWaiting = true;
        m_mockEnrolTimer.stop();
        Q_EMIT enrolProgress(m_enrolSession, uint(m_mockEnrolScan), ticks, QStringLiteral("scanComplete"), box);
    } else {
        Q_EMIT enrolProgress(m_enrolSession, uint(m_mockEnrolScan), ticks, QStringLiteral("ok"), box);
    }
}

QByteArray FaceAuth::mockPreview() const
{
    // A generated gradient, never a camera image (10.1).
    QImage img(240, 240, QImage::Format_RGB888);
    QPainter p(&img);
    QLinearGradient g(0, 0, 240, 240);
    g.setColorAt(0, QColor::fromHsv((m_mockEnrolTicks * 5) % 360, 90, 200));
    g.setColorAt(1, QColor::fromHsv((m_mockEnrolTicks * 5 + 120) % 360, 90, 90));
    p.fillRect(img.rect(), g);
    p.end();
    QByteArray out;
    QBuffer buf(&out);
    buf.open(QIODevice::WriteOnly);
    QImageWriter w(&buf, "jpeg");
    w.setQuality(70);
    w.write(img);
    return out;
}

void FaceAuth::resetFace()
{
    cancel();
    if (m_enrolSession)
        enrolCancel(m_enrolSession);
    if (m_backend == QLatin1String("mock"))
        setMockEnrolled(false);
    else if (m_backend == QLatin1String("engine"))
        callEngine(QStringLiteral("DeleteTemplates"), {}, [this](const QDBusMessage &) { refreshInfo(); });
    setOption(QStringLiteral("enabled"), false);
    Q_EMIT authStateChanged();
    refresh();
}
