// SPDX-License-Identifier: GPL-3.0-or-later
#include "authclient.h"

#include "common.h"
#include "passcodestore.h"

#include <QBuffer>
#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusServiceWatcher>
#include <QJSEngine>
#include <QLoggingCategory>
#include <QPainter>
#include <QPointer>
#include <QQmlEngine>
#include <QQuickImageProvider>
#include <QRadialGradient>
#include <QRandomGenerator>
#include <QRegularExpression>
#include <cmath>

using namespace settingsapp;

Q_LOGGING_CATEGORY(lcAuth, "tessera.settings.auth")

namespace {

constexpr int kTicks = 72;
constexpr qint64 kTokenMs = 290 * 1000;      // Auth1 tokens live 300 s; stop using one a little earlier

int lockoutSecondsFor(int failures)
{
    if (failures < 5)
        return 0;
    if (failures == 5)
        return 60;
    if (failures == 6)
        return 300;
    if (failures <= 8)
        return 900;
    return 3600;
}

QString randomToken()
{
    QByteArray b(16, 0);
    for (char &c : b)
        c = char(QRandomGenerator::system()->bounded(256));
    return QString::fromLatin1(b.toHex());
}

// ---------------------------------------------------------------- mock (spec 10.1)

class MockAuth : public AuthBackend
{
public:
    MockAuth()
    {
        m_clock.start();
        m_tick.setInterval(50);
        connect(&m_tick, &QTimer::timeout, this, [this] { step(); });
        reset({});
    }
    bool available() const override { return true; }
    QVariantMap state() const override
    {
        QVariantMap s = m_s;
        s.insert(QStringLiteral("failedAttempts"), m_failed);
        s.insert(QStringLiteral("retryAfter"), retry());
        s.insert(QStringLiteral("backend"), QStringLiteral("mock"));
        return s;
    }
    void verifyPasscode(const QString &code) override
    {
        QTimer::singleShot(120, this, [this, code] {
            if (retry() > 0) {
                Q_EMIT verified(false, QString(), retry());
                return;
            }
            if (code == m_code) {
                m_failed = 0;
                m_token = randomToken();
                Q_EMIT stateChanged();
                Q_EMIT verified(true, m_token, 0);
                return;
            }
            fail();
            Q_EMIT verified(false, QString(), retry());
        });
    }
    void changePasscode(const QString &oldCode, const QString &newCode, const QString &kind) override
    {
        QTimer::singleShot(250, this, [this, oldCode, newCode, kind] {
            if (retry() > 0) {
                Q_EMIT changeFinished(false, QStringLiteral("delayed"));
                return;
            }
            if (oldCode != m_code) {
                fail();
                Q_EMIT changeFinished(false, QStringLiteral("wrongOld"));
                return;
            }
            if (!AuthClient::validNewCode(newCode, kind)) {
                Q_EMIT changeFinished(false, QStringLiteral("invalidNew"));
                return;
            }
            if (newCode == m_rejected) {
                Q_EMIT changeFinished(false, QStringLiteral("rejected"));
                return;
            }
            m_code = newCode;
            m_failed = 0;
            m_s[QStringLiteral("passcodeKind")] = kind;
            m_s[QStringLiteral("passcodeLength")] = kind == QLatin1String("digits") ? int(newCode.size()) : 0;
            m_s[QStringLiteral("formatKnown")] = true;
            m_s[QStringLiteral("legacyRecord")] = false;
            Q_EMIT stateChanged();
            Q_EMIT changeFinished(true, QString());
        });
    }
    void setPasscodeEnabled(const QString &token, bool on) override
    {
        QTimer::singleShot(60, this, [this, token, on] {
            if (!tokenOk(token)) {
                Q_EMIT done(QStringLiteral("passcodeEnabled"), false, QStringLiteral("token"));
                return;
            }
            m_s[QStringLiteral("passcodeEnabled")] = on;
            if (!on) {                       // face unlock needs a passcode: off, templates gone
                m_s[QStringLiteral("faceEnabled")] = false;
                m_s[QStringLiteral("faceEnrolled")] = false;
            }
            Q_EMIT stateChanged();
            Q_EMIT done(QStringLiteral("passcodeEnabled"), true, QString());
        });
    }
    void setFaceOptions(const QString &token, const QVariantMap &opts) override
    {
        QTimer::singleShot(60, this, [this, token, opts] {
            for (auto it = opts.cbegin(); it != opts.cend(); ++it) {
                const bool on = it.value().toBool();
                const bool free = (it.key() == QLatin1String("enabled") && !on) || (it.key() == QLatin1String("requireBlink") && on);
                if (!free && !tokenOk(token)) {
                    Q_EMIT done(QStringLiteral("faceOptions"), false, QStringLiteral("token"));
                    return;
                }
                if (it.key() == QLatin1String("enabled") && on
                    && !(m_s.value(QStringLiteral("faceEnrolled")).toBool() && m_s.value(QStringLiteral("passcodeEnabled")).toBool())) {
                    Q_EMIT done(QStringLiteral("faceOptions"), false, QStringLiteral("notEnrolled"));
                    return;
                }
            }
            for (auto it = opts.cbegin(); it != opts.cend(); ++it)
                m_s[it.key() == QLatin1String("enabled") ? QStringLiteral("faceEnabled") : it.key()] = it.value().toBool();
            Q_EMIT stateChanged();
            Q_EMIT done(QStringLiteral("faceOptions"), true, QString());
        });
    }
    void resetFace(const QString &token) override
    {
        QTimer::singleShot(60, this, [this, token] {
            if (!tokenOk(token)) {
                Q_EMIT done(QStringLiteral("resetFace"), false, QStringLiteral("token"));
                return;
            }
            m_s[QStringLiteral("faceEnrolled")] = false;
            m_s[QStringLiteral("faceEnabled")] = false;
            m_s[QStringLiteral("faceNeedsReenrol")] = false;
            Q_EMIT stateChanged();
            Q_EMIT done(QStringLiteral("resetFace"), true, QString());
        });
    }
    void enrolBegin(const QString &token) override
    {
        QTimer::singleShot(80, this, [this, token] {
            if (!tokenOk(token) || !m_s.value(QStringLiteral("passcodeEnabled")).toBool()) {
                Q_EMIT enrolFinished(0, false, QStringLiteral("token"));
                return;
            }
            if (m_enrolFail == QLatin1String("cameraBusy") || m_enrolFail == QLatin1String("cameraError")) {
                Q_EMIT enrolFinished(0, false, m_enrolFail);
                return;
            }
            m_session = ++m_sessions;
            Q_EMIT enrolStarted(m_session);
            startScan(1);
        });
    }
    void enrolNextScan(uint session) override
    {
        if (session == m_session && m_scan == 1)
            startScan(2);
    }
    void enrolCancel(uint session) override
    {
        if (session != m_session)
            return;
        m_tick.stop();
        m_session = 0;
    }
    void enrolCommit(uint session) override
    {
        if (session != m_session)
            return;
        QTimer::singleShot(150, this, [this, session] {
            m_s[QStringLiteral("faceEnrolled")] = true;
            m_s[QStringLiteral("faceEnabled")] = true;
            m_s[QStringLiteral("faceNeedsReenrol")] = false;
            m_session = 0;
            Q_EMIT stateChanged();
            Q_EMIT enrolFinished(session, true, QString());
        });
    }
    void reset(const QVariantMap &over) override
    {
        m_tick.stop();
        m_session = 0;
        m_code = QStringLiteral("123456");
        m_failed = 0;
        m_lockEnd = 0;
        m_token.clear();
        m_enrolFail.clear();
        m_rejected = QStringLiteral("000000");
        const bool face = qEnvironmentVariable("TESSERA_MOCK_FACE") == QLatin1String("1");
        m_s = QVariantMap{
            {QStringLiteral("passcodeEnabled"), face || qEnvironmentVariable("TESSERA_MOCK_PASSCODE") == QLatin1String("1")},
            {QStringLiteral("passcodeKind"), QStringLiteral("digits")},
            {QStringLiteral("passcodeLength"), 6},
            {QStringLiteral("formatKnown"), true},
            // Screenshots of the "Update Passcode" banner (4.8).
            {QStringLiteral("legacyRecord"), qEnvironmentVariable("TESSERA_MOCK_LEGACY_PASSCODE") == QLatin1String("1")},
            {QStringLiteral("faceAvailable"), true},
            {QStringLiteral("faceEnrolled"), face},
            {QStringLiteral("faceEnabled"), face},
            {QStringLiteral("requireBlink"), false},
            {QStringLiteral("openOnMatch"), false},
            {QStringLiteral("faceNeedsReenrol"), false},
        };
        for (auto it = over.cbegin(); it != over.cend(); ++it) {
            if (it.key() == QLatin1String("code"))
                m_code = it.value().toString();
            else if (it.key() == QLatin1String("enrolFail"))
                m_enrolFail = it.value().toString();
            else if (it.key() == QLatin1String("failedAttempts")) {
                m_failed = it.value().toInt();
                const int s = lockoutSecondsFor(m_failed);
                m_lockEnd = s > 0 ? m_clock.elapsed() + s * 1000 : 0;
            } else
                m_s[it.key()] = it.value();
        }
        Q_EMIT stateChanged();
    }

private:
    int retry() const
    {
        const qint64 ms = m_lockEnd - m_clock.elapsed();
        return ms > 0 ? int((ms + 999) / 1000) : 0;
    }
    void fail()
    {
        ++m_failed;
        const int s = lockoutSecondsFor(m_failed);
        m_lockEnd = s > 0 ? m_clock.elapsed() + s * 1000 : 0;
        Q_EMIT stateChanged();
    }
    bool tokenOk(const QString &t) const { return !t.isEmpty() && t == m_token; }
    void startScan(int scan)
    {
        m_scan = scan;
        m_steps = 0;
        m_ticks = QByteArray(kTicks, 0);
        m_tick.start();
    }
    // Two seconds per scan: a short "no face" moment, then marks light around the ring (two per step,
    // plus their neighbours, as the engine's smoothing does), a preview frame every other step.
    void step()
    {
        ++m_steps;
        QString guidance = QStringLiteral("ok");
        if (m_steps <= 4) {
            guidance = QStringLiteral("noFace");
        } else {
            const int at = (m_steps - 5) * 2;
            for (int i = at - 1; i <= at + 2; ++i)
                if (i >= 0 && i < kTicks)
                    m_ticks[i] = 1;
        }
        if (m_scan == 2 && m_enrolFail == QLatin1String("inconsistent") && m_steps == 12) {
            m_tick.stop();
            const uint s = m_session;
            m_session = 0;
            Q_EMIT enrolFinished(s, false, QStringLiteral("inconsistent"));
            return;
        }
        const bool complete = !m_ticks.contains(char(0));
        if (complete) {
            m_tick.stop();
            guidance = QStringLiteral("scanComplete");
        }
        if (m_steps % 2 == 0 || complete)
            Q_EMIT enrolPreview(m_session, frame());
        Q_EMIT enrolProgress(m_session, uint(m_scan), m_ticks, guidance);
    }
    // A generated stand-in for the camera: a soft radial gradient whose light moves with the progress.
    QByteArray frame() const
    {
        QImage img(240, 240, QImage::Format_RGB32);
        QPainter p(&img);
        const double a = m_steps * 0.35;
        QRadialGradient g(QPointF(120 + 50 * std::cos(a), 110 + 40 * std::sin(a)), 170);
        g.setColorAt(0, QColor::fromHsv((m_steps * 5) % 360, 90, 235));
        g.setColorAt(1, QColor::fromHsv((m_steps * 5 + 180) % 360, 140, 70));
        p.fillRect(img.rect(), g);
        p.end();
        QByteArray out;
        QBuffer buf(&out);
        buf.open(QIODevice::WriteOnly);
        img.save(&buf, "JPG", 70);
        return out;
    }

    QVariantMap m_s;
    QString m_code;
    QString m_token;
    QString m_enrolFail;
    QString m_rejected;
    QElapsedTimer m_clock;
    qint64 m_lockEnd = 0;
    int m_failed = 0;
    QTimer m_tick;
    QByteArray m_ticks;
    uint m_session = 0;
    uint m_sessions = 0;
    int m_scan = 0;
    int m_steps = 0;
};

// ---------------------------------------------------------------- legacy: no Auth1 in the shell

// The pbkdf2 record the lock screen of a shell without Auth1 still verifies against (PasscodeStore). No
// account password, no face unlock. Only used while nothing owns org.tessera.Auth1.
class LegacyAuth : public AuthBackend
{
public:
    LegacyAuth()
    {
        PasscodeStore *ps = PasscodeStore::instance();
        connect(ps, &PasscodeStore::changed, this, &AuthBackend::stateChanged);
        connect(ps, &PasscodeStore::retryAfterChanged, this, &AuthBackend::stateChanged);
        connect(ps, &PasscodeStore::verified, this, [this](bool ok) { onVerified(ok); });
        connect(ps, &PasscodeStore::setFinished, this, [this](bool ok) {
            if (m_op != Op::Set)
                return;
            m_op = Op::None;
            Q_EMIT changeFinished(ok, ok ? QString() : QStringLiteral("system"));
        });
    }
    bool available() const override { return true; }
    QVariantMap state() const override
    {
        PasscodeStore *ps = PasscodeStore::instance();
        return {{QStringLiteral("passcodeEnabled"), ps->isSet()},
                {QStringLiteral("passcodeKind"), QStringLiteral("digits")},
                {QStringLiteral("passcodeLength"), ps->isSet() ? ps->length() : 6},
                {QStringLiteral("formatKnown"), true},
                {QStringLiteral("backend"), QStringLiteral("legacy")},
                {QStringLiteral("legacyRecord"), false},
                {QStringLiteral("failedAttempts"), ps->failedAttempts()},
                {QStringLiteral("retryAfter"), ps->retryAfter()},
                {QStringLiteral("faceAvailable"), false}};
    }
    void verifyPasscode(const QString &code) override
    {
        m_op = Op::Verify;
        PasscodeStore::instance()->verify(code);
    }
    void changePasscode(const QString &oldCode, const QString &newCode, const QString &kind) override
    {
        PasscodeStore *ps = PasscodeStore::instance();
        if (!ps->validCode(newCode) || !AuthClient::validNewCode(newCode, kind)) {
            QTimer::singleShot(0, this, [this] { Q_EMIT changeFinished(false, QStringLiteral("invalidNew")); });
            return;
        }
        m_new = newCode;
        if (!ps->isSet()) {                  // turning it on: nothing to prove
            m_op = Op::Set;
            ps->setAsync(newCode);
            return;
        }
        m_op = Op::VerifyForChange;
        ps->verify(oldCode);
    }
    void setPasscodeEnabled(const QString &, bool on) override
    {
        if (!on)
            PasscodeStore::instance()->clear();
        const bool ok = PasscodeStore::instance()->isSet() == on;
        QTimer::singleShot(0, this, [this, ok] { Q_EMIT done(QStringLiteral("passcodeEnabled"), ok, ok ? QString() : QStringLiteral("system")); });
    }
    void setFaceOptions(const QString &, const QVariantMap &) override { unavailable(QStringLiteral("faceOptions")); }
    void resetFace(const QString &) override { unavailable(QStringLiteral("resetFace")); }
    void enrolBegin(const QString &) override
    {
        QTimer::singleShot(0, this, [this] { Q_EMIT enrolFinished(0, false, QStringLiteral("unavailable")); });
    }
    void enrolNextScan(uint) override {}
    void enrolCancel(uint) override {}
    void enrolCommit(uint) override {}

private:
    enum class Op { None, Verify, VerifyForChange, Set };
    void unavailable(const QString &op)
    {
        QTimer::singleShot(0, this, [this, op] { Q_EMIT done(op, false, QStringLiteral("unavailable")); });
    }
    void onVerified(bool ok)
    {
        const Op op = m_op;
        if (op == Op::Verify) {
            m_op = Op::None;
            Q_EMIT verified(ok, ok ? QStringLiteral("legacy") : QString(), PasscodeStore::instance()->retryAfter());
        } else if (op == Op::VerifyForChange) {
            if (!ok) {
                m_op = Op::None;
                Q_EMIT changeFinished(false, PasscodeStore::instance()->retryAfter() > 0 ? QStringLiteral("delayed") : QStringLiteral("wrongOld"));
                return;
            }
            m_op = Op::Set;
            PasscodeStore::instance()->setAsync(m_new);
        }
    }
    Op m_op = Op::None;
    QString m_new;
};

// ---------------------------------------------------------------- org.tessera.Auth1

const QString kService = QStringLiteral("org.tessera.Auth1");
const QString kPath = QStringLiteral("/org/tessera/Auth1");
const QString kIface = QStringLiteral("org.tessera.Auth1");

// Client of the shell's AuthService. Every call is asynchronous (the service runs in the compositor);
// signals go to the public slots below, connected once by name with their exact signatures. Enrolment
// signals are unicast to this connection.
class DbusAuth : public AuthBackend
{
    Q_OBJECT
public:
    DbusAuth()
        : m_bus(QDBusConnection::sessionBus())
    {
        if (!m_bus.isConnected())
            return;
        auto *watch = new QDBusServiceWatcher(kService, m_bus, QDBusServiceWatcher::WatchForOwnerChange, this);
        connect(watch, &QDBusServiceWatcher::serviceOwnerChanged, this,
                [this](const QString &, const QString &, const QString &owner) { setOwner(!owner.isEmpty()); });
        bool ok = true;
        ok &= m_bus.connect(kService, kPath, kIface, QStringLiteral("StateChanged"), this, SLOT(onStateChanged(QVariantMap)));
        ok &= m_bus.connect(kService, kPath, kIface, QStringLiteral("EnrolProgress"), this, SLOT(onEnrolProgress(QDBusMessage)));
        ok &= m_bus.connect(kService, kPath, kIface, QStringLiteral("EnrolPreview"), this, SLOT(onEnrolPreview(uint,QByteArray)));
        ok &= m_bus.connect(kService, kPath, kIface, QStringLiteral("EnrolFinished"), this, SLOT(onEnrolFinished(uint,bool,QString)));
        if (!ok)
            qCWarning(lcAuth) << "could not subscribe to org.tessera.Auth1 signals";
        auto *w = new QDBusPendingCallWatcher(m_bus.interface()->asyncCall(QStringLiteral("NameHasOwner"), kService), this);
        connect(w, &QDBusPendingCallWatcher::finished, this, [this, w] {
            w->deleteLater();
            QDBusPendingReply<bool> r = *w;
            if (!r.isError() && r.value())
                setOwner(true);
        });
    }
    bool available() const override { return m_owner; }
    QVariantMap state() const override { return m_state; }
    void refresh() override
    {
        if (!m_owner)
            return;
        call(QStringLiteral("GetState"), {}, 10000, [this](const QDBusMessage &r) {
            if (r.type() == QDBusMessage::ReplyMessage && !r.arguments().isEmpty())
                onStateChanged(qdbus_cast<QVariantMap>(r.arguments().first()));
        });
    }
    void verifyPasscode(const QString &code) override
    {
        call(QStringLiteral("VerifyPasscode"), {code}, 15000, [this](const QDBusMessage &r) {
            const QVariantList a = r.arguments();
            if (r.type() != QDBusMessage::ReplyMessage || a.size() < 3) {
                Q_EMIT verified(false, QString(), 0);
                return;
            }
            Q_EMIT verified(a.at(0).toBool(), a.at(1).toString(), a.at(2).toInt());
            refresh();
        });
    }
    void changePasscode(const QString &oldCode, const QString &newCode, const QString &kind) override
    {
        // The setuid helper may take a while (PAM, 2 s fail delay); the shell gives it 20 s.
        call(QStringLiteral("ChangePasscode"), {oldCode, newCode, kind}, 30000, [this](const QDBusMessage &r) {
            const QVariantList a = r.arguments();
            if (r.type() != QDBusMessage::ReplyMessage || a.size() < 2) {
                Q_EMIT changeFinished(false, QStringLiteral("system"));
                return;
            }
            Q_EMIT changeFinished(a.at(0).toBool(), a.at(1).toString());
            refresh();
        });
    }
    void setPasscodeEnabled(const QString &token, bool on) override { action(QStringLiteral("passcodeEnabled"), QStringLiteral("SetPasscodeEnabled"), {token, on}); }
    void setFaceOptions(const QString &token, const QVariantMap &opts) override { action(QStringLiteral("faceOptions"), QStringLiteral("SetFaceOptions"), {token, opts}); }
    void resetFace(const QString &token) override { action(QStringLiteral("resetFace"), QStringLiteral("ResetFace"), {token}); }
    void enrolBegin(const QString &token) override
    {
        call(QStringLiteral("EnrolBegin"), {token}, 20000, [this](const QDBusMessage &r) {
            if (r.type() != QDBusMessage::ReplyMessage || r.arguments().isEmpty()) {
                Q_EMIT enrolFinished(0, false, reasonOf(r));
                return;
            }
            Q_EMIT enrolStarted(r.arguments().first().toUInt());
        });
    }
    void enrolNextScan(uint session) override { call(QStringLiteral("EnrolNextScan"), {session}, 10000, nullptr); }
    void enrolCancel(uint session) override { call(QStringLiteral("EnrolCancel"), {session}, 10000, nullptr); }
    void enrolCommit(uint session) override
    {
        call(QStringLiteral("EnrolCommit"), {session}, 20000, [this, session](const QDBusMessage &r) {
            if (r.type() == QDBusMessage::ErrorMessage)
                Q_EMIT enrolFinished(session, false, reasonOf(r));
            refresh();
        });
    }

public Q_SLOTS:
    void onStateChanged(const QVariantMap &s)
    {
        m_state = s;
        Q_EMIT stateChanged();
    }
    // EnrolProgress(u session, u scan, ay ticks72, s guidance, (dddd) faceBox): the struct needs no type
    // registration when the whole message is taken.
    void onEnrolProgress(const QDBusMessage &m)
    {
        const QVariantList a = m.arguments();
        if (a.size() < 4)
            return;
        Q_EMIT enrolProgress(a.at(0).toUInt(), a.at(1).toUInt(), a.at(2).toByteArray(), a.at(3).toString());
    }
    void onEnrolPreview(uint session, const QByteArray &jpeg) { Q_EMIT enrolPreview(session, jpeg); }
    void onEnrolFinished(uint session, bool ok, const QString &reason) { Q_EMIT enrolFinished(session, ok, reason); }

private:
    static QString reasonOf(const QDBusMessage &r)
    {
        // org.tessera.Auth1.Error.CameraBusy -> cameraBusy; any token error (missing, expired, wrong
        // caller) -> token, so the page asks for the passcode again. The shell's AuthService names
        // those NotAuthorized (services README); names containing "Token" are accepted as well.
        QString n = r.errorName().section(QLatin1Char('.'), -1);
        if (n.contains(QLatin1String("Token"), Qt::CaseInsensitive) || n == QLatin1String("NotAuthorized"))
            return QStringLiteral("token");
        if (!n.isEmpty())
            n[0] = n[0].toLower();
        return n.isEmpty() ? QStringLiteral("system") : n;
    }
    void setOwner(bool on)
    {
        if (on == m_owner)
            return;
        m_owner = on;
        if (!on)
            m_state.clear();
        Q_EMIT stateChanged();
        if (on)
            refresh();
    }
    void action(const QString &op, const QString &method, const QVariantList &args)
    {
        call(method, args, 15000, [this, op](const QDBusMessage &r) {
            const bool ok = r.type() == QDBusMessage::ReplyMessage;
            Q_EMIT done(op, ok, ok ? QString() : reasonOf(r));
            refresh();
        });
    }
    void call(const QString &method, const QVariantList &args, int timeoutMs, std::function<void(const QDBusMessage &)> then)
    {
        QDBusMessage m = QDBusMessage::createMethodCall(kService, kPath, kIface, method);
        m.setArguments(args);
        auto *w = new QDBusPendingCallWatcher(m_bus.asyncCall(m, timeoutMs), this);
        connect(w, &QDBusPendingCallWatcher::finished, this, [w, method, then] {
            w->deleteLater();
            const QDBusMessage r = w->reply();
            if (r.type() == QDBusMessage::ErrorMessage)
                qCWarning(lcAuth) << method << "failed:" << r.errorName() << r.errorMessage();
            if (then)
                then(r);
        });
    }

    QDBusConnection m_bus;
    QVariantMap m_state;
    bool m_owner = false;
};

// ---------------------------------------------------------------- image://face/preview/<serial>

class FacePreviewProvider : public QQuickImageProvider
{
public:
    FacePreviewProvider()
        : QQuickImageProvider(QQuickImageProvider::Image)
    {
    }
    QImage requestImage(const QString &, QSize *size, const QSize &requested) override
    {
        QImage img = AuthClient::instance()->preview();
        if (img.isNull()) {
            img = QImage(8, 8, QImage::Format_RGB32);
            img.fill(Qt::black);
        }
        if (size)
            *size = img.size();
        if (requested.isValid() && !requested.isEmpty())
            img = img.scaled(requested, Qt::KeepAspectRatioByExpanding, Qt::SmoothTransformation);
        return img;
    }
};

} // namespace

namespace settingsapp {
std::unique_ptr<AuthBackend> makeMockAuthBackend() { return std::make_unique<MockAuth>(); }
std::unique_ptr<AuthBackend> makeDbusAuthBackend() { return std::make_unique<DbusAuth>(); }
std::unique_ptr<AuthBackend> makeLegacyAuthBackend() { return std::make_unique<LegacyAuth>(); }
} // namespace settingsapp

// ---------------------------------------------------------------- AuthClient

AuthClient *AuthClient::instance()
{
    static AuthClient *s = new AuthClient;
    return s;
}

AuthClient *AuthClient::create(QQmlEngine *engine, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    if (engine && !engine->imageProvider(QStringLiteral("face")))
        engine->addImageProvider(QStringLiteral("face"), new FacePreviewProvider);
    return s;
}

AuthClient::AuthClient(QObject *parent)
    : QObject(parent)
    , m_mock(mockMode())
{
    if (m_mock) {
        m_primary = makeMockAuthBackend();
    } else {
        m_primary = makeDbusAuthBackend();
        m_fallback = makeLegacyAuthBackend();
    }
    init();
}

AuthClient::AuthClient(std::unique_ptr<AuthBackend> primary, std::unique_ptr<AuthBackend> fallback, QObject *parent)
    : QObject(parent)
    , m_primary(std::move(primary))
    , m_fallback(std::move(fallback))
{
    init();
}

AuthClient::~AuthClient() = default;

void AuthClient::init()
{
    m_clock.start();
    m_tokenTimer.setSingleShot(true);
    connect(&m_tokenTimer, &QTimer::timeout, this, &AuthClient::tokenChanged);
    m_retryTimer.setInterval(1000);
    connect(&m_retryTimer, &QTimer::timeout, this, [this] {
        if (retryAfter() <= 0)
            m_retryTimer.stop();
        Q_EMIT retryChanged();
    });
    m_ticks = QByteArray(kTicks, 0);
    hook(m_primary.get());
    if (m_fallback)
        hook(m_fallback.get());
    syncRetry();
}

void AuthClient::hook(AuthBackend *b)
{
    b->setParent(this);
    connect(b, &AuthBackend::stateChanged, this, [this] {
        syncRetry();
        Q_EMIT changed();
    });
    connect(b, &AuthBackend::verified, this, [this, b](bool ok, const QString &token, int retry) {
        if (b != active())
            return;
        if (m_busy == QLatin1String("verify"))
            m_busy.clear();
        if (ok) {
            m_token = token;
            m_tokenAge.start();
            m_tokenTimer.start(kTokenMs);
            Q_EMIT tokenChanged();
        }
        if (retry > 0) {
            m_retryDeadline = m_clock.elapsed() + qint64(retry) * 1000;
            m_retryTimer.start();
            Q_EMIT retryChanged();
        }
        Q_EMIT changed();
        Q_EMIT verifyFinished(ok, retry);
    });
    connect(b, &AuthBackend::changeFinished, this, [this, b](bool ok, const QString &error) {
        if (b != active())
            return;
        if (m_busy == QLatin1String("change"))
            m_busy.clear();
        Q_EMIT changed();
        Q_EMIT changeFinished(ok, error);
    });
    connect(b, &AuthBackend::done, this, [this, b](const QString &op, bool ok, const QString &error) {
        if (b != active())
            return;
        if (m_busy == op)
            m_busy.clear();
        Q_EMIT changed();
        Q_EMIT actionFinished(op, ok, error);
    });
    connect(b, &AuthBackend::enrolStarted, this, [this, b](uint session) {
        if (b != active() || m_enrolState != QLatin1String("starting"))
            return;
        m_session = session;
        m_enrolScan = 1;
        m_ticks = QByteArray(kTicks, 0);
        m_guidance.clear();
        setEnrolState(QStringLiteral("scanning"));
    });
    connect(b, &AuthBackend::enrolProgress, this, [this, b](uint session, uint scan, const QByteArray &ticks, const QString &guidance) {
        if (b != active() || session != m_session || m_session == 0)
            return;
        m_enrolScan = int(scan);
        m_ticks = ticks.left(kTicks).leftJustified(kTicks, 0);
        m_guidance = guidance;
        if (guidance == QLatin1String("scanComplete")) {
            if (scan >= 2) {
                setEnrolState(QStringLiteral("committing"));
                b->enrolCommit(m_session);
                return;
            }
            setEnrolState(QStringLiteral("scanDone"));
            return;
        }
        Q_EMIT enrolChanged();
    });
    connect(b, &AuthBackend::enrolPreview, this, [this, b](uint session, const QByteArray &jpeg) {
        if (b != active() || session != m_session || m_session == 0)
            return;
        QImage img;
        if (img.loadFromData(jpeg)) {
            m_preview = img;
            ++m_previewSerial;
            Q_EMIT previewChanged();
        }
    });
    connect(b, &AuthBackend::enrolFinished, this, [this, b](uint session, bool ok, const QString &reason) {
        if (b != active())
            return;
        const bool starting = m_enrolState == QLatin1String("starting") && session == 0;
        if (!starting && (session != m_session || m_session == 0))
            return;
        m_session = 0;
        m_preview = QImage();         // frames never outlive the enrolment
        ++m_previewSerial;
        Q_EMIT previewChanged();
        if (ok) {
            m_ticks = QByteArray(kTicks, 1);
            m_enrolError.clear();
            setEnrolState(QStringLiteral("done"));
        } else if (reason == QLatin1String("cancelled")) {
            clearEnrol();
        } else {
            m_enrolError = reason;
            setEnrolState(QStringLiteral("failed"));
        }
    });
}

AuthBackend *AuthClient::active() const
{
    if (m_primary->available() || !m_fallback)
        return m_primary.get();
    return m_fallback.get();
}

QVariant AuthClient::st(const QString &key) const
{
    return active()->state().value(key);
}

QString AuthClient::backend() const
{
    const QString b = st(QStringLiteral("backend")).toString();
    return b.isEmpty() ? (active()->available() ? QStringLiteral("auth1") : QStringLiteral("unavailable")) : b;
}

QString AuthClient::passcodeKind() const
{
    const QString k = st(QStringLiteral("passcodeKind")).toString();
    return k == QLatin1String("custom") ? k : QStringLiteral("digits");
}

int AuthClient::passcodeLength() const
{
    if (passcodeKind() == QLatin1String("custom"))
        return 0;
    const int n = st(QStringLiteral("passcodeLength")).toInt();
    return n == 4 ? 4 : 6;          // unknown format: assume 6 digits (spec 4.1)
}

int AuthClient::retryAfter() const
{
    const qint64 ms = m_retryDeadline - m_clock.elapsed();
    return ms > 0 ? int((ms + 999) / 1000) : 0;
}

void AuthClient::syncRetry()
{
    const int s = st(QStringLiteral("retryAfter")).toInt();
    const qint64 deadline = s > 0 ? m_clock.elapsed() + qint64(s) * 1000 : 0;
    // A fresh state may only move the deadline by more than a second (avoids flicker in the countdown).
    if (std::abs(deadline - m_retryDeadline) > 1000 || (s == 0) != (m_retryDeadline == 0)) {
        m_retryDeadline = deadline;
        if (deadline > 0)
            m_retryTimer.start();
        Q_EMIT retryChanged();
    }
}

bool AuthClient::needsAccountPassword() const
{
    return st(QStringLiteral("backend")).toString() != QLatin1String("legacy");
}

bool AuthClient::hasToken() const
{
    return !m_token.isEmpty() && m_tokenAge.isValid() && m_tokenAge.elapsed() < kTokenMs;
}

void AuthClient::forgetToken()
{
    if (m_token.isEmpty())
        return;
    m_token.clear();
    m_tokenTimer.stop();
    Q_EMIT tokenChanged();
}

void AuthClient::refresh()
{
    active()->refresh();
}

void AuthClient::verify(const QString &code)
{
    if (!m_busy.isEmpty() || code.isEmpty())
        return;
    m_busy = QStringLiteral("verify");
    Q_EMIT changed();
    active()->verifyPasscode(code);
}

void AuthClient::changeCode(const QString &oldCode, const QString &newCode, const QString &kind)
{
    if (!m_busy.isEmpty())
        return;
    m_busy = QStringLiteral("change");
    Q_EMIT changed();
    active()->changePasscode(oldCode, newCode, kind);
}

void AuthClient::setPasscodeEnabled(bool on)
{
    if (!m_busy.isEmpty())
        return;
    m_busy = QStringLiteral("passcodeEnabled");
    Q_EMIT changed();
    active()->setPasscodeEnabled(hasToken() ? m_token : QString(), on);
}

bool AuthClient::faceOptionNeedsToken(const QString &key, bool on) const
{
    return !((key == QLatin1String("enabled") && !on) || (key == QLatin1String("requireBlink") && on));
}

void AuthClient::setFaceOption(const QString &key, bool on)
{
    if (!m_busy.isEmpty())
        return;
    m_busy = QStringLiteral("faceOptions");
    Q_EMIT changed();
    active()->setFaceOptions(hasToken() ? m_token : QString(), {{key, on}});
}

void AuthClient::resetFace()
{
    if (!m_busy.isEmpty())
        return;
    m_busy = QStringLiteral("resetFace");
    Q_EMIT changed();
    active()->resetFace(hasToken() ? m_token : QString());
}

QVariantList AuthClient::enrolTicks() const
{
    QVariantList out;
    out.reserve(kTicks);
    for (int i = 0; i < kTicks; ++i)
        out << bool(i < m_ticks.size() && m_ticks.at(i));
    return out;
}

int AuthClient::enrolLit() const
{
    int n = 0;
    for (char c : m_ticks)
        n += c ? 1 : 0;
    return n;
}

void AuthClient::setEnrolState(const QString &s)
{
    m_enrolState = s;
    Q_EMIT enrolChanged();
}

void AuthClient::clearEnrol()
{
    m_session = 0;
    m_enrolScan = 0;
    m_ticks = QByteArray(kTicks, 0);
    m_guidance.clear();
    m_enrolError.clear();
    if (!m_preview.isNull()) {
        m_preview = QImage();
        ++m_previewSerial;
        Q_EMIT previewChanged();
    }
    setEnrolState(QStringLiteral("idle"));
}

void AuthClient::enrolStart()
{
    if (m_enrolState != QLatin1String("idle") && m_enrolState != QLatin1String("failed") && m_enrolState != QLatin1String("done"))
        return;
    clearEnrol();
    setEnrolState(QStringLiteral("starting"));
    active()->enrolBegin(hasToken() ? m_token : QString());
}

void AuthClient::enrolContinue()
{
    if (m_enrolState != QLatin1String("scanDone"))
        return;
    m_enrolScan = 2;
    m_ticks = QByteArray(kTicks, 0);
    m_guidance.clear();
    setEnrolState(QStringLiteral("scanning"));
    active()->enrolNextScan(m_session);
}

void AuthClient::enrolCancel()
{
    if (m_session != 0)
        active()->enrolCancel(m_session);
    clearEnrol();
}

void AuthClient::enrolReset()
{
    if (m_session == 0)
        clearEnrol();
}

bool AuthClient::validNewCode(const QString &code, const QString &kind)
{
    static const QRegularExpression re(QStringLiteral("^[0-9]{4,32}$"));
    if (!re.match(code).hasMatch())
        return false;
    if (kind == QLatin1String("digits"))
        return code.size() == 4 || code.size() == 6;
    return kind == QLatin1String("custom");
}

bool AuthClient::isWeakCode(const QString &code)
{
    const int n = int(code.size());
    if (n < 2)
        return false;
    bool same = true, up = true, down = true;
    for (int i = 1; i < n; ++i) {
        const int d = code.at(i).digitValue() - code.at(i - 1).digitValue();
        same &= d == 0;
        up &= d == 1;
        down &= d == -1;
    }
    if (same || up || down)
        return true;
    if (n % 2 == 0 && code.left(n / 2) == code.mid(n / 2))       // 147147, 1212
        return true;
    if (n >= 4) {                                                // 121212, 1010
        bool pairs = true;
        for (int i = 2; i < n; ++i)
            pairs &= code.at(i) == code.at(i - 2);
        if (pairs)
            return true;
    }
    static const QStringList common = {QStringLiteral("147258"), QStringLiteral("258369"), QStringLiteral("159753"),
                                       QStringLiteral("112233"), QStringLiteral("2580"), QStringLiteral("1004")};
    return common.contains(code);
}

void AuthClient::mockReset(const QVariantMap &state)
{
    if (!m_mock)
        return;
    forgetToken();
    m_busy.clear();
    m_retryDeadline = 0;
    clearEnrol();
    m_primary->reset(state);
    Q_EMIT retryChanged();
    Q_EMIT changed();
}

#include "authclient.moc"
