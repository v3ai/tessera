// SPDX-License-Identifier: GPL-3.0-or-later
#include "lockauth.h"

#include "dynamicobject.h"
#include "passcode.h"
#include "registry.h"
#include "session.h"
#include "settingsstore.h"

#include <QFile>
#include <QJSEngine>
#include <QPointer>
#include <QSettings>

#include <ctime>
#include <memory>

#include <cstdlib>
#include <cstring>
#include <thread>

#ifdef TESSERA_HAVE_PAM
#include <pwd.h>
#include <security/pam_appl.h>
#include <unistd.h>
#endif

namespace {
const char kService[] = "tessera";

bool pamServiceInstalled()
{
    return QFile::exists(QStringLiteral("/etc/pam.d/%1").arg(QLatin1String(kService)))
        || QFile::exists(QStringLiteral("/usr/lib/pam.d/%1").arg(QLatin1String(kService)));
}

qint64 (*g_clock)() = nullptr;

// Monotonic ms that keeps counting across suspend and ignores wall-clock steps
// (NTP, manual date, stale RTC at boot).
qint64 nowMs()
{
    if (g_clock)
        return g_clock();
    timespec ts;
    clock_gettime(CLOCK_BOOTTIME, &ts);
    return qint64(ts.tv_sec) * 1000 + ts.tv_nsec / 1000000;
}

QString bootId()
{
    QFile f(QStringLiteral("/proc/sys/kernel/random/boot_id"));
    if (!f.open(QIODevice::ReadOnly))
        return QString();
    return QString::fromLatin1(f.readAll().trimmed());
}

QString configPath()
{
    return Session::instance()->configDir() + QStringLiteral("/lockscreen.conf");
}
} // namespace

LockAuth *LockAuth::instance()
{
    static LockAuth *s = new LockAuth;
    return s;
}

LockAuth *LockAuth::create(QQmlEngine *engine, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    // services' PasscodeAuth (docs/specs/biometrics.md 3.6) takes over when it exists.
    if (!s->m_delegate) {
        if (QObject *pa = lockdyn::findSingleton(engine, "Tessera.Services", "PasscodeAuth"))
            s->setDelegate(pa);
    }
    return s;
}

LockAuth::LockAuth(QObject *parent)
    : QObject(parent)
{
    auto *session = Session::instance();
    if (session->mock()) {
        m_backend = QStringLiteral("mock");
        m_passcodeSet = qEnvironmentVariableIntValue("TESSERA_MOCK_PASSCODE") != 0;
        m_known = true; // 123456: digits / 6 (spec 10.1)
    } else {
#ifdef TESSERA_HAVE_PAM
        m_backend = pamServiceInstalled() ? QStringLiteral("pam") : QStringLiteral("unavailable");
#else
        m_backend = QStringLiteral("unavailable");
#endif
        if (m_backend == QLatin1String("pam")) {
            QSettings conf(configPath(), QSettings::IniFormat);
            m_passcodeSet = initialPasscodeSet(m_backend, conf.value(QStringLiteral("lock/passcode")));
            // The code is the account password: its format is whatever was stored when it was set
            // (or learned), else 6 digits are assumed (the install password, docs/INSTALL-FP4.md).
            loadFormat();
            connect(SettingsStore::instance(), &SettingsStore::revisionChanged, this, [this] {
                const QString k = m_kind;
                const int d = m_digits;
                const bool known = m_known;
                loadFormat();
                if (k != m_kind || d != m_digits || known != m_known)
                    emitFormat();
            });
            loadState();
        } else {
            const bool wanted = QSettings(configPath(), QSettings::IniFormat)
                                    .value(QStringLiteral("lock/passcode"), false).toBool();
            m_passcodeSet = wanted;
            qWarning("lockscreen: PAM service \"%s\" unavailable (install packaging/pam.d/tessera "
                     "to /etc/pam.d); %s", kService,
                     wanted ? "passcode requested but NOT enforced" : "passcode is not enforced");
        }
    }
    m_tick.setInterval(500);
    connect(&m_tick, &QTimer::timeout, this, [this] {
        if (!lockedOut()) {
            m_tick.stop();
            if (m_lockoutEndMs != 0) { // expired: do not re-impose it after a reboot
                m_lockoutEndMs = 0;
                saveState();
            }
        }
        Q_EMIT lockoutChanged();
    });
    // The shared passcode record is edited by the Settings app (another process) while we run: the
    // store watcher drives Passcode, and the lock screen follows it with no restart.
    auto *pc = Passcode::instance();
    connect(pc, &Passcode::isSetChanged, this, [this] { Q_EMIT passcodeSetChanged(); emitFormat(); });
    connect(pc, &Passcode::lengthChanged, this, [this] { Q_EMIT passcodeSetChanged(); emitFormat(); });
    Registry::instance()->registerObject(QStringLiteral("LockAuth"), this);
}

bool LockAuth::recordSet()
{
    return Passcode::instance()->isSet();
}

// ------------------------------------------------------------------ format (4.1)

void LockAuth::loadFormat()
{
    // settings.json passcodeFormat: {"kind":"digits","length":6} | {"kind":"custom"} (never the code).
    const QVariantMap f = SettingsStore::instance()->value(QStringLiteral("passcodeFormat")).toMap();
    const QString kind = f.value(QStringLiteral("kind")).toString();
    const int length = f.value(QStringLiteral("length")).toInt();
    if (kind == QLatin1String("custom")) {
        m_kind = kind;
        m_digits = 6;
        m_known = true;
    } else if (kind == QLatin1String("digits") && (length == 4 || length == 6)) {
        m_kind = kind;
        m_digits = length;
        m_known = true;
    } else {
        m_kind = QStringLiteral("digits");
        m_digits = 6;
        m_known = false;
    }
}

void LockAuth::emitFormat()
{
    Q_EMIT formatChanged();
    Q_EMIT variableLengthChanged();
}

int LockAuth::digits() const
{
    if (recordSet())
        return Passcode::instance()->length();
    if (m_session == QLatin1String("digits4"))
        return 4;
    if (m_session == QLatin1String("digits6") || m_session == QLatin1String("custom"))
        return 6;
    if (m_delegate)
        return lockdyn::read(m_delegate, "digits", 6).toInt() == 4 ? 4 : 6;
    return m_digits;
}

QString LockAuth::kind() const
{
    if (recordSet())
        return QStringLiteral("digits");
    if (!m_session.isEmpty())
        return m_session == QLatin1String("custom") ? QStringLiteral("custom") : QStringLiteral("digits");
    if (m_delegate)
        return lockdyn::read(m_delegate, "kind", QStringLiteral("digits")).toString() == QLatin1String("custom")
            ? QStringLiteral("custom") : QStringLiteral("digits");
    return m_kind;
}

bool LockAuth::formatKnown() const
{
    if (recordSet())
        return true;
    if (m_forceUnknown)
        return false;
    if (m_delegate)
        return lockdyn::read(m_delegate, "formatKnown", true).toBool();
    return m_known;
}

void LockAuth::setFormatKnown(bool known)
{
    if (m_delegate) {
        if (m_forceUnknown == !known)
            return;
        m_forceUnknown = !known;
    } else {
        if (m_known == known && !m_forceUnknown)
            return;
        m_forceUnknown = false;
        m_known = known;
        if (!known) { // back to the assumption
            m_kind = QStringLiteral("digits");
            m_digits = 6;
        }
    }
    emitFormat();
}

bool LockAuth::variableLength() const
{
    return kind() == QLatin1String("custom");
}

void LockAuth::setVariableLength(bool on)
{
    const QString s = on ? QStringLiteral("custom") : QString();
    if (s == m_session)
        return;
    m_session = s;
    emitFormat();
}

void LockAuth::chooseFormat(const QString &kind, int length)
{
    QString s;
    if (kind == QLatin1String("custom"))
        s = QStringLiteral("custom");
    else if (kind == QLatin1String("digits"))
        s = length == 4 ? QStringLiteral("digits4") : QStringLiteral("digits6");
    if (s == m_session)
        return;
    m_session = s;
    emitFormat();
}

void LockAuth::clearSessionFormat()
{
    if (m_session.isEmpty())
        return;
    m_session.clear();
    emitFormat();
}

QVariantMap LockAuth::formatForLength(int length)
{
    QVariantMap f;
    if (length == 4 || length == 6) {
        f.insert(QStringLiteral("kind"), QStringLiteral("digits"));
        f.insert(QStringLiteral("length"), length);
    } else {
        f.insert(QStringLiteral("kind"), QStringLiteral("custom"));
    }
    f.insert(QStringLiteral("learned"), true);
    return f;
}

void LockAuth::learnFormat(const QString &code)
{
    if (code.isEmpty() || recordSet())
        return;
    const bool wasKnown = formatKnown();
    if (wasKnown && m_session.isEmpty())
        return;
    m_session.clear();
    m_forceUnknown = false;
    if (m_delegate) {
        if (!wasKnown)
            lockdyn::call(m_delegate, "learnFormat", code);
        emitFormat();
        return;
    }
    if (!wasKnown) {
        const QVariantMap f = formatForLength(int(code.size()));
        m_kind = f.value(QStringLiteral("kind")).toString();
        m_digits = m_kind == QLatin1String("digits") ? f.value(QStringLiteral("length")).toInt() : 6;
        m_known = true;
        // Only the PAM backend stores it (the mock's format is fixed and known).
        if (m_backend == QLatin1String("pam"))
            SettingsStore::instance()->setValue(QStringLiteral("passcodeFormat"), f);
    }
    emitFormat();
}

// ------------------------------------------------------------------ state

QString LockAuth::backend() const
{
    if (m_delegate)
        return lockdyn::read(m_delegate, "backend", m_backend).toString();
    return m_backend;
}

bool LockAuth::degraded() const
{
    if (m_delegate)
        return lockdyn::read(m_delegate, "degraded", false).toBool();
    return m_passcodeSet && unavailable();
}

bool LockAuth::passcodeSet() const
{
    if (recordSet())
        return true;
    if (m_delegate)
        return lockdyn::read(m_delegate, "passcodeSet", false).toBool();
    return m_passcodeSet && m_backend != QLatin1String("unavailable");
}

void LockAuth::setPasscodeSet(bool on)
{
    if (m_delegate) {
        lockdyn::write(m_delegate, "passcodeSet", on);
        return;
    }
    if (m_passcodeSet == on)
        return;
    m_passcodeSet = on;
    if (m_backend == QLatin1String("pam") && !Session::instance()->ephemeral()) {
        QSettings conf(configPath(), QSettings::IniFormat);
        conf.setValue(QStringLiteral("lock/passcode"), on);
    }
    Q_EMIT passcodeSetChanged();
}

bool LockAuth::initialPasscodeSet(const QString &backend, const QVariant &configured)
{
    // An explicit [lock] passcode= always wins; with nothing configured a usable PAM
    // backend means the device is protected by default (fail closed).
    if (configured.isValid())
        return configured.toBool();
    return backend == QLatin1String("pam");
}

int LockAuth::lockoutSecondsFor(int failures)
{
    // 1-4: none; 5: 1 min; 6: 5 min; 7, 8: 15 min; 9 and more: 1 h (spec 4.6).
    if (failures < 5)
        return 0;
    static const int steps[] = { 60, 300, 900, 900, 3600 };
    return steps[qMin(failures - 5, 4)];
}

void LockAuth::setClockForTesting(qint64 (*clock)())
{
    g_clock = clock;
}

qint64 LockAuth::restoredRemainingMs(int failed, qreal scale, const QString &savedBootId,
                                     const QString &currentBootId, qint64 savedEndMs, qint64 now)
{
    const qint64 maxMs = qint64(lockoutSecondsFor(failed) * scale * 1000);
    if (maxMs <= 0 || savedEndMs <= 0)
        return 0;
    if (!savedBootId.isEmpty() && savedBootId == currentBootId)
        return qBound<qint64>(0, savedEndMs - now, maxMs);
    return maxMs;
}

bool LockAuth::busy() const
{
    if (m_delegate)
        return lockdyn::read(m_delegate, "busy", false).toBool();
    return m_busy;
}

int LockAuth::failedAttempts() const
{
    if (m_delegate)
        return lockdyn::read(m_delegate, "failedAttempts", 0).toInt();
    return m_failed;
}

bool LockAuth::lockedOut() const
{
    if (m_delegate)
        return lockdyn::read(m_delegate, "lockedOut", false).toBool();
    return m_lockoutEndMs > 0 && nowMs() < m_lockoutEndMs;
}

int LockAuth::lockoutRemaining() const
{
    if (m_delegate)
        return lockdyn::read(m_delegate, "lockoutRemaining", 0).toInt();
    if (!lockedOut())
        return 0;
    return int((m_lockoutEndMs - nowMs()) / 1000) + 1;
}

qreal LockAuth::lockoutScale() const
{
    if (m_delegate)
        return lockdyn::read(m_delegate, "lockoutScale", m_lockoutScale).toReal();
    return m_lockoutScale;
}

void LockAuth::setLockoutScale(qreal s)
{
    if (m_delegate) {
        lockdyn::write(m_delegate, "lockoutScale", s);
        return;
    }
    if (qFuzzyCompare(m_lockoutScale, s))
        return;
    m_lockoutScale = s;
    Q_EMIT lockoutChanged();
}

// ------------------------------------------------------------------ delegate

void LockAuth::setDelegate(QObject *delegate)
{
    if (m_delegate == delegate)
        return;
    for (const auto &c : std::as_const(m_delegateConns))
        disconnect(c);
    m_delegateConns.clear();
    m_delegate = delegate;
    m_forceUnknown = false;
    if (delegate) {
        m_delegateConns = lockdyn::followNotifies(delegate, this, "onDelegateChanged()");
        m_delegateConns.append(lockdyn::connectByName(delegate, "verified(bool)", this, "onDelegateVerified(bool)"));
        m_delegateConns.append(connect(delegate, &QObject::destroyed, this, [this] { setDelegate(nullptr); }));
    }
    onDelegateChanged();
}

void LockAuth::onDelegateChanged()
{
    Q_EMIT passcodeSetChanged();
    Q_EMIT busyChanged();
    Q_EMIT failedAttemptsChanged();
    Q_EMIT lockoutChanged();
    emitFormat();
}

void LockAuth::onDelegateVerified(bool ok)
{
    Q_EMIT verified(ok);
}

// ------------------------------------------------------------------ own backend

void LockAuth::loadState()
{
    if (Session::instance()->ephemeral())
        return;
    QSettings conf(configPath(), QSettings::IniFormat);
    m_failed = qMax(0, conf.value(QStringLiteral("state/failed"), 0).toInt());
    // Wall-clock epochs from older versions are ignored: only a boot id plus
    // CLOCK_BOOTTIME end is trusted (see restoredRemainingMs).
    const qint64 end = conf.value(QStringLiteral("state/lockoutEndBoot"), 0).toLongLong();
    const qint64 rem = restoredRemainingMs(m_failed, 1.0,
                                           conf.value(QStringLiteral("state/bootId")).toString(),
                                           bootId(), end, nowMs());
    m_lockoutEndMs = rem > 0 ? nowMs() + rem : 0;
    if (lockedOut())
        m_tick.start();
}

void LockAuth::saveState() const
{
    if (m_backend != QLatin1String("pam") || Session::instance()->ephemeral())
        return;
    QSettings conf(configPath(), QSettings::IniFormat);
    conf.setValue(QStringLiteral("state/failed"), m_failed);
    conf.remove(QStringLiteral("state/lockoutEnd"));
    conf.setValue(QStringLiteral("state/bootId"), bootId());
    conf.setValue(QStringLiteral("state/lockoutEndBoot"), m_lockoutEndMs);
}

void LockAuth::reset()
{
    if (m_delegate) {
        lockdyn::call(m_delegate, "reset");
        return;
    }
    m_failed = 0;
    m_lockoutEndMs = 0;
    m_tick.stop();
    saveState();
    Q_EMIT failedAttemptsChanged();
    Q_EMIT lockoutChanged();
}

void LockAuth::finish(bool ok)
{
    m_busy = false;
    Q_EMIT busyChanged();
    if (ok) {
        reset();
    } else {
        ++m_failed;
        const qreal secs = lockoutSecondsFor(m_failed) * m_lockoutScale;
        if (secs > 0) {
            m_lockoutEndMs = nowMs() + qint64(secs * 1000);
            m_tick.start();
        }
        saveState();
        Q_EMIT failedAttemptsChanged();
        Q_EMIT lockoutChanged();
    }
    Q_EMIT verified(ok);
}

void LockAuth::verify(const QString &code)
{
    if (m_delegate) {
        // Legacy-record precedence, PAM, delays: all PasscodeAuth's (4.2, 4.8).
        if (!busy() && !lockedOut())
            lockdyn::call(m_delegate, "verify", code);
        return;
    }
    if (m_busy || lockedOut())
        return;
    if (recordSet()) {
        // The device passcode record: verified (on a worker thread) and rate limited by core Passcode,
        // our own counters follow its answer.
        auto *pc = Passcode::instance();
        if (pc->retryAfter() > 0)
            return;
        m_busy = true;
        Q_EMIT busyChanged();
        auto conn = std::make_shared<QMetaObject::Connection>();
        *conn = connect(pc, &Passcode::verified, this, [this, conn](bool ok) {
            disconnect(*conn);
            finish(ok);
        });
        pc->verifyAsync(code);
        return;
    }
    m_busy = true;
    Q_EMIT busyChanged();

    if (m_backend == QLatin1String("mock")) {
        const bool ok = code == mockCode();
        // Answer asynchronously like the real backend does.
        QTimer::singleShot(0, this, [this, ok] { finish(ok); });
        return;
    }
#ifdef TESSERA_HAVE_PAM
    if (m_backend == QLatin1String("pam")) {
        const struct passwd *pw = getpwuid(getuid());
        const QString user = pw ? QString::fromLocal8Bit(pw->pw_name) : QString();
        QPointer<LockAuth> self(this);
        std::thread([self, user, code] {
            const bool ok = pamCheck(user, code);
            if (self)
                QMetaObject::invokeMethod(self.data(), [self, ok] { if (self) self->finish(ok); },
                                          Qt::QueuedConnection);
        }).detach();
        return;
    }
#endif
    QTimer::singleShot(0, this, [this] { finish(false); });
}

void LockAuth::pamNoDelay(int, unsigned, void *) {}

#ifdef TESSERA_HAVE_PAM
int LockAuth::pamConverse(int n, const struct pam_message **msg, struct pam_response **resp, void *data)
{
    if (n <= 0 || !msg || !resp || !data)
        return PAM_CONV_ERR;
    auto *reply = static_cast<struct pam_response *>(calloc(size_t(n), sizeof(struct pam_response)));
    if (!reply)
        return PAM_BUF_ERR;
    const QByteArray *code = static_cast<const QByteArray *>(data);
    for (int i = 0; i < n; ++i) {
        switch (msg[i]->msg_style) {
        case PAM_PROMPT_ECHO_OFF:
        case PAM_PROMPT_ECHO_ON:
            reply[i].resp = strdup(code->constData());
            if (!reply[i].resp) {
                for (int k = 0; k < i; ++k)
                    free(reply[k].resp);
                free(reply);
                return PAM_BUF_ERR;
            }
            break;
        case PAM_TEXT_INFO:
        case PAM_ERROR_MSG:
            break; // nothing to answer
        default:
            for (int k = 0; k < i; ++k)
                free(reply[k].resp);
            free(reply);
            return PAM_CONV_ERR;
        }
    }
    *resp = reply;
    return PAM_SUCCESS;
}

bool LockAuth::pamCheck(const QString &user, const QString &code)
{
    if (user.isEmpty())
        return false;
    QByteArray secret = code.toLocal8Bit();
    struct pam_conv conv = { &LockAuth::pamConverse, &secret };
    pam_handle_t *h = nullptr;
    const QByteArray u = user.toLocal8Bit();
    if (pam_start(kService, u.constData(), &conv, &h) != PAM_SUCCESS)
        return false;
#ifdef PAM_FAIL_DELAY
    // pam_unix waits ~2 s after a failure; the lock screen has its own delays (4.2).
    pam_set_item(h, PAM_FAIL_DELAY, reinterpret_cast<const void *>(&LockAuth::pamNoDelay));
#endif
    int rc = pam_authenticate(h, PAM_DISALLOW_NULL_AUTHTOK);
    if (rc == PAM_SUCCESS)
        rc = pam_acct_mgmt(h, 0);
    pam_end(h, rc);
    secret.fill('\0');
    return rc == PAM_SUCCESS;
}
#else
int LockAuth::pamConverse(int, const struct pam_message **, struct pam_response **, void *) { return -1; }
bool LockAuth::pamCheck(const QString &, const QString &) { return false; }
#endif
