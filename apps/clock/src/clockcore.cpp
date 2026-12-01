// SPDX-License-Identifier: GPL-3.0-or-later
#include "clockcore.h"
#include "clocklogic.h"

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QStandardPaths>
#include <QTimeZone>

static bool isMockEnv()
{
    return qEnvironmentVariable("TESSERA_MOCK") == QLatin1String("1") || qEnvironmentVariableIsSet("TESSERA_APP_SHOT");
}

static QString storePath()
{
    return QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/clock.json");
}

ClockCore::ClockCore(QObject *parent)
    : QObject(parent)
    , m_mock(isMockEnv())
{
    if (m_mock) {
        m_localZone = QStringLiteral("Europe/Berlin");
        m_use24h = false;
        auto city = [](const char *n, const char *z, const char *c) {
            return QVariantMap{{"name", QString::fromLatin1(n)}, {"zone", QString::fromLatin1(z)}, {"country", QString::fromLatin1(c)}};
        };
        m_mockCities = {city("New York", "America/New_York", "United States"),
                        city("London", "Europe/London", "United Kingdom"),
                        city("Tokyo", "Asia/Tokyo", "Japan"),
                        city("Sydney", "Australia/Sydney", "Australia"),
                        city("Los Angeles", "America/Los_Angeles", "United States")};
    } else {
        m_localZone = QString::fromUtf8(QTimeZone::systemTimeZoneId());
        const QString fmt = QLocale::system().timeFormat(QLocale::ShortFormat);
        m_use24h = !fmt.contains(QLatin1Char('a'), Qt::CaseInsensitive);
        m_timer.setInterval(200);
        connect(&m_timer, &QTimer::timeout, this, &ClockCore::tick);
        m_timer.start();
    }
}

qint64 ClockCore::now() const
{
    return m_mock ? kMockNow : QDateTime::currentMSecsSinceEpoch();
}

QVariantList ClockCore::cities() const
{
    return ClockLogic::cities();
}

QVariantMap ClockCore::zoneInfo(const QString &zone, qint64 ms) const
{
    return ClockLogic::zoneInfo(zone, ms, m_localZone);
}

qint64 ClockCore::nextFire(int hour, int minute, const QVariantList &days, qint64 fromMs) const
{
    return ClockLogic::nextFire(hour, minute, days, fromMs, m_localZone);
}

QString ClockCore::repeatLabel(const QVariantList &days) const
{
    return ClockLogic::repeatLabel(days);
}

QVariantList ClockCore::loadCities()
{
    if (m_mock)
        return m_mockCities;
    QFile f(storePath());
    if (!f.open(QIODevice::ReadOnly))
        return {};
    return QJsonDocument::fromJson(f.readAll()).object().value(QStringLiteral("cities")).toArray().toVariantList();
}

void ClockCore::saveCities(const QVariantList &cities)
{
    if (m_mock) {
        m_mockCities = cities;
        return;
    }
    writeKey(QStringLiteral("cities"), QJsonArray::fromVariantList(cities));
}

// Each writer re-reads the file and patches only its key.
void ClockCore::writeKey(const QString &key, const QJsonValue &value)
{
    QJsonObject root;
    QFile f(storePath());
    if (f.open(QIODevice::ReadOnly))
        root = QJsonDocument::fromJson(f.readAll()).object();
    f.close();
    if (value.isUndefined())
        root.remove(key);
    else
        root.insert(key, value);
    QDir().mkpath(QFileInfo(storePath()).absolutePath());
    if (f.open(QIODevice::WriteOnly | QIODevice::Truncate))
        f.write(QJsonDocument(root).toJson(QJsonDocument::Compact));
}

QVariantMap ClockCore::loadStopwatch() const
{
    QVariantMap s;
    if (m_mock) {
        s = m_mockStopwatch;
    } else {
        QFile f(storePath());
        if (f.open(QIODevice::ReadOnly))
            s = QJsonDocument::fromJson(f.readAll()).object().value(QStringLiteral("stopwatch")).toObject().toVariantMap();
    }
    return ClockLogic::normalizeStopwatch(s, QDateTime::currentMSecsSinceEpoch());
}

void ClockCore::saveStopwatch(const QVariantMap &state)
{
    const QVariantMap s = state.isEmpty() ? QVariantMap() : ClockLogic::normalizeStopwatch(state, QDateTime::currentMSecsSinceEpoch());
    if (m_mock) {
        m_mockStopwatch = s;
        return;
    }
    writeKey(QStringLiteral("stopwatch"), s.isEmpty() ? QJsonValue(QJsonValue::Undefined) : QJsonValue(QJsonObject::fromVariantMap(s)));
}
