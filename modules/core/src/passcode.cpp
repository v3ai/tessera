// SPDX-License-Identifier: GPL-3.0-or-later
#include "passcode.h"

#include "settingsstore.h"

#include <QCryptographicHash>
#include <QFile>
#include <QJSEngine>
#include <QJsonDocument>
#include <QJsonObject>
#include <QPasswordDigestor>
#include <QRandomGenerator>
#include <QRegularExpression>

namespace {
constexpr int kIterations = 100000;
constexpr int kFreeAttempts = 5;
const QString kAlgo = QStringLiteral("pbkdf2-sha256");
const QString kLegacyAlgo = QStringLiteral("sha256-iter");

QByteArray derive(const QByteArray &salt, const QString &code, int iterations, const QString &algo)
{
    if (algo == kLegacyAlgo) {
        QByteArray h = salt + code.toUtf8();
        for (int i = 0; i < iterations; ++i)
            h = QCryptographicHash::hash(h + salt, QCryptographicHash::Sha256);
        return h;
    }
    return QPasswordDigestor::deriveKeyPbkdf2(QCryptographicHash::Sha256, code.toUtf8(), salt, iterations, 32);
}

bool validCode(const QString &code)
{
    static const QRegularExpression re(QStringLiteral("^[0-9]{4,12}$"));
    return re.match(code).hasMatch();
}

bool verifyObject(const QJsonObject &pc, const QString &code)
{
    if (pc.isEmpty() || !validCode(code))
        return false;
    const QByteArray salt = QByteArray::fromHex(pc.value(QStringLiteral("salt")).toString().toLatin1());
    const QByteArray hash = QByteArray::fromHex(pc.value(QStringLiteral("hash")).toString().toLatin1());
    const int it = pc.value(QStringLiteral("iterations")).toInt();
    const QString algo = pc.value(QStringLiteral("algo")).toString(kLegacyAlgo);
    return !hash.isEmpty() && it > 0 && derive(salt, code, it, algo) == hash;
}

int backoffSeconds(int failed)
{
    if (failed < kFreeAttempts)
        return 0;
    if (failed == kFreeAttempts)
        return 30;
    if (failed == kFreeAttempts + 1)
        return 60;
    return 300;
}
} // namespace

Passcode *Passcode::instance()
{
    static Passcode *p = new Passcode;
    return p;
}

Passcode *Passcode::create(QQmlEngine *, QJSEngine *)
{
    auto *p = instance();
    QJSEngine::setObjectOwnership(p, QJSEngine::CppOwnership);
    return p;
}

Passcode::Passcode(QObject *parent)
    : QObject(parent)
{
    m_wasSet = isSet();
    // The file may be edited by SetupStore or another process: follow it.
    connect(SettingsStore::instance(), &SettingsStore::changed, this, [this](const QString &key) {
        if (!key.isEmpty() && key != QLatin1String("passcode"))
            return;
        const bool now = isSet();
        if (now != m_wasSet) {
            m_wasSet = now;
            Q_EMIT isSetChanged();
        }
    });
}

bool Passcode::isSet() const
{
    return SettingsStore::instance()->contains(QStringLiteral("passcode.hash"));
}

int Passcode::length() const
{
    return SettingsStore::instance()->value(QStringLiteral("passcode.length"), 6).toInt();
}

int Passcode::retryAfter() const
{
    if (!m_lockedUntil.isValid())
        return 0;
    const qint64 ms = QDateTime::currentDateTime().msecsTo(m_lockedUntil);
    return ms <= 0 ? 0 : int((ms + 999) / 1000);
}

void Passcode::resetAttempts()
{
    if (m_failed == 0 && !m_lockedUntil.isValid())
        return;
    m_failed = 0;
    m_lockedUntil = QDateTime();
    Q_EMIT failedAttemptsChanged();
}

bool Passcode::set(const QString &code)
{
    if (!validCode(code))
        return false;
    QByteArray salt(16, 0);
    for (int i = 0; i < salt.size(); ++i)
        salt[i] = char(QRandomGenerator::system()->bounded(256));
    QJsonObject pc;
    pc[QStringLiteral("algo")] = kAlgo;
    pc[QStringLiteral("iterations")] = kIterations;
    pc[QStringLiteral("salt")] = QString::fromLatin1(salt.toHex());
    pc[QStringLiteral("hash")] = QString::fromLatin1(derive(salt, code, kIterations, kAlgo).toHex());
    pc[QStringLiteral("length")] = int(code.size());
    SettingsStore::instance()->setValue(QStringLiteral("passcode"), pc.toVariantMap());
    resetAttempts();
    return true;
}

bool Passcode::verify(const QString &code)
{
    if (!isSet() || retryAfter() > 0)
        return false;
    const QJsonObject pc = SettingsStore::instance()->document().value(QStringLiteral("passcode")).toObject();
    if (verifyObject(pc, code)) {
        resetAttempts();
        return true;
    }
    ++m_failed;
    const int wait = backoffSeconds(m_failed);
    m_lockedUntil = wait > 0 ? QDateTime::currentDateTime().addSecs(wait) : QDateTime();
    Q_EMIT failedAttemptsChanged();
    return false;
}

void Passcode::clear()
{
    SettingsStore::instance()->remove(QStringLiteral("passcode"));
    resetAttempts();
}

bool Passcode::verifyAt(const QString &path, const QString &code)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return false;
    return verifyObject(QJsonDocument::fromJson(f.readAll()).object().value(QStringLiteral("passcode")).toObject(),
                        code);
}
