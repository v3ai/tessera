// SPDX-License-Identifier: GPL-3.0-or-later
#include "lockauth.h"

#include "registry.h"
#include "session.h"

#include <QFile>
#include <QJSEngine>
#include <QPointer>
#include <QSettings>
#include <QTimeZone>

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
        if (!lockedOut())
            m_tick.stop();
        Q_EMIT lockoutChanged();
    });
    Registry::instance()->registerObject(QStringLiteral("LockAuth"), this);
}

bool LockAuth::passcodeSet() const
{
    return m_passcodeSet && m_backend != QLatin1String("unavailable");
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

bool LockAuth::lockedOut() const
{
    return m_lockoutEnd.isValid() && QDateTime::currentDateTimeUtc() < m_lockoutEnd;
}

int LockAuth::lockoutRemaining() const
{
    if (!lockedOut())
        return 0;
    return int(QDateTime::currentDateTimeUtc().msecsTo(m_lockoutEnd) / 1000) + 1;
}

void LockAuth::loadState()
{
    if (Session::instance()->ephemeral())
        return;
    QSettings conf(configPath(), QSettings::IniFormat);
    m_failed = qMax(0, conf.value(QStringLiteral("state/failed"), 0).toInt());
    const qint64 end = conf.value(QStringLiteral("state/lockoutEnd"), 0).toLongLong();
    if (end > 0)
        m_lockoutEnd = QDateTime::fromMSecsSinceEpoch(end, QTimeZone::UTC);
    if (lockedOut())
        m_tick.start();
}

void LockAuth::saveState() const
{
    if (m_backend != QLatin1String("pam") || Session::instance()->ephemeral())
        return;
    QSettings conf(configPath(), QSettings::IniFormat);
    conf.setValue(QStringLiteral("state/failed"), m_failed);
    conf.setValue(QStringLiteral("state/lockoutEnd"),
                  m_lockoutEnd.isValid() ? m_lockoutEnd.toMSecsSinceEpoch() : qint64(0));
}

void LockAuth::reset()
{
    m_failed = 0;
    m_lockoutEnd = QDateTime();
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
            m_lockoutEnd = QDateTime::currentDateTimeUtc().addMSecs(qint64(secs * 1000));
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
