// SPDX-License-Identifier: GPL-3.0-or-later
#include "passcodeauth.h"

#include "authstate.h"
#include "passcode.h"
#include "registry.h"
#include "session.h"
#include "settingsstore.h"

#include <QFile>
#include <QFileInfo>
#include <QJSEngine>
#include <QProcess>
#include <QRegularExpression>
#include <QSettings>

#include <memory>
#include <thread>

#ifdef TESSERA_HAVE_PAM
#include "pamconv.h"
#include <pwd.h>
#include <security/pam_appl.h>
#include <unistd.h>
#endif

#ifndef TESSERA_LIBEXECDIR
#define TESSERA_LIBEXECDIR "/usr/libexec"
#endif

namespace {
const char kService[] = "tessera";
const QString kFormatKey = QStringLiteral("passcodeFormat");
const QString kEnabledKey = QStringLiteral("passcodeEnabled");
constexpr int kHelperTimeoutMs = 20000;

#ifdef TESSERA_HAVE_PAM
bool pamServiceInstalled()
{
    return QFile::exists(QStringLiteral("/etc/pam.d/%1").arg(QLatin1String(kService)))
        || QFile::exists(QStringLiteral("/usr/lib/pam.d/%1").arg(QLatin1String(kService)));
}
#endif

QString lockscreenConf()
{
    return Session::instance()->configDir() + QStringLiteral("/lockscreen.conf");
}

void wipe(QByteArray &b)
{
    b.fill('\0');
    b.clear();
}

QByteArray &pamConfDir()
{
    static QByteArray dir;
    return dir;
}
} // namespace

PasscodeAuth *PasscodeAuth::instance()
{
    static PasscodeAuth *s = new PasscodeAuth;
    return s;
}

PasscodeAuth *PasscodeAuth::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

PasscodeAuth::PasscodeAuth(QObject *parent)
    : QObject(parent)
{
    auto *session = Session::instance();
    if (session->mock()) {
        m_backend = QStringLiteral("mock");
        m_enabled = qEnvironmentVariableIntValue("TESSERA_MOCK_PASSCODE") != 0;
    } else {
#ifdef TESSERA_HAVE_PAM
        m_backend = pamServiceInstalled() ? QStringLiteral("pam") : QStringLiteral("unavailable");
#else
        m_backend = QStringLiteral("unavailable");
#endif
        migrate();
        m_enabled = initialEnabled(m_backend, SettingsStore::instance()->value(kEnabledKey));
        if (m_backend == QLatin1String("unavailable"))
            qWarning("services: PAM service \"%s\" unavailable (install packaging/pam.d/tessera to /etc/pam.d); "
                     "%s", kService, m_enabled ? "passcode requested but NOT enforced" : "passcode is not enforced");
    }
    loadState();

    m_tick.setInterval(500);
    // The lockout end has its own single-shot timer: QML hears about the expiry at the end
    // itself, not up to one 500 ms tick later.
    m_endTimer.setSingleShot(true);
    m_endTimer.setTimerType(Qt::PreciseTimer);
    auto onTick = [this] {
        if (!lockedOut()) {
            stopTick();
            if (m_lockoutEndMs != 0) { // expired: never re-impose it after a restart
                m_lockoutEndMs = 0;
                saveState();
            }
            Q_EMIT stateChanged();
        }
        Q_EMIT lockoutChanged();
    };
    connect(&m_tick, &QTimer::timeout, this, onTick);
    connect(&m_endTimer, &QTimer::timeout, this, onTick);

    // The legacy record (core Passcode) and the stored format can change from another process.
    auto *pc = Passcode::instance();
    connect(pc, &Passcode::isSetChanged, this, [this] {
        Q_EMIT formatChanged();
        Q_EMIT passcodeSetChanged();
        Q_EMIT stateChanged();
    });
    connect(pc, &Passcode::lengthChanged, this, &PasscodeAuth::formatChanged);
    connect(SettingsStore::instance(), &SettingsStore::changed, this, [this](const QString &key) {
        if (key.isEmpty() || key == kFormatKey) {
            Q_EMIT formatChanged();
            Q_EMIT stateChanged();
        }
        if ((key.isEmpty() || key == kEnabledKey) && m_backend == QLatin1String("pam")) {
            const bool on = initialEnabled(m_backend, SettingsStore::instance()->value(kEnabledKey));
            if (on != m_enabled) {
                m_enabled = on;
                Q_EMIT passcodeSetChanged();
                Q_EMIT stateChanged();
            }
        }
    });
    Registry::instance()->registerObject(QStringLiteral("PasscodeAuth"), this);
}

// ------------------------------------------------------------------ settings + state

bool PasscodeAuth::initialEnabled(const QString &backend, const QVariant &configured)
{
    // An explicit setting always wins; with nothing configured a usable PAM backend means the
    // device is protected by default (fail closed).
    if (configured.isValid() && !configured.isNull())
        return configured.toBool();
    return backend == QLatin1String("pam");
}

void PasscodeAuth::migrate()
{
    if (Session::instance()->ephemeral())
        return;
    const QString conf = lockscreenConf();
    if (!QFile::exists(conf))
        return;
    QSettings ini(conf, QSettings::IniFormat);
    auto *store = SettingsStore::instance();
    // lockscreen.conf [lock] passcode -> settings.json passcodeEnabled (once; then ignored).
    if (!store->contains(kEnabledKey) && ini.contains(QStringLiteral("lock/passcode")))
        store->setValue(kEnabledKey, ini.value(QStringLiteral("lock/passcode")).toBool());
    // lockscreen.conf [state] -> auth-state.json (once, when there is no state file yet).
    auto *st = AuthState::instance();
    if (!st->existedOnLoad() && !st->data().contains(QStringLiteral("failed"))
        && ini.contains(QStringLiteral("state/failed"))) {
        const int failed = qMax(0, ini.value(QStringLiteral("state/failed")).toInt());
        const qint64 rem = restoredRemainingMs(failed, 1.0, ini.value(QStringLiteral("state/bootId")).toString(),
                                               AuthClock::bootId(),
                                               ini.value(QStringLiteral("state/lockoutEndBoot")).toLongLong(),
                                               AuthClock::nowMs());
        st->set({{QStringLiteral("failed"), failed},
                 {QStringLiteral("lockoutEndMs"), rem > 0 ? AuthClock::nowMs() + rem : 0}});
    }
}

void PasscodeAuth::loadState()
{
    auto *st = AuthState::instance();
    m_failed = qMax(0, st->value(QStringLiteral("failed"), 0).toInt());
    const qint64 end = st->value(QStringLiteral("lockoutEndMs"), 0).toLongLong();
    // The boot id the file carried when read (FaceAuth may already have stamped the current one).
    const QString saved = st->loadedBootId();
    const qint64 now = AuthClock::nowMs();
    const qint64 rem = restoredRemainingMs(m_failed, m_lockoutScale, saved, AuthClock::bootId(), end, now);
    m_lockoutEndMs = rem > 0 ? now + rem : 0;
    if (m_failed > 0 || end != m_lockoutEndMs)
        saveState();
    if (lockedOut())
        startTick();
}

void PasscodeAuth::reloadState()
{
    stopTick();
    loadState();
    Q_EMIT failedAttemptsChanged();
    Q_EMIT lockoutChanged();
    Q_EMIT stateChanged();
}

void PasscodeAuth::saveState()
{
    AuthState::instance()->set({{QStringLiteral("failed"), m_failed},
                                {QStringLiteral("lockoutEndMs"), m_lockoutEndMs}});
}

int PasscodeAuth::lockoutSecondsFor(int failures)
{
    if (failures < 5)
        return 0;
    switch (failures) {
    case 5:
        return 60;
    case 6:
        return 300;
    case 7:
    case 8:
        return 900;
    default:
        return 3600;
    }
}

qint64 PasscodeAuth::restoredRemainingMs(int failed, qreal scale, const QString &savedBootId,
                                         const QString &currentBootId, qint64 savedEndMs, qint64 now)
{
    const qint64 maxMs = qint64(lockoutSecondsFor(failed) * scale * 1000);
    if (maxMs <= 0 || savedEndMs <= 0)
        return 0;
    if (!savedBootId.isEmpty() && savedBootId == currentBootId)
        return qBound<qint64>(0, savedEndMs - now, maxMs);
    return maxMs;
}

void PasscodeAuth::startTick()
{
    m_tick.start();
    m_endTimer.start(int(qMax<qint64>(1, m_lockoutEndMs - AuthClock::nowMs() + 1)));
}

void PasscodeAuth::stopTick()
{
    m_tick.stop();
    m_endTimer.stop();
}

bool PasscodeAuth::lockedOut() const
{
    return m_lockoutEndMs > 0 && AuthClock::nowMs() < m_lockoutEndMs;
}

int PasscodeAuth::lockoutRemaining() const
{
    if (!lockedOut())
        return 0;
    return int((m_lockoutEndMs - AuthClock::nowMs() + 999) / 1000);
}

void PasscodeAuth::setLockoutScale(qreal s)
{
    if (qFuzzyCompare(s, m_lockoutScale) || s <= 0)
        return;
    m_lockoutScale = s;
    Q_EMIT lockoutChanged();
}

void PasscodeAuth::reset()
{
    const bool had = m_failed != 0 || m_lockoutEndMs != 0;
    m_failed = 0;
    m_lockoutEndMs = 0;
    stopTick();
    saveState();
    if (had) {
        Q_EMIT failedAttemptsChanged();
        Q_EMIT lockoutChanged();
        Q_EMIT stateChanged();
    }
}

void PasscodeAuth::countFailure()
{
    ++m_failed;
    const qreal secs = lockoutSecondsFor(m_failed) * m_lockoutScale;
    if (secs > 0) {
        m_lockoutEndMs = AuthClock::nowMs() + qMax<qint64>(1, qint64(secs * 1000));
        startTick();
    }
    saveState();
    Q_EMIT failedAttemptsChanged();
    Q_EMIT lockoutChanged();
    Q_EMIT stateChanged();
}

// ------------------------------------------------------------------ enabled + format

bool PasscodeAuth::legacyRecord() const
{
    return Passcode::instance()->isSet();
}

bool PasscodeAuth::passcodeSet() const
{
    return legacyRecord() || (m_enabled && !unavailable());
}

void PasscodeAuth::setPasscodeSet(bool on)
{
    if (m_enabled == on)
        return;
    m_enabled = on;
    if (m_backend == QLatin1String("pam") && !Session::instance()->ephemeral())
        SettingsStore::instance()->setValue(kEnabledKey, on);
    Q_EMIT passcodeSetChanged();
    Q_EMIT stateChanged();
}

QVariantMap PasscodeAuth::storedFormat() const
{
    const QVariantMap f = SettingsStore::instance()->value(kFormatKey).toMap();
    const QString kind = f.value(QStringLiteral("kind")).toString();
    if (kind == QLatin1String("custom"))
        return f;
    if (kind == QLatin1String("digits")) {
        const int len = f.value(QStringLiteral("length")).toInt();
        if (len == 4 || len == 6)
            return f;
    }
    return {};
}

QString PasscodeAuth::kind() const
{
    if (legacyRecord())
        return QStringLiteral("digits");
    if (!m_sessionKind.isEmpty())
        return m_sessionKind;
    const QVariantMap f = storedFormat();
    return f.isEmpty() ? QStringLiteral("digits") : f.value(QStringLiteral("kind")).toString();
}

int PasscodeAuth::digits() const
{
    if (legacyRecord())
        return Passcode::instance()->length();
    if (!m_sessionKind.isEmpty())
        return m_sessionKind == QLatin1String("digits") ? m_sessionLength : 6;
    const QVariantMap f = storedFormat();
    if (f.value(QStringLiteral("kind")).toString() == QLatin1String("digits"))
        return f.value(QStringLiteral("length")).toInt();
    return 6;
}

bool PasscodeAuth::formatKnown() const
{
    if (legacyRecord())
        return true;
    if (!storedFormat().isEmpty())
        return true;
    // Mock: the code is 123456, so its format is known unless a test forgot it.
    return m_backend == QLatin1String("mock") && !m_formatForgotten;
}

void PasscodeAuth::setVariableLength(bool on)
{
    if (on == variableLength())
        return;
    setSessionFormat(on ? QStringLiteral("custom") : QString(), 6);
}

void PasscodeAuth::setSessionFormat(const QString &kind, int length)
{
    if (kind == QLatin1String("custom")) {
        m_sessionKind = kind;
    } else if (kind == QLatin1String("digits") && (length == 4 || length == 6)) {
        m_sessionKind = kind;
        m_sessionLength = length;
    } else {
        m_sessionKind.clear();
    }
    Q_EMIT formatChanged();
    Q_EMIT stateChanged();
}

void PasscodeAuth::storeFormat(const QString &kind, int length, bool learned)
{
    QVariantMap f{{QStringLiteral("kind"), kind}};
    if (kind == QLatin1String("digits"))
        f.insert(QStringLiteral("length"), length);
    if (learned)
        f.insert(QStringLiteral("learned"), true);
    m_formatForgotten = false;
    SettingsStore::instance()->setValue(kFormatKey, f);
    m_sessionKind.clear();
    Q_EMIT formatChanged();
    Q_EMIT stateChanged();
}

void PasscodeAuth::clearFormat()
{
    SettingsStore::instance()->remove(kFormatKey);
    m_formatForgotten = true;
    m_sessionKind.clear();
    Q_EMIT formatChanged();
    Q_EMIT stateChanged();
}

void PasscodeAuth::learnFormat(const QString &code)
{
    if (legacyRecord() || (formatKnown() && m_sessionKind.isEmpty()))
        return;
    static const QRegularExpression digitsOnly(QStringLiteral("^[0-9]+$"));
    if (!digitsOnly.match(code).hasMatch())
        return;
    const int len = int(code.size());
    if (len == 4 || len == 6)
        storeFormat(QStringLiteral("digits"), len, true);
    else
        storeFormat(QStringLiteral("custom"), 0, true);
}

bool PasscodeAuth::validNewCode(const QString &code, const QString &kind)
{
    static const QRegularExpression re(QStringLiteral("^[0-9]{4,32}$"));
    if (!re.match(code).hasMatch())
        return false;
    if (kind == QLatin1String("digits"))
        return code.size() == 4 || code.size() == 6;
    return kind == QLatin1String("custom");
}

void PasscodeAuth::setPamConfDirForTesting(const QString &dir)
{
    pamConfDir() = QFile::encodeName(dir);
}

void PasscodeAuth::setBackendForTesting(const QString &backend)
{
    if (backend.isEmpty() || backend == m_backend)
        return;
    m_backend = backend;
    Q_EMIT backendChanged();
    Q_EMIT passcodeSetChanged();
    Q_EMIT stateChanged();
}

// ------------------------------------------------------------------ verify

void PasscodeAuth::setBusy(bool b)
{
    if (m_busy == b)
        return;
    m_busy = b;
    Q_EMIT busyChanged();
}

void PasscodeAuth::verify(const QString &code)
{
    verifyWith(code, nullptr);
}

void PasscodeAuth::finishVerify(bool ok, const std::function<void(bool, bool)> &done)
{
    setBusy(false);
    if (ok)
        reset();
    else
        countFailure();
    Q_EMIT verified(ok);
    if (done)
        done(ok, true);
}

void PasscodeAuth::verifyWith(const QString &code, std::function<void(bool, bool)> done)
{
    if (m_busy || lockedOut()) {
        if (done)
            done(false, false);
        return;
    }
    if (legacyRecord()) {
        // The pbkdf2 record set by an older Settings / setup: verified on a worker thread and rate
        // limited by core Passcode; our counters follow its answer.
        auto *pc = Passcode::instance();
        if (pc->retryAfter() > 0) {
            if (done)
                done(false, false);
            return;
        }
        setBusy(true);
        auto conn = std::make_shared<QMetaObject::Connection>();
        *conn = connect(pc, &Passcode::verified, this, [this, conn, done](bool ok) {
            disconnect(*conn);
            finishVerify(ok, done);
        });
        pc->verifyAsync(code);
        return;
    }
    setBusy(true);
    if (m_backend == QLatin1String("mock")) {
        const bool ok = code == m_mockCode;
        QTimer::singleShot(0, this, [this, ok, done] { finishVerify(ok, done); });
        return;
    }
#ifdef TESSERA_HAVE_PAM
    if (m_backend == QLatin1String("pam")) {
        const struct passwd *pw = getpwuid(getuid());
        const QString user = pw ? QString::fromLocal8Bit(pw->pw_name) : QString();
        QPointer<PasscodeAuth> self(this);
        auto secret = std::make_shared<QByteArray>(code.toUtf8());
        std::thread([self, user, secret, done] {
            const bool ok = pamCheck(user, *secret);
            wipe(*secret);
            if (self)
                QMetaObject::invokeMethod(self.data(), [self, ok, done] {
                    if (self)
                        self->finishVerify(ok, done);
                }, Qt::QueuedConnection);
        }).detach();
        return;
    }
#endif
    QTimer::singleShot(0, this, [this, done] { finishVerify(false, done); });
}

// ------------------------------------------------------------------ change

QString PasscodeAuth::helperPath()
{
    const QString env = qEnvironmentVariable("TESSERA_CHAUTHTOK");
    if (!env.isEmpty())
        return env;
    return QStringLiteral(TESSERA_LIBEXECDIR "/tessera/tessera-chauthtok");
}

void PasscodeAuth::changeCode(const QString &oldCode, const QString &newCode, const QString &kind)
{
    changeCodeWith(oldCode, newCode, kind, nullptr);
}

void PasscodeAuth::changeCodeWith(const QString &oldCode, const QString &newCode, const QString &kind,
                                  std::function<void(bool, const QString &)> done)
{
    auto answer = [this, done](bool ok, const QString &error) {
        Q_EMIT changeFinished(ok, error);
        if (done)
            done(ok, error);
    };
    if (m_busy) {
        answer(false, QStringLiteral("busy"));
        return;
    }
    if (lockedOut()) {
        answer(false, QStringLiteral("delayed"));
        return;
    }
    if (!validNewCode(newCode, kind)) {
        answer(false, QStringLiteral("invalidNew"));
        return;
    }
    const int length = int(newCode.size());
    auto succeeded = [this, kind, length, answer] {
        storeFormat(kind, length, false);
        reset();
        if (legacyRecord())
            Passcode::instance()->clear(); // from now on only PAM (4.8)
        answer(true, QString());
    };

    if (m_backend == QLatin1String("mock")) {
        if (oldCode != m_mockCode) {
            countFailure();
            answer(false, QStringLiteral("wrongOld"));
            return;
        }
        m_mockCode = newCode;
        Q_EMIT mockCodeChanged();
        succeeded();
        return;
    }
    if (m_backend != QLatin1String("pam")) {
        answer(false, QStringLiteral("system"));
        return;
    }

    const QString helper = m_helperOverride.isEmpty() ? helperPath() : m_helperOverride;
    const QFileInfo fi(helper);
    if (!fi.exists() || !fi.isExecutable()) {
        qWarning().noquote() << "services: passcode helper missing:" << helper;
        answer(false, QStringLiteral("helperMissing"));
        return;
    }

    setBusy(true);
    auto *proc = new QProcess(this);
    m_helper = proc;
    proc->setProgram(helper);
    proc->setProcessChannelMode(QProcess::SeparateChannels);
    auto *timeout = new QTimer(proc);
    timeout->setSingleShot(true);
    auto finished = std::make_shared<bool>(false);
    auto finish = [this, proc, finished, succeeded, answer](int exitCode, bool crashed) {
        if (*finished)
            return;
        *finished = true;
        const QByteArray err = proc->readAllStandardError().trimmed();
        if (!err.isEmpty())
            qInfo().noquote() << "services: tessera-chauthtok:" << QString::fromLocal8Bit(err);
        proc->deleteLater();
        setBusy(false);
        if (crashed) {
            answer(false, QStringLiteral("system"));
            return;
        }
        switch (exitCode) {
        case 0:
            succeeded();
            break;
        case 2:
            countFailure();
            answer(false, QStringLiteral("wrongOld"));
            break;
        case 3:
            answer(false, QStringLiteral("rejected"));
            break;
        default:
            answer(false, QStringLiteral("system"));
            break;
        }
    };
    connect(timeout, &QTimer::timeout, proc, [proc, finish] {
        qWarning("services: tessera-chauthtok timed out");
        proc->kill();
        finish(-1, true);
    });
    connect(proc, &QProcess::finished, this, [finish](int code, QProcess::ExitStatus st) {
        finish(code, st != QProcess::NormalExit);
    });
    connect(proc, &QProcess::errorOccurred, this, [finish](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart)
            finish(-1, true);
    });
    proc->start(QIODevice::ReadWrite);
    timeout->start(kHelperTimeoutMs);
    QByteArray input = oldCode.toUtf8();
    input.append('\0');
    input.append(newCode.toUtf8());
    input.append('\0');
    proc->write(input);
    wipe(input);
    proc->closeWriteChannel();
}

// ------------------------------------------------------------------ PAM

#ifdef TESSERA_HAVE_PAM
int PasscodeAuth::pamConverse(int n, const struct pam_message **msg, struct pam_response **resp, void *data)
{
    return tessera_pam_converse(n, msg, resp, data);
}

void *PasscodeAuth::pamFailDelayCallback()
{
    return reinterpret_cast<void *>(&tessera_pam_no_delay);
}

bool PasscodeAuth::disablePamFailDelay(void *pamHandle)
{
    if (!pamHandle)
        return false;
    return pam_set_item(static_cast<pam_handle_t *>(pamHandle), PAM_FAIL_DELAY,
                        reinterpret_cast<const void *>(&tessera_pam_no_delay)) == PAM_SUCCESS;
}

bool PasscodeAuth::pamCheck(const QString &user, const QByteArray &code)
{
    if (user.isEmpty())
        return false;
    QByteArray secret = code;
    struct tessera_pam_secrets s = { secret.constData(), nullptr, 0, 0, nullptr };
    struct pam_conv conv = { &tessera_pam_converse, &s };
    pam_handle_t *h = nullptr;
    const QByteArray u = user.toLocal8Bit();
    const QByteArray confDir = pamConfDir();
#ifdef TESSERA_HAVE_PAM_START_CONFDIR
    const int started = confDir.isEmpty() ? pam_start(kService, u.constData(), &conv, &h)
                                          : pam_start_confdir(kService, u.constData(), &conv, confDir.constData(), &h);
#else
    const int started = pam_start(kService, u.constData(), &conv, &h);
#endif
    if (started != PAM_SUCCESS)
        return false;
    disablePamFailDelay(h); // no 2 s stall after a wrong code (4.2)
    int rc = pam_authenticate(h, PAM_DISALLOW_NULL_AUTHTOK);
    if (rc == PAM_SUCCESS)
        rc = pam_acct_mgmt(h, 0);
    pam_end(h, rc);
    wipe(secret);
    return rc == PAM_SUCCESS;
}
#else
int PasscodeAuth::pamConverse(int, const struct pam_message **, struct pam_response **, void *) { return -1; }
void *PasscodeAuth::pamFailDelayCallback() { return nullptr; }
bool PasscodeAuth::disablePamFailDelay(void *) { return false; }
bool PasscodeAuth::pamCheck(const QString &, const QByteArray &) { return false; }
#endif
