// SPDX-License-Identifier: GPL-3.0-or-later
#include "kitdevice.h"

#include <QFile>
#include <QJSEngine>
#include <QJsonDocument>
#include <QJsonObject>

static const QStringList kPresenceKeys = {QStringLiteral("camera"), QStringLiteral("modem"), QStringLiteral("haptics"),
                                          QStringLiteral("ambientLight"), QStringLiteral("proximity"),
                                          QStringLiteral("accelerometer"), QStringLiteral("cutout")};

KitDevice *KitDevice::instance()
{
    static KitDevice *d = new KitDevice;
    return d;
}

KitDevice *KitDevice::create(QQmlEngine *, QJSEngine *)
{
    auto *d = instance();
    QJSEngine::setObjectOwnership(d, QJSEngine::CppOwnership);
    return d;
}

KitDevice::KitDevice(QObject *parent)
    : QObject(parent)
{
    QString caps = qEnvironmentVariable("TESSERA_CAPS");
    if (caps.isEmpty())
        caps = qEnvironmentVariable("TESSERA_FAKE_CAPS");
    m_caps = parseCaps(caps);
    QString tier = qEnvironmentVariable("TESSERA_TIER");
    if (tier.isEmpty())
        tier = m_caps.value(QStringLiteral("tier")).toString();
    if (tier == QLatin1String("lite") || tier == QLatin1String("minimal"))
        m_tier = tier;
    m_model = qEnvironmentVariable("TESSERA_DEVICE_MODEL");
}

void KitDevice::setTier(const QString &tier)
{
    if (tier == m_tier || (tier != QLatin1String("full") && tier != QLatin1String("lite") && tier != QLatin1String("minimal")))
        return;
    m_tier = tier;
    Q_EMIT changed();
}

void KitDevice::setFlag(const QString &key, bool on)
{
    if (flag(key) == on && m_caps.contains(key))
        return;
    m_caps.insert(key, on);
    Q_EMIT changed();
}

QVariantMap KitDevice::parseCaps(const QString &spec)
{
    QVariantMap out;
    const QStringList pieces = spec.split(QLatin1Char(','), Qt::SkipEmptyParts);
    for (const QString &piece : pieces) {
        const int eq = piece.indexOf(QLatin1Char('='));
        if (eq <= 0)
            continue;
        const QString key = piece.left(eq).trimmed();
        const QString v = piece.mid(eq + 1).trimmed();
        if (kPresenceKeys.contains(key))
            out.insert(key, !(v == QLatin1String("0") || v.compare(QLatin1String("false"), Qt::CaseInsensitive) == 0
                              || v.compare(QLatin1String("no"), Qt::CaseInsensitive) == 0));
        else
            out.insert(key, v);
    }
    return out;
}

QVariant KitDevice::tierDefault(const QString &key)
{
    static const QJsonObject all = [] {
        QFile f(QStringLiteral(":/tessera/kit/tiers.json"));
        return f.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(f.readAll()).object() : QJsonObject();
    }();
    const QJsonObject tier = all.value(instance()->tier()).toObject();
    const QJsonValue v = tier.value(key);
    return v.isUndefined() ? QVariant() : v.toVariant();
}
