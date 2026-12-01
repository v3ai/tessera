// SPDX-License-Identifier: GPL-3.0-or-later
#include "lockauth.h"

#include "passcode.h"
#include "registry.h"
#include "session.h"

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

LockAuth *LockAuth::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

LockAuth::LockAuth(QObject *parent)
    : QObject(parent)
{
    auto *session = Session::instance();
    if (session->mock()) {
        m_backend = QStringLiteral("mock");
        m_passcodeSet = qEnvironmentVariableIntValue("TESSERA_MOCK_PASSCODE") != 0;
    } else {
#ifdef TESSERA_HAVE_PAM
        m_backend = pamServiceInstalled() ? QStringLiteral("pam") : QStringLiteral("unavailable");
#else
        m_backend = QStringLiteral("unavailable");
#endif
        if (m_backend == QLatin1String("pam")) {
            QSettings conf(configPath(), QSettings::IniFormat);
            m_passcodeSet = initialPasscodeSet(m_backend, conf.value(QStringLiteral("lock/passcode")));
            m_variableLength = true; // the code is the account password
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
    connect(pc, &Passcode::isSetChanged, this, [this] { Q_EMIT passcodeSetChanged(); Q_EMIT variableLengthChanged(); });
    connect(pc, &Passcode::lengthChanged, this, [this] { Q_EMIT passcodeSetChanged(); });
    Registry::instance()->registerObject(QStringLiteral("LockAuth"), this);
}

bool LockAuth::recordSet()
{
    return Passcode::instance()->isSet();
}

int LockAuth::digits() const
{
    return recordSet() ? Passcode::instance()->length() : 6;
}

bool LockAuth::variableLength() const
{
    return !recordSet() && m_variableLength;
}

bool LockAuth::passcodeSet() const
{
    return recordSet() || (m_passcodeSet && m_backend != QLatin1String("unavailable"));
}

void LockAuth::setPasscodeSet(bool on)
{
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
    if (failures < 5)
        return 0;
    static const int steps[] = { 30, 60, 300, 900, 3600 };
    return steps[qMin(failures - 5, 4)];
}

void LockAuth::setVariableLength(bool on)
{
    if (m_variableLength == on)
        return;
    m_variableLength = on;
    Q_EMIT variableLengthChanged();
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

bool LockAuth::lockedOut() const
{
    return m_lockoutEndMs > 0 && nowMs() < m_lockoutEndMs;
}

int LockAuth::lockoutRemaining() const
{
    if (!lockedOut())
        return 0;
    return int((m_lockoutEndMs - nowMs()) / 1000) + 1;
}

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
