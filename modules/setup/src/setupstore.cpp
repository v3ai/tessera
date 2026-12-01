// SPDX-License-Identifier: GPL-3.0-or-later
#include "setupstore.h"
#include "registry.h"

#include "session.h"

#include <QCryptographicHash>
#include <QPasswordDigestor>
#include <QQmlEngine>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRandomGenerator>
#include <QRegularExpression>
#include <QSaveFile>

namespace {
constexpr int kIterations = 100000;
const QString kAlgo = QStringLiteral("pbkdf2-sha256");
const QString kLegacyAlgo = QStringLiteral("sha256-iter");

// PBKDF2-HMAC-SHA256. A 6 digit PIN has only 10^6 values, so this protects against casual
// access to settings.json only; the lock screen must add back-off for online guessing.
QByteArray derive(const QByteArray &salt, const QString &code, int iterations, const QString &algo = kAlgo)
{
    if (algo == kLegacyAlgo) { // files written by the first version
        QByteArray h = salt + code.toUtf8();
        for (int i = 0; i < iterations; ++i)
            h = QCryptographicHash::hash(h + salt, QCryptographicHash::Sha256);
        return h;
    }
    return QPasswordDigestor::deriveKeyPbkdf2(QCryptographicHash::Sha256, code.toUtf8(), salt, iterations, 32);
}

bool validCode(const QString &code)
{
    static const QRegularExpression re(QStringLiteral("^[0-9]{6}$"));
    return re.match(code).hasMatch();
}

QJsonObject readFile(const QString &path)
{
    QFile f(path);
    if (path.isEmpty() || !f.open(QIODevice::ReadOnly))
        return {};
    return QJsonDocument::fromJson(f.readAll()).object();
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
} // namespace

SetupStore::SetupStore(QObject *parent)
    : QObject(parent)
{
    if (!Session::instance()->ephemeral())
        m_path = Session::instance()->configDir() + QStringLiteral("/settings.json");
    reload();
}

void SetupStore::setPath(const QString &p)
{
    if (p == m_path)
        return;
    m_path = p;
    Q_EMIT pathChanged();
    reload();
}

void SetupStore::reload()
{
    const QJsonObject root = readFile(m_path);
    if (root.isEmpty())
        return;
    const QJsonObject s = root.value(QStringLiteral("setup")).toObject();
    auto str = [&](const char *k, QString &dst, void (SetupStore::*sig)()) {
        const QString v = s.value(QLatin1String(k)).toString();
        if (!v.isEmpty() && v != dst) {
            dst = v;
            Q_EMIT(this->*sig)();
        }
    };
    str("language", m_language, &SetupStore::languageChanged);
    str("region", m_region, &SetupStore::regionChanged);
    str("appearance", m_appearance, &SetupStore::appearanceChanged);
    if (s.contains(QStringLiteral("complete")) && s.value(QStringLiteral("complete")).toBool() != m_complete) {
        m_complete = !m_complete;
        Q_EMIT completeChanged();
    }
    const QJsonObject pc = root.value(QStringLiteral("passcode")).toObject();
    const bool has = !pc.value(QStringLiteral("hash")).toString().isEmpty();
    if (has) {
        m_salt = QByteArray::fromHex(pc.value(QStringLiteral("salt")).toString().toLatin1());
        m_hash = QByteArray::fromHex(pc.value(QStringLiteral("hash")).toString().toLatin1());
        m_iterations = pc.value(QStringLiteral("iterations")).toInt();
        m_algo = pc.value(QStringLiteral("algo")).toString(kLegacyAlgo);
    }
    if (has != m_passcodeSet) {
        m_passcodeSet = has;
        Q_EMIT passcodeSetChanged();
    }
}

void SetupStore::save()
{
    if (m_path.isEmpty())
        return;
    QJsonObject root = readFile(m_path);
    QJsonObject s = root.value(QStringLiteral("setup")).toObject();
    s[QStringLiteral("language")] = m_language;
    s[QStringLiteral("region")] = m_region;
    s[QStringLiteral("appearance")] = m_appearance;
    s[QStringLiteral("complete")] = m_complete;
    root[QStringLiteral("setup")] = s;
    // The "passcode" record is not ours any more (SU-1): never written, never removed here.
    QDir().mkpath(QFileInfo(m_path).absolutePath());
    QSaveFile f(m_path);
    if (!f.open(QIODevice::WriteOnly))
        return; // read-only config dir: stay in memory
    f.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner);
    f.write(QJsonDocument(root).toJson(QJsonDocument::Indented));
    f.commit();
}

void SetupStore::setLanguage(const QString &v)
{
    if (v == m_language)
        return;
    m_language = v;
    Q_EMIT languageChanged();
    save();
}

void SetupStore::setRegion(const QString &v)
{
    if (v == m_region)
        return;
    m_region = v;
    Q_EMIT regionChanged();
    save();
}

void SetupStore::setAppearance(const QString &v)
{
    if (v == m_appearance)
        return;
    m_appearance = v;
    Q_EMIT appearanceChanged();
    save();
}

void SetupStore::setComplete(bool v)
{
    if (v == m_complete)
        return;
    m_complete = v;
    Q_EMIT completeChanged();
    save();
}

bool SetupStore::setPasscode(const QString &code)
{
    if (!validCode(code))
        return false;
    QByteArray salt(16, 0);
    for (int i = 0; i < salt.size(); ++i)
        salt[i] = char(QRandomGenerator::system()->bounded(256));
    m_salt = salt;
    m_iterations = kIterations;
    m_algo = kAlgo;
    m_hash = derive(m_salt, code, m_iterations, m_algo);
    const bool changed = !m_passcodeSet;
    m_passcodeSet = true;
    if (changed)
        Q_EMIT passcodeSetChanged();
    return true;
}

bool SetupStore::verifyPasscode(const QString &code) const
{
    return m_passcodeSet && validCode(code) && derive(m_salt, code, m_iterations, m_algo) == m_hash;
}

void SetupStore::clearPasscode()
{
    if (!m_passcodeSet)
        return;
    m_passcodeSet = false;
    m_salt.clear();
    m_hash.clear();
    Q_EMIT passcodeSetChanged();
}

QObject *SetupStore::passcodeAuth() const
{
    if (m_authOverridden)
        return m_authOverride;
    // Looked up by name: services' PasscodeAuth may not exist in this build.
    if (QQmlEngine *engine = qmlEngine(this)) {
        if (QObject *o = engine->singletonInstance<QObject *>(QLatin1String("Tessera.Services"),
                                                              QLatin1String("PasscodeAuth")))
            return o;
    }
    return Registry::instance()->object(QStringLiteral("PasscodeAuth"));
}

void SetupStore::setPasscodeAuth(QObject *auth)
{
    if (m_authOverridden && m_authOverride == auth)
        return;
    m_authOverridden = auth != nullptr;
    m_authOverride = auth;
    Q_EMIT passcodeAuthChanged();
}

bool SetupStore::verifyAt(const QString &path, const QString &code)
{
    return verifyObject(readFile(path).value(QStringLiteral("passcode")).toObject(), code);
}

QVariantList SetupStore::languages() const
{
    static const char *const l[][2] = {
        {"en", "English"},  {"es", "Español"},   {"fr", "Français"},   {"de", "Deutsch"},
        {"it", "Italiano"}, {"pt", "Português"}, {"nl", "Nederlands"}, {"sv", "Svenska"},
        {"pl", "Polski"},   {"tr", "Türkçe"},    {"ru", "Русский"},    {"uk", "Українська"},
        {"hi", "हिन्दी"},     {"ja", "日本語"},      {"ko", "한국어"},       {"zh", "中文"},
    };
    QVariantList out;
    for (const auto &p : l)
        out << QVariantMap{{"code", QString::fromUtf8(p[0])}, {"name", QString::fromUtf8(p[1])}};
    return out;
}

QVariantList SetupStore::regions() const
{
    static const char *const l[][2] = {
        {"US", "United States"}, {"GB", "United Kingdom"}, {"CA", "Canada"},  {"AU", "Australia"},
        {"DE", "Germany"},       {"FR", "France"},         {"ES", "Spain"},   {"IT", "Italy"},
        {"NL", "Netherlands"},   {"SE", "Sweden"},         {"PL", "Poland"},  {"PT", "Portugal"},
        {"BR", "Brazil"},        {"MX", "Mexico"},         {"IN", "India"},   {"JP", "Japan"},
        {"KR", "South Korea"},   {"CN", "China"},          {"TR", "Türkiye"}, {"UA", "Ukraine"},
    };
    QVariantList out;
    for (const auto &p : l)
        out << QVariantMap{{"code", QString::fromUtf8(p[0])}, {"name", QString::fromUtf8(p[1])}};
    return out;
}
