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
    m_info = QJsonDocument::fromJson(qEnvironmentVariable("TESSERA_DEVICE_INFO").toUtf8()).object().toVariantMap();
}

void KitDevice::setInfo(const QVariantMap &info)
{
    m_info = info;
    Q_EMIT changed();
}

QString KitDevice::profile() const
{
    const QString id = m_info.value(QStringLiteral("profile")).toString();
    if (id.isEmpty())
        return {};
    const QString source = m_info.value(QStringLiteral("profileSource")).toString();
    return source.isEmpty() ? id : id + QStringLiteral(" (") + source + QLatin1Char(')');
}

QString KitDevice::tierWhy() const
{
    const QString reason = m_info.value(QStringLiteral("tierReason")).toString();
    if (reason == QLatin1String("env"))
        return QStringLiteral("forced for testing (TESSERA_FAKE_CAPS)");
    if (reason == QLatin1String("profile"))
        return QStringLiteral("pinned by the device profile");
    if (reason.isEmpty())
        return QStringLiteral("not reported by the shell");
    return QStringLiteral("probe: ") + reason;   // "gpu high, 5632 MiB"
}

QString KitDevice::capabilityLabel(const QString &key)
{
    static const QHash<QString, QString> names = {
        {QStringLiteral("camera"), QStringLiteral("camera")},
        {QStringLiteral("modem"), QStringLiteral("modem")},
        {QStringLiteral("haptics"), QStringLiteral("vibration motor")},
        {QStringLiteral("ambientLight"), QStringLiteral("ambient light sensor")},
        {QStringLiteral("proximity"), QStringLiteral("proximity sensor")},
        {QStringLiteral("accelerometer"), QStringLiteral("accelerometer")},
        {QStringLiteral("cutout"), QStringLiteral("camera cutout")}};
    return names.value(key, key);
}

QStringList KitDevice::capabilityNames(bool present) const
{
    QStringList out;
    for (const QString &k : kPresenceKeys)
        if (flag(k) == present)
            out << capabilityLabel(k);
    return out;
}

QString KitDevice::report() const
{
    const QString big = bigCores();
    QStringList lines;
    lines << QStringLiteral("Profile: ") + (profile().isEmpty() ? QStringLiteral("unknown") : profile());
    lines << QStringLiteral("Tier: ") + m_tier + QStringLiteral(" (") + tierWhy() + QLatin1Char(')');
    lines << QStringLiteral("GPU: ") + (gpu().isEmpty() ? QStringLiteral("unknown") : gpu())
                 + (gpuClass().isEmpty() ? QString() : QStringLiteral(" (class ") + gpuClass() + QLatin1Char(')'));
    lines << QStringLiteral("RAM: ") + (ramMb() > 0 ? QString::number(ramMb()) + QStringLiteral(" MiB") : QStringLiteral("unknown"));
    lines << QStringLiteral("Big cores: ") + (big.isEmpty() ? QStringLiteral("none (one cluster or unknown)") : big);
    lines << QStringLiteral("Has: ") + (capabilities().isEmpty() ? QStringLiteral("none") : capabilities().join(QStringLiteral(", ")));
    lines << QStringLiteral("Missing: ") + (missingCapabilities().isEmpty() ? QStringLiteral("none") : missingCapabilities().join(QStringLiteral(", ")));
    return lines.join(QLatin1Char('\n'));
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
