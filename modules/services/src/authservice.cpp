// SPDX-License-Identifier: GPL-3.0-or-later
#include "authservice.h"

#include "authstate.h"
#include "faceauth.h"
#include "passcodeauth.h"
#include "registry.h"
#include "session.h"
#include "shellstate.h"

#include <QDBusArgument>
#include <QDBusConnectionInterface>
#include <QDBusServiceWatcher>
#include <QPointer>
#include <QQmlEngine>
#include <QRandomGenerator>

namespace {
const QString kService = QStringLiteral("org.tessera.Auth1");
const QString kPath = QStringLiteral("/org/tessera/Auth1");
const QString kIface = QStringLiteral("org.tessera.Auth1");
const QString kErrLocked = QStringLiteral("org.tessera.Auth1.Error.Locked");
const QString kErrToken = QStringLiteral("org.tessera.Auth1.Error.NotAuthorized");
const QString kErrNotAllowed = QStringLiteral("org.tessera.Auth1.Error.NotAllowed");
const QString kErrUnavailable = QStringLiteral("org.tessera.Auth1.Error.Unavailable");
const QString kErrBusy = QStringLiteral("org.tessera.Auth1.Error.Busy");

QVariant boxArg(const QRectF &r)
{
    QDBusArgument a;
    a.beginStructure();
    a << r.x() << r.y() << r.width() << r.height();
    a.endStructure();
    return QVariant::fromValue(a);
}
} // namespace

AuthService::AuthService(QObject *parent)
    : QObject(parent)
{
    m_stateTimer.setSingleShot(true);
    m_stateTimer.setInterval(0);
    connect(&m_stateTimer, &QTimer::timeout, this, [this] {
        if (onBus())
            sendTo(QString(), QStringLiteral("StateChanged"), {state()});
    });
    connect(ShellState::instance(), &ShellState::lockedChanged, this, [this] {
        if (ShellState::instance()->property("locked").toBool()) {
            revokeAll(); // tokens never survive a lock
            if (m_enrolSession)
                FaceAuth::instance()->enrolCancel(m_enrolSession);
        }
    });
    auto *face = FaceAuth::instance();
    connect(face, &FaceAuth::authStateChanged, this, &AuthService::scheduleStateChanged);
    connect(face, &FaceAuth::enrolProgress, this, &AuthService::onEnrolProgress);
    connect(face, &FaceAuth::enrolPreview, this, &AuthService::onEnrolPreview);
    connect(face, &FaceAuth::enrolFinished, this, &AuthService::onEnrolFinished);
    connect(PasscodeAuth::instance(), &PasscodeAuth::stateChanged, this, &AuthService::scheduleStateChanged);
    Registry::instance()->registerObject(QStringLiteral("AuthService"), this);
}

AuthService *AuthService::instance()
{
    static AuthService *s = new AuthService(nullptr);
    return s;
}

AuthService *AuthService::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QQmlEngine::setObjectOwnership(s, QQmlEngine::CppOwnership);
    return s;
}

bool AuthService::start()
{
    if (onBus())
        return true;
    auto *session = Session::instance();
    if (session->mock() || !session->compositor())
        return false;
    if (!registerOn(QDBusConnection::sessionBus()))
        return false;
    FaceAuth::instance()->setBus(m_bus); // the engine only answers the Auth1 owner
    FaceAuth::instance()->refreshInfo();
    return true;
}

bool AuthService::registerOn(QDBusConnection bus, bool claimName)
{
    unregister();
    if (!bus.isConnected())
        return false;
    if (!bus.registerObject(kPath, this, QDBusConnection::ExportAllSlots)) {
        qWarning("services: could not export %s", qPrintable(kPath));
        return false;
    }
    if (claimName) {
        if (!bus.registerService(kService)) {
            qWarning("services: %s is owned by another process", qPrintable(kService));
            bus.unregisterObject(kPath);
            return false;
        }
        m_ownsName = true;
    }
    m_bus = bus;
    m_watcher = new QDBusServiceWatcher(QString(), m_bus, QDBusServiceWatcher::WatchForUnregistration, this);
    connect(m_watcher, &QDBusServiceWatcher::serviceUnregistered, this, &AuthService::ownerLeft);
    Q_EMIT onBusChanged();
    return true;
}

void AuthService::unregister()
{
    if (!m_bus.isConnected())
        return;
    m_bus.unregisterObject(kPath);
    if (m_ownsName)
        m_bus.unregisterService(kService);
    m_ownsName = false;
    delete m_watcher;
    m_watcher = nullptr;
    m_bus = QDBusConnection(QString());
    revokeAll();
    Q_EMIT onBusChanged();
}

// ------------------------------------------------------------------ helpers

QString AuthService::caller() const
{
    return calledFromDBus() ? message().service() : QString();
}

void AuthService::fail(const QString &name, const QString &text)
{
    if (calledFromDBus())
        sendErrorReply(name, text);
    else
        qWarning().noquote() << "services: Auth1:" << text;
}

bool AuthService::refuseWhileLocked()
{
    if (!ShellState::instance()->property("locked").toBool())
        return false;
    fail(kErrLocked, QStringLiteral("the phone is locked"));
    return true;
}

QString AuthService::issueToken(const QString &owner)
{
    quint32 words[4];
    QRandomGenerator::system()->fillRange(words);
    QString t;
    for (quint32 w : words)
        t += QStringLiteral("%1").arg(w, 8, 16, QLatin1Char('0'));
    m_tokens.insert(t, {owner, AuthClock::nowMs() + kTokenLifetimeMs});
    watchOwner(owner);
    return t;
}

bool AuthService::tokenValid(const QString &token, const QString &owner) const
{
    const auto it = m_tokens.constFind(token);
    if (it == m_tokens.constEnd() || token.isEmpty())
        return false;
    return it->owner == owner && AuthClock::nowMs() < it->expiresMs;
}

bool AuthService::requireToken(const QString &token)
{
    // Expired tokens are dropped on the way.
    const qint64 now = AuthClock::nowMs();
    for (auto it = m_tokens.begin(); it != m_tokens.end();)
        it = now >= it->expiresMs ? m_tokens.erase(it) : std::next(it);
    if (tokenValid(token, caller()))
        return true;
    fail(kErrToken, QStringLiteral("a valid token from VerifyPasscode is required"));
    return false;
}

void AuthService::revokeAll()
{
    m_tokens.clear();
}

void AuthService::watchOwner(const QString &owner)
{
    if (m_watcher && !owner.isEmpty() && !m_watcher->watchedServices().contains(owner))
        m_watcher->addWatchedService(owner);
}

void AuthService::ownerLeft(const QString &owner)
{
    for (auto it = m_tokens.begin(); it != m_tokens.end();)
        it = it->owner == owner ? m_tokens.erase(it) : std::next(it);
    if (m_enrolSession && owner == m_enrolOwner)
        FaceAuth::instance()->enrolCancel(m_enrolSession);
    if (m_watcher)
        m_watcher->removeWatchedService(owner);
}

void AuthService::sendTo(const QString &dest, const QString &name, const QVariantList &args)
{
    if (!onBus())
        return;
    QDBusMessage m = dest.isEmpty() ? QDBusMessage::createSignal(kPath, kIface, name)
                                    : QDBusMessage::createTargetedSignal(dest, kPath, kIface, name);
    m.setArguments(args);
    m_bus.send(m);
}

void AuthService::scheduleStateChanged()
{
    m_stateTimer.start();
}

QVariantMap AuthService::state() const
{
    auto *p = PasscodeAuth::instance();
    auto *f = FaceAuth::instance();
    const bool custom = p->kind() == QLatin1String("custom");
    return {{QStringLiteral("passcodeEnabled"), p->passcodeSet()},
            {QStringLiteral("passcodeKind"), p->kind()},
            {QStringLiteral("passcodeLength"), custom ? 0 : p->digits()},
            {QStringLiteral("formatKnown"), p->formatKnown()},
            {QStringLiteral("backend"), p->backend()},
            {QStringLiteral("legacyRecord"), p->legacyRecord()},
            {QStringLiteral("failedAttempts"), p->failedAttempts()},
            {QStringLiteral("retryAfter"), p->lockoutRemaining()},
            {QStringLiteral("faceAvailable"), f->available()},
            {QStringLiteral("faceEnrolled"), f->enrolled()},
            {QStringLiteral("faceEnabled"), f->enabled()},
            {QStringLiteral("requireBlink"), f->requireBlink()},
            {QStringLiteral("openOnMatch"), f->openOnMatch()},
            {QStringLiteral("faceNeedsReenrol"), f->needsReenrol()}};
}

// ------------------------------------------------------------------ Auth1

QVariantMap AuthService::GetState()
{
    if (refuseWhileLocked())
        return {};
    return state();
}

void AuthService::VerifyPasscode(const QString &code)
{
    if (refuseWhileLocked() || !calledFromDBus())
        return;
    setDelayedReply(true);
    const QDBusMessage call = message();
    QDBusConnection conn = connection();
    const QString owner = caller();
    QPointer<AuthService> self(this);
    // While a delay runs PasscodeAuth answers ok=false without asking PAM (4.6).
    PasscodeAuth::instance()->verifyWith(code, [self, call, conn, owner](bool ok, bool) mutable {
        QString t;
        if (ok && self)
            t = self->issueToken(owner);
        conn.send(call.createReply({ok, t, PasscodeAuth::instance()->lockoutRemaining()}));
    });
}

void AuthService::ChangePasscode(const QString &oldCode, const QString &newCode, const QString &kind)
{
    if (refuseWhileLocked() || !calledFromDBus())
        return;
    setDelayedReply(true);
    const QDBusMessage call = message();
    QDBusConnection conn = connection();
    PasscodeAuth::instance()->changeCodeWith(oldCode, newCode, kind, [call, conn](bool ok, const QString &err) mutable {
        if (ok)
            FaceAuth::instance()->requirePasscode(QStringLiteral("settings")); // rule 6: passcode changed
        conn.send(call.createReply({ok, err}));
    });
}

void AuthService::SetPasscodeEnabled(const QString &token, bool on)
{
    if (refuseWhileLocked() || !requireToken(token))
        return;
    PasscodeAuth::instance()->setPasscodeSet(on);
    if (!on)
        FaceAuth::instance()->resetFace(); // face needs a passcode: off and templates deleted
    scheduleStateChanged();
}

void AuthService::SetFaceOptions(const QString &token, const QVariantMap &opts)
{
    if (refuseWhileLocked())
        return;
    // Only raising protection needs no token: enabled -> false, requireBlink -> true.
    bool needToken = false;
    for (auto it = opts.constBegin(); it != opts.constEnd(); ++it) {
        const bool v = it.value().toBool();
        if (it.key() == QLatin1String("enabled"))
            needToken = needToken || v;
        else if (it.key() == QLatin1String("requireBlink"))
            needToken = needToken || !v;
        else if (it.key() == QLatin1String("openOnMatch"))
            needToken = true;
        else {
            fail(kErrNotAllowed, QStringLiteral("unknown option %1").arg(it.key()));
            return;
        }
    }
    if (needToken && !requireToken(token))
        return;
    auto *f = FaceAuth::instance();
    if (opts.value(QStringLiteral("enabled")).toBool()
        && (!f->enrolled() || !PasscodeAuth::instance()->passcodeSet())) {
        fail(kErrNotAllowed, QStringLiteral("face unlock needs a passcode and an enrolled face"));
        return;
    }
    if (opts.contains(QStringLiteral("enabled")))
        f->setEnabled(opts.value(QStringLiteral("enabled")).toBool());
    if (opts.contains(QStringLiteral("requireBlink")))
        f->setRequireBlink(opts.value(QStringLiteral("requireBlink")).toBool());
    if (opts.contains(QStringLiteral("openOnMatch")))
        f->setOpenOnMatch(opts.value(QStringLiteral("openOnMatch")).toBool());
    scheduleStateChanged();
}

void AuthService::ResetFace(const QString &token)
{
    if (refuseWhileLocked() || !requireToken(token))
        return;
    FaceAuth::instance()->resetFace();
    scheduleStateChanged();
}

uint AuthService::EnrolBegin(const QString &token)
{
    return beginEnrol(token, false);
}

uint AuthService::EnrolBeginAlternate(const QString &token)
{
    return beginEnrol(token, true);
}

uint AuthService::beginEnrol(const QString &token, bool alternate)
{
    if (refuseWhileLocked() || !requireToken(token))
        return 0;
    if (m_enrolSession) {
        fail(kErrBusy, QStringLiteral("an enrolment is running"));
        return 0;
    }
    const QString owner = caller();
    // The engine sends previews to the shell (this connection); they are relayed to the owner.
    const QString previewDest = onBus() ? m_bus.baseService() : QString();
    const bool dbus = calledFromDBus();
    QDBusMessage call;
    QDBusConnection conn = QDBusConnection(QString());
    if (dbus) {
        setDelayedReply(true);
        call = message();
        conn = connection();
    }
    auto immediate = std::make_shared<uint>(0);
    QPointer<AuthService> self(this);
    FaceAuth::instance()->enrolBegin(previewDest, alternate, [immediate, self, call, conn, owner, dbus](
                                                                 uint session, const QString &err) mutable {
        if (self && session) {
            self->m_enrolSession = session;
            self->m_enrolOwner = owner;
            self->watchOwner(owner);
        }
        if (!dbus) {
            *immediate = session;
            return;
        }
        if (session) {
            conn.send(call.createReply(QVariantList{session}));
        } else {
            const QString name = err == QLatin1String("busy") ? kErrBusy
                : err == QLatin1String("notEnrolled")          ? kErrNotAllowed
                                                               : kErrUnavailable;
            conn.send(call.createErrorReply(name, QStringLiteral("face enrolment unavailable: %1").arg(err)));
        }
    });
    return *immediate; // in-process callers on the mock get the id at once; D-Bus gets the delayed reply
}

bool AuthService::ownsSession(uint session)
{
    if (refuseWhileLocked())
        return false;
    if (session && session == m_enrolSession && caller() == m_enrolOwner)
        return true;
    fail(kErrToken, QStringLiteral("not your enrolment session"));
    return false;
}

void AuthService::EnrolNextScan(uint session)
{
    if (ownsSession(session))
        FaceAuth::instance()->enrolNextScan(session);
}

void AuthService::EnrolCancel(uint session)
{
    if (ownsSession(session))
        FaceAuth::instance()->enrolCancel(session);
}

void AuthService::EnrolCommit(uint session)
{
    if (ownsSession(session))
        FaceAuth::instance()->enrolCommit(session);
}

void AuthService::onEnrolProgress(uint session, uint scan, const QByteArray &ticks, const QString &guidance,
                                  const QRectF &box)
{
    if (session && session == m_enrolSession && !m_enrolOwner.isEmpty())
        sendTo(m_enrolOwner, QStringLiteral("EnrolProgress"), {session, scan, ticks, guidance, boxArg(box)});
}

void AuthService::onEnrolPreview(uint session, const QByteArray &jpeg)
{
    if (session && session == m_enrolSession && !m_enrolOwner.isEmpty())
        sendTo(m_enrolOwner, QStringLiteral("EnrolPreview"), {session, jpeg});
}

void AuthService::onEnrolFinished(uint session, bool ok, const QString &reason)
{
    if (!session || session != m_enrolSession)
        return;
    if (!m_enrolOwner.isEmpty())
        sendTo(m_enrolOwner, QStringLiteral("EnrolFinished"), {session, ok, reason});
    m_enrolSession = 0;
    m_enrolOwner.clear();
    scheduleStateChanged();
}
