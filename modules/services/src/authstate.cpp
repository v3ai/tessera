// SPDX-License-Identifier: GPL-3.0-or-later
#include "authstate.h"

#include "session.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QSaveFile>
#include <QStandardPaths>

#include <ctime>

namespace {
qint64 g_overrideMs = -1;
QString g_overrideBoot;

// Clocks that only mean something within one boot.
const char *const kBootClocks[] = {"lastPasscodeUnlockMs", "lastAnyUnlockMs", "lastFaceUnlockMs", "faceFailures"};

void dropBootClocks(QJsonObject &o)
{
    for (const char *k : kBootClocks)
        o.remove(QLatin1String(k));
}
} // namespace

namespace AuthClock {

qint64 nowMs()
{
    if (g_overrideMs >= 0)
        return g_overrideMs;
    timespec ts;
    clock_gettime(CLOCK_BOOTTIME, &ts);
    return qint64(ts.tv_sec) * 1000 + ts.tv_nsec / 1000000;
}

QString bootId()
{
    if (!g_overrideBoot.isEmpty())
        return g_overrideBoot;
    static const QString real = [] {
        QFile f(QStringLiteral("/proc/sys/kernel/random/boot_id"));
        return f.open(QIODevice::ReadOnly) ? QString::fromLatin1(f.readAll().trimmed()) : QString();
    }();
    return real;
}

void setOverride(qint64 ms, const QString &boot)
{
    g_overrideMs = ms;
    g_overrideBoot = boot;
}

bool overridden()
{
    return g_overrideMs >= 0 || !g_overrideBoot.isEmpty();
}

} // namespace AuthClock

AuthState *AuthState::instance()
{
    static AuthState *s = new AuthState;
    return s;
}

AuthState::AuthState(QObject *parent)
    : QObject(parent)
{
    m_path = defaultPath();
    load();
}

QString AuthState::defaultPath()
{
    if (Session::instance()->ephemeral())
        return QString();
    QString base = qEnvironmentVariable("XDG_STATE_HOME");
    if (base.isEmpty() || !QDir::isAbsolutePath(base))
        base = QDir::homePath() + QStringLiteral("/.local/state");
    return base + QStringLiteral("/tessera/auth-state.json");
}

void AuthState::setPath(const QString &path)
{
    m_path = path;
    m_data = QJsonObject();
    m_loadedBootId.clear();
    load();
    Q_EMIT changed();
}

void AuthState::load()
{
    m_existed = false;
    if (m_path.isEmpty())
        return;
    QFile f(m_path);
    if (!f.open(QIODevice::ReadOnly))
        return;
    m_existed = true;
    const QJsonDocument doc = QJsonDocument::fromJson(f.read(64 * 1024));
    if (doc.isObject())
        m_data = doc.object();
    else
        qWarning().noquote() << "services: ignoring unreadable" << m_path;
    m_loadedBootId = m_data.value(QStringLiteral("bootId")).toString();
    // Another boot: its unlock clocks are meaningless now (CLOCK_BOOTTIME restarted). The
    // lockout (failed + lockoutEndMs) stays; PasscodeAuth re-imposes the full step.
    if (!sameBoot())
        dropBootClocks(m_data);
}

bool AuthState::save() const
{
    if (m_path.isEmpty())
        return true;
    const QString dir = QFileInfo(m_path).absolutePath();
    if (!QDir().mkpath(dir))
        return false;
    QFile::setPermissions(dir, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    QSaveFile f(m_path);
    if (!f.open(QIODevice::WriteOnly))
        return false;
    f.setPermissions(QFile::ReadOwner | QFile::WriteOwner);
    f.write(QJsonDocument(m_data).toJson(QJsonDocument::Compact));
    if (!f.commit()) {
        qWarning().noquote() << "services: could not write" << m_path;
        return false;
    }
    return true;
}

QVariant AuthState::value(const QString &key, const QVariant &fallback) const
{
    const QJsonValue v = m_data.value(key);
    return v.isUndefined() || v.isNull() ? fallback : v.toVariant();
}

void AuthState::set(const QVariantMap &values)
{
    bool any = false;
    const QString boot = AuthClock::bootId();
    if (m_data.value(QStringLiteral("bootId")).toString() != boot) {
        dropBootClocks(m_data);
        m_data.insert(QStringLiteral("bootId"), boot);
        any = true;
    }
    for (auto it = values.begin(); it != values.end(); ++it) {
        const QJsonValue v = QJsonValue::fromVariant(it.value());
        if (m_data.value(it.key()) == v)
            continue;
        if (it.value().isNull() || !it.value().isValid())
            m_data.remove(it.key());
        else
            m_data.insert(it.key(), v);
        any = true;
    }
    if (!any)
        return;
    save();
    Q_EMIT changed();
}

void AuthState::clear()
{
    m_data = QJsonObject();
    m_loadedBootId.clear();
    save();
    Q_EMIT changed();
}

bool AuthState::sameBoot() const
{
    const QString saved = m_data.value(QStringLiteral("bootId")).toString();
    return !saved.isEmpty() && saved == AuthClock::bootId();
}
