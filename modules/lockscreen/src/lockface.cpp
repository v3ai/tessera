// SPDX-License-Identifier: GPL-3.0-or-later
#include "lockface.h"

#include "dynamicobject.h"
#include "lockauth.h"
#include "registry.h"
#include "session.h"
#include "shellstate.h"

#include <QJSEngine>
#include <QMetaEnum>

namespace {
bool shellFlag(const char *name)
{
    return ShellState::instance()->property(name).toBool();
}
} // namespace

// ================================================================ FaceAuthFake

FaceAuthFake::FaceAuthFake(QObject *parent)
    : QObject(parent)
{
    m_backend = Session::instance()->mock() ? QStringLiteral("mock") : QStringLiteral("unavailable");
    resetForTesting();
    m_timer.setSingleShot(true);
    connect(&m_timer, &QTimer::timeout, this, &FaceAuthFake::resolve);

    auto *state = ShellState::instance();
    // Scan triggers and cancels of spec 3.5.
    connect(state, &ShellState::screenOnChanged, this, [this] {
        if (shellFlag("screenOn")) {
            if (shellFlag("locked"))
                scan(QStringLiteral("wake"));
        } else {
            cancel();
            setState(FaceIdle); // matched ends when the screen turns off
        }
    });
    connect(state, &ShellState::lockedChanged, this, [this] {
        if (!shellFlag("locked")) {
            cancel();
            setState(FaceIdle);
        }
        Q_EMIT changed();
    });
    connect(state, &ShellState::powerMenuOpenChanged, this, [this] {
        if (shellFlag("powerMenuOpen"))
            requirePasscode(QStringLiteral("lockdown"));
    });
    auto *auth = LockAuth::instance();
    connect(auth, &LockAuth::lockoutChanged, this, &FaceAuthFake::changed);
    connect(auth, &LockAuth::passcodeSetChanged, this, &FaceAuthFake::changed);
}

void FaceAuthFake::resetForTesting()
{
    m_timer.stop();
    const bool on = m_backend == QLatin1String("mock") && qEnvironmentVariableIntValue("TESSERA_MOCK_FACE") != 0;
    m_enabled = on;
    m_mockEnrolled = on;
    m_mockAvailable = true;
    m_requireBlink = false;
    m_openOnMatch = false;
    m_mockResult = QStringLiteral("match");
    m_mockLatencyMs = 600;
    m_mockState.clear();
    m_mockRequireReason.clear();
    m_forced.clear();
    m_lastReason.clear();
    m_scanCount = 0;
    m_failed = 0;
    m_state = FaceIdle;
    Q_EMIT changed();
}

bool FaceAuthFake::available() const
{
    return m_backend == QLatin1String("mock") && m_mockAvailable;
}

QString FaceAuthFake::requireReason() const
{
    if (!m_mockRequireReason.isEmpty())
        return m_mockRequireReason;
    if (!m_forced.isEmpty())
        return m_forced;
    if (m_failed >= 5)
        return QStringLiteral("faceFailures");
    if (LockAuth::instance()->lockedOut())
        return QStringLiteral("lockout");
    return QString();
}

bool FaceAuthFake::allowed() const
{
    return available() && m_enabled && enrolled() && LockAuth::instance()->passcodeSet() && !passcodeRequired();
}

FaceAuthFake::State FaceAuthFake::state() const
{
    if (!m_mockState.isEmpty()) {
        bool ok = false;
        const int v = QMetaEnum::fromType<State>().keyToValue(m_mockState.toLatin1().constData(), &ok);
        if (ok)
            return State(v);
    }
    return m_state;
}

bool FaceAuthFake::matched() const
{
    return state() == FaceMatched && shellFlag("locked");
}

void FaceAuthFake::setState(State s)
{
    if (m_state == s)
        return;
    m_state = s;
    Q_EMIT changed();
}

void FaceAuthFake::scan(const QString &reason)
{
    if (!allowed() || !shellFlag("locked") || !shellFlag("screenOn") || m_state == FaceMatched)
        return;
    if (m_state == FaceScanning || m_state == FaceAwaitingBlink)
        return;
    m_lastReason = reason;
    ++m_scanCount;
    setState(FaceScanning);
    Q_EMIT changed();
    if (m_mockResult != QLatin1String("hang"))
        m_timer.start(qMax(0, m_mockLatencyMs));
}

void FaceAuthFake::resolve()
{
    const QString r = m_mockResult;
    if (r == QLatin1String("match")) {
        if (m_requireBlink && m_state == FaceScanning) {
            setState(FaceAwaitingBlink);
            m_timer.start(qMax(0, m_mockLatencyMs));
            return;
        }
        finish(FaceMatched, QStringLiteral("matched"));
    } else if (r == QLatin1String("nomatch")) {
        ++m_failed;
        finish(FaceFailed, QStringLiteral("failed"));
    } else if (r == QLatin1String("noface")) {
        finish(FaceNoFace, QStringLiteral("noFace"));
    } else if (r == QLatin1String("dark")) {
        finish(FaceTooDark, QStringLiteral("tooDark"));
    } else if (r == QLatin1String("busy")) {
        finish(FaceCameraBusy, QStringLiteral("cameraBusy"));
    } else {
        finish(FaceError, QStringLiteral("cameraError"));
    }
}

void FaceAuthFake::finish(State s, const QString &result)
{
    setState(s);
    Q_EMIT changed();
    Q_EMIT scanFinished(result);
}

void FaceAuthFake::cancel()
{
    m_timer.stop();
    if (m_state == FaceScanning || m_state == FaceAwaitingBlink) {
        setState(FaceIdle);
        Q_EMIT scanFinished(QStringLiteral("cancelled"));
    }
}

void FaceAuthFake::notePasscodeUnlock()
{
    m_failed = 0;
    m_forced.clear();
    cancel();
    setState(FaceIdle);
    Q_EMIT changed();
}

void FaceAuthFake::noteUnlock(const QString &method)
{
    m_failed = 0;
    if (method == QLatin1String("passcode"))
        m_forced.clear();
    cancel();
    setState(FaceIdle);
    Q_EMIT changed();
}

void FaceAuthFake::requirePasscode(const QString &reason)
{
    m_forced = reason.isEmpty() ? QStringLiteral("lockdown") : reason;
    cancel();
    Q_EMIT changed();
}

// ================================================================ LockFace

LockFace *LockFace::instance()
{
    static LockFace *s = new LockFace;
    return s;
}

LockFace *LockFace::create(QQmlEngine *engine, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    if (!s->external()) {
        if (QObject *fa = lockdyn::findSingleton(engine, "Tessera.Services", "FaceAuth"))
            s->setSource(fa);
    }
    return s;
}

LockFace::LockFace(QObject *parent)
    : QObject(parent)
    , m_fake(new FaceAuthFake(this))
{
    setSource(m_fake);
}

void LockFace::setSource(QObject *source)
{
    if (!source)
        source = m_fake;
    if (m_source == source)
        return;
    for (const auto &c : std::as_const(m_conns))
        disconnect(c);
    m_conns.clear();
    if (m_source && m_source != m_fake)
        m_fake->cancel();
    m_source = source;
    m_conns = lockdyn::followNotifies(source, this, "onSourceChanged()");
    m_conns.append(lockdyn::connectByName(source, "scanFinished(QString)", this, "onScanFinished(QString)"));
    if (source != m_fake)
        m_conns.append(connect(source, &QObject::destroyed, this, [this] { setSource(nullptr); }));
    // tessera-shot --set '{"FaceAuth": ...}' and other modules (power) find it here.
    auto *reg = Registry::instance();
    QObject *registered = reg->object(QStringLiteral("FaceAuth"));
    if (!registered || registered == m_fake)
        reg->registerObject(QStringLiteral("FaceAuth"), source);
    Q_EMIT sourceChanged();
    Q_EMIT changed();
}

void LockFace::onSourceChanged()
{
    // Count scan starts here so tests see them for both sources (the fake records "lastReason",
    // services' FaceAuth "scanReason").
    const bool now = scanning();
    if (now && !m_wasScanning) {
        ++m_scanCount;
        const QVariant r = lockdyn::read(m_source, "scanReason", QVariant());
        m_lastReason = r.isValid() ? r.toString() : lockdyn::read(m_source, "lastReason", QString()).toString();
    }
    m_wasScanning = now;
    Q_EMIT changed();
}
void LockFace::onScanFinished(const QString &result) { Q_EMIT scanFinished(result); }

#define LF_READ(name, type, conv, def) \
    type LockFace::name() const { return lockdyn::read(m_source, #name, def).conv(); }
#define LF_WRITE(setter, name, type) \
    void LockFace::setter(type v) { lockdyn::write(m_source, #name, v); }

LF_READ(backend, QString, toString, QStringLiteral("unavailable"))
LF_READ(available, bool, toBool, false)
LF_READ(enrolled, bool, toBool, false)
LF_READ(enabled, bool, toBool, false)
LF_READ(passcodeRequired, bool, toBool, false)
LF_READ(requireReason, QString, toString, QString())
LF_READ(allowed, bool, toBool, false)
LF_READ(state, QString, toString, QStringLiteral("FaceIdle"))
LF_READ(scanning, bool, toBool, false)
LF_READ(matched, bool, toBool, false)
LF_READ(failedAttempts, int, toInt, 0)
LF_READ(requireBlink, bool, toBool, false)
LF_READ(openOnMatch, bool, toBool, false)
LF_READ(mockEnrolled, bool, toBool, false)
LF_READ(mockAvailable, bool, toBool, false)
LF_READ(mockResult, QString, toString, QString())
LF_READ(mockLatencyMs, int, toInt, 0)
LF_READ(mockState, QString, toString, QString())
LF_READ(mockRequireReason, QString, toString, QString())

LF_WRITE(setEnabled, enabled, bool)
LF_WRITE(setRequireBlink, requireBlink, bool)
LF_WRITE(setOpenOnMatch, openOnMatch, bool)
LF_WRITE(setMockEnrolled, mockEnrolled, bool)
LF_WRITE(setMockAvailable, mockAvailable, bool)
LF_WRITE(setMockResult, mockResult, const QString &)
LF_WRITE(setMockLatencyMs, mockLatencyMs, int)
LF_WRITE(setMockState, mockState, const QString &)
LF_WRITE(setMockRequireReason, mockRequireReason, const QString &)

#undef LF_READ
#undef LF_WRITE

void LockFace::scan(const QString &reason) { lockdyn::call(m_source, "scan", reason); }
void LockFace::cancel() { lockdyn::call(m_source, "cancel"); }
void LockFace::notePasscodeUnlock() { lockdyn::call(m_source, "notePasscodeUnlock"); }
void LockFace::noteUnlock(const QString &method) { lockdyn::call(m_source, "noteUnlock", method); }
void LockFace::requirePasscode(const QString &reason) { lockdyn::call(m_source, "requirePasscode", reason); }

void LockFace::resetForTesting()
{
    if (m_source == m_fake)
        m_fake->resetForTesting();
    else
        lockdyn::call(m_source, "resetForTesting");
    m_wasScanning = scanning();
    m_lastReason.clear();
    m_scanCount = 0;
    Q_EMIT changed();
}
