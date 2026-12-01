// SPDX-License-Identifier: GPL-3.0-or-later
#include "passcodestore.h"

#include "prefsstore.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QJSEngine>
#include <QPasswordDigestor>
#include <QPointer>
#include <QRandomGenerator>
#include <QRegularExpression>
#include <QThreadPool>

namespace {
constexpr int kIterations = 100000;
constexpr int kFreeAttempts = 5;
const QString kAlgo = QStringLiteral("pbkdf2-sha256");
const QString kLegacyAlgo = QStringLiteral("sha256-iter");

const QString kBackoffKey = QStringLiteral("passcodeBackoff");
constexpr qint64 kMaxLockMs = 300 * 1000;

qint64 nowMs() { return QDateTime::currentMSecsSinceEpoch(); }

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

PasscodeStore *PasscodeStore::instance()
{
    static PasscodeStore *s = new PasscodeStore;
    return s;
}

PasscodeStore *PasscodeStore::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

PasscodeStore::PasscodeStore(QObject *parent)
    : QObject(parent)
{
    connect(PrefsStore::instance(), &PrefsStore::changed, this, &PasscodeStore::changed);
    reloadBackoff();
}

void PasscodeStore::reloadBackoff()
{
    const QJsonObject b = PrefsStore::instance()->document().value(kBackoffKey).toObject();
    m_failed = qMax(0, b.value(QStringLiteral("failed")).toInt());
    // A deadline further away than the longest back-off means the clock was set back: cap it.
    m_lockedUntilMs = qMin(qint64(b.value(QStringLiteral("until")).toDouble()), nowMs() + kMaxLockMs);
    if (m_lockedUntilMs <= nowMs())
        m_lockedUntilMs = 0;
    Q_EMIT retryAfterChanged();
}

void PasscodeStore::saveBackoff()
{
    if (m_failed == 0 && m_lockedUntilMs == 0) {
        PrefsStore::instance()->removeTopLevel(kBackoffKey);
        return;
    }
    QJsonObject b;
    b[QStringLiteral("failed")] = m_failed;
    b[QStringLiteral("until")] = double(m_lockedUntilMs);
    PrefsStore::instance()->writeTopLevel(kBackoffKey, b);
}

bool PasscodeStore::validCode(const QString &code) const
{
    static const QRegularExpression re(QStringLiteral("^[0-9]{4,12}$"));
    return re.match(code).hasMatch();
}

QJsonObject PasscodeStore::makeRecord(const QString &code, const QByteArray &saltIn)
{
    QByteArray salt = saltIn;
    if (salt.isEmpty()) {
        salt.resize(16);
        for (int i = 0; i < salt.size(); ++i)
            salt[i] = char(QRandomGenerator::system()->bounded(256));
    }
    QJsonObject pc;
    pc[QStringLiteral("algo")] = kAlgo;
    pc[QStringLiteral("iterations")] = kIterations;
    pc[QStringLiteral("salt")] = QString::fromLatin1(salt.toHex());
    pc[QStringLiteral("hash")] = QString::fromLatin1(derive(salt, code, kIterations, kAlgo).toHex());
    pc[QStringLiteral("length")] = int(code.size());
    return pc;
}

bool PasscodeStore::checkRecord(const QJsonObject &pc, const QString &code)
{
    if (pc.isEmpty() || code.isEmpty())
        return false;
    const QByteArray salt = QByteArray::fromHex(pc.value(QStringLiteral("salt")).toString().toLatin1());
    const QByteArray hash = QByteArray::fromHex(pc.value(QStringLiteral("hash")).toString().toLatin1());
    const int it = pc.value(QStringLiteral("iterations")).toInt();
    const QString algo = pc.value(QStringLiteral("algo")).toString(kLegacyAlgo);
    return !hash.isEmpty() && it > 0 && derive(salt, code, it, algo) == hash;
}

bool PasscodeStore::isSet() const
{
    return PrefsStore::instance()->document().value(QStringLiteral("passcode")).toObject().contains(QStringLiteral("hash"));
}

int PasscodeStore::length() const
{
    return PrefsStore::instance()->document().value(QStringLiteral("passcode")).toObject()
        .value(QStringLiteral("length")).toInt(6);
}

int PasscodeStore::retryAfter() const
{
    if (m_lockedUntilMs == 0)
        return 0;
    const qint64 ms = m_lockedUntilMs - nowMs();
    return ms <= 0 ? 0 : int((ms + 999) / 1000);
}

bool PasscodeStore::set(const QString &code)
{
    if (!validCode(code))
        return false;
    return store(makeRecord(code));
}

bool PasscodeStore::store(const QJsonObject &record)
{
    const bool ok = PrefsStore::instance()->writeTopLevel(QStringLiteral("passcode"), record);
    m_failed = 0;
    m_lockedUntilMs = 0;
    saveBackoff();
    Q_EMIT retryAfterChanged();
    Q_EMIT changed();
    return ok;
}

void PasscodeStore::setAsync(const QString &code)
{
    if (!validCode(code) || m_busy) {
        QMetaObject::invokeMethod(this, [this] { Q_EMIT setFinished(false); }, Qt::QueuedConnection);
        return;
    }
    m_busy = true;
    QPointer<PasscodeStore> self(this);
    QThreadPool::globalInstance()->start([self, code] {
        const QJsonObject rec = makeRecord(code);
        if (!self)
            return;
        QMetaObject::invokeMethod(
            self.data(),
            [self, rec] {
                if (!self)
                    return;
                self->m_busy = false;
                Q_EMIT self->setFinished(self->store(rec));
            },
            Qt::QueuedConnection);
    });
}

void PasscodeStore::clear()
{
    PrefsStore::instance()->removeTopLevel(QStringLiteral("passcode"));
    m_failed = 0;
    m_lockedUntilMs = 0;
    saveBackoff();
    Q_EMIT retryAfterChanged();
    Q_EMIT changed();
}

void PasscodeStore::applyResult(bool ok)
{
    if (ok) {
        m_failed = 0;
        m_lockedUntilMs = 0;
    } else {
        ++m_failed;
        const int s = backoffSeconds(m_failed);
        if (s > 0)
            m_lockedUntilMs = nowMs() + qint64(s) * 1000;
    }
    saveBackoff();
    Q_EMIT retryAfterChanged();
}

bool PasscodeStore::verifySync(const QString &code)
{
    if (!isSet() || retryAfter() > 0 || !validCode(code))
        return false;
    const bool ok = checkRecord(PrefsStore::instance()->document().value(QStringLiteral("passcode")).toObject(), code);
    applyResult(ok);
    return ok;
}

void PasscodeStore::verify(const QString &code)
{
    if (!isSet() || retryAfter() > 0 || m_busy || !validCode(code)) {
        QMetaObject::invokeMethod(this, [this] { Q_EMIT verified(false); }, Qt::QueuedConnection);
        return;
    }
    m_busy = true;
    const QJsonObject pc = PrefsStore::instance()->document().value(QStringLiteral("passcode")).toObject();
    QPointer<PasscodeStore> self(this);
    QThreadPool::globalInstance()->start([self, pc, code] {
        const bool ok = checkRecord(pc, code);
        if (!self)
            return;
        QMetaObject::invokeMethod(
            self.data(),
            [self, ok] {
                if (!self)
                    return;
                self->m_busy = false;
                self->applyResult(ok);
                Q_EMIT self->verified(ok);
            },
            Qt::QueuedConnection);
    });
}
