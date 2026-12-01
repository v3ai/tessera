// SPDX-License-Identifier: GPL-3.0-or-later
#include "weatherparser.h"
#include "weathercodes.h"

#include <QDateTime>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QTimeZone>

namespace WeatherParser {

qint64 parseLocalTime(const QString &text)
{
    QDateTime dt = QDateTime::fromString(text, QStringLiteral("yyyy-MM-ddTHH:mm"));
    if (!dt.isValid())
        dt = QDateTime::fromString(text, QStringLiteral("yyyy-MM-dd"));
    if (!dt.isValid())
        return -1;
    dt.setTimeZone(QTimeZone::UTC);
    return dt.toMSecsSinceEpoch();
}

QString locationId(double lat, double lon)
{
    return QStringLiteral("%1,%2").arg(lat, 0, 'f', 2).arg(lon, 0, 'f', 2);
}

namespace {

QVariant num(const QJsonArray &a, int i)
{
    if (i < 0 || i >= a.size() || !a.at(i).isDouble())
        return {};
    return a.at(i).toDouble();
}

QVariant num(const QJsonObject &o, const char *key)
{
    const QJsonValue v = o.value(QLatin1String(key));
    if (!v.isDouble())
        return {};
    return v.toDouble();
}

QVariant orZero(const QVariant &v)
{
    return v.isValid() ? v : QVariant(0.0);
}

} // namespace

QVariantMap parseForecast(const QByteArray &json, QString *error)
{
    auto fail = [&](const QString &msg) {
        if (error)
            *error = msg;
        return QVariantMap();
    };
    QJsonParseError pe;
    const QJsonDocument doc = QJsonDocument::fromJson(json, &pe);
    if (pe.error != QJsonParseError::NoError || !doc.isObject())
        return fail(QStringLiteral("Unreadable forecast"));
    const QJsonObject root = doc.object();
    if (root.value(QLatin1String("error")).toBool())
        return fail(root.value(QLatin1String("reason")).toString(QStringLiteral("Forecast unavailable")));

    const QJsonObject cur = root.value(QLatin1String("current")).toObject();
    const QJsonObject hr = root.value(QLatin1String("hourly")).toObject();
    const QJsonObject dy = root.value(QLatin1String("daily")).toObject();
    const qint64 nowLocal = parseLocalTime(cur.value(QLatin1String("time")).toString());
    const QJsonArray ht = hr.value(QLatin1String("time")).toArray();
    const QJsonArray dt = dy.value(QLatin1String("time")).toArray();
    if (nowLocal < 0 || ht.isEmpty() || dt.isEmpty())
        return fail(QStringLiteral("Incomplete forecast"));

    const QJsonArray hTemp = hr.value(QLatin1String("temperature_2m")).toArray();
    const QJsonArray hCode = hr.value(QLatin1String("weather_code")).toArray();
    const QJsonArray hDay = hr.value(QLatin1String("is_day")).toArray();
    const QJsonArray hPop = hr.value(QLatin1String("precipitation_probability")).toArray();
    const QJsonArray hUv = hr.value(QLatin1String("uv_index")).toArray();
    const QJsonArray hVis = hr.value(QLatin1String("visibility")).toArray();
    const QJsonArray hFeels = hr.value(QLatin1String("apparent_temperature")).toArray();
    const QJsonArray hHum = hr.value(QLatin1String("relative_humidity_2m")).toArray();
    const QJsonArray hPrecip = hr.value(QLatin1String("precipitation")).toArray();
    const QJsonArray hPress = hr.value(QLatin1String("pressure_msl")).toArray();
    const QJsonArray hWind = hr.value(QLatin1String("wind_speed_10m")).toArray();
    const QJsonArray hWindDir = hr.value(QLatin1String("wind_direction_10m")).toArray();
    const QJsonArray hGust = hr.value(QLatin1String("wind_gusts_10m")).toArray();

    QVariantList hourly;
    int nowIndex = 0;
    for (int i = 0; i < ht.size(); ++i) {
        const qint64 t = parseLocalTime(ht.at(i).toString());
        if (t < 0)
            continue;
        if (t <= nowLocal)
            nowIndex = int(hourly.size());
        const int code = int(num(hCode, i).toDouble());
        const bool isDay = num(hDay, i).toInt() != 0;
        const auto c = WeatherCodes::describe(code, isDay);
        const QVariant vis = num(hVis, i);
        // Optional per-hour metrics (detail charts); missing ones stay invalid (null in QML).
        hourly.append(QVariantMap {
            { QStringLiteral("t"), t },
            { QStringLiteral("temp"), num(hTemp, i) },
            { QStringLiteral("code"), code },
            { QStringLiteral("isDay"), isDay },
            { QStringLiteral("kind"), c.kind },
            { QStringLiteral("text"), c.text },
            { QStringLiteral("pop"), orZero(num(hPop, i)) },
            { QStringLiteral("uv"), num(hUv, i) },
            { QStringLiteral("visibilityKm"), vis.isValid() ? QVariant(vis.toDouble() / 1000.0) : QVariant() },
            { QStringLiteral("feels"), num(hFeels, i) },
            { QStringLiteral("humidity"), num(hHum, i) },
            { QStringLiteral("precip"), num(hPrecip, i) },
            { QStringLiteral("pressure"), num(hPress, i) },
            { QStringLiteral("windKmh"), num(hWind, i) },
            { QStringLiteral("windDir"), num(hWindDir, i) },
            { QStringLiteral("gustKmh"), num(hGust, i) },
        });
    }
    if (hourly.isEmpty())
        return fail(QStringLiteral("Incomplete forecast"));

    const QJsonArray dMin = dy.value(QLatin1String("temperature_2m_min")).toArray();
    const QJsonArray dMax = dy.value(QLatin1String("temperature_2m_max")).toArray();
    const QJsonArray dCode = dy.value(QLatin1String("weather_code")).toArray();
    const QJsonArray dPop = dy.value(QLatin1String("precipitation_probability_max")).toArray();
    const QJsonArray dSum = dy.value(QLatin1String("precipitation_sum")).toArray();
    const QJsonArray dRise = dy.value(QLatin1String("sunrise")).toArray();
    const QJsonArray dSet = dy.value(QLatin1String("sunset")).toArray();
    const QJsonArray dUv = dy.value(QLatin1String("uv_index_max")).toArray();
    QVariantList daily;
    for (int i = 0; i < dt.size(); ++i) {
        const int code = int(num(dCode, i).toDouble());
        const auto c = WeatherCodes::describe(code, true);
        daily.append(QVariantMap {
            { QStringLiteral("t"), parseLocalTime(dt.at(i).toString()) },
            { QStringLiteral("min"), num(dMin, i) },
            { QStringLiteral("max"), num(dMax, i) },
            { QStringLiteral("code"), code },
            { QStringLiteral("kind"), c.kind },
            { QStringLiteral("text"), c.text },
            { QStringLiteral("pop"), orZero(num(dPop, i)) },
            { QStringLiteral("precipSum"), orZero(num(dSum, i)) },
            { QStringLiteral("sunrise"), parseLocalTime(dRise.at(i).toString()) },
            { QStringLiteral("sunset"), parseLocalTime(dSet.at(i).toString()) },
            { QStringLiteral("uvMax"), orZero(num(dUv, i)) },
        });
    }

    if (!num(cur, "temperature_2m").isValid())
        return fail(QStringLiteral("Incomplete forecast"));
    const int code = int(num(cur, "weather_code").toDouble());
    const bool isDay = num(cur, "is_day").toInt() != 0;
    const auto cc = WeatherCodes::describe(code, isDay);
    const double dir = num(cur, "wind_direction_10m").toDouble();
    const QVariant uv = num(hUv, nowIndex);
    const QVariant vis = num(hVis, nowIndex);
    const QVariant temp = num(cur, "temperature_2m");
    // Pressure trend over the last three hours: -1 falling, 0 steady, 1 rising.
    int trend = 0;
    if (nowIndex >= 3) {
        const QVariant p0 = num(hPress, nowIndex - 3), p1 = num(hPress, nowIndex);
        if (p0.isValid() && p1.isValid()) {
            const double d = p1.toDouble() - p0.toDouble();
            trend = d > 0.8 ? 1 : (d < -0.8 ? -1 : 0);
        }
    }
    QVariantMap current {
        { QStringLiteral("temp"), temp },
        { QStringLiteral("feels"), num(cur, "apparent_temperature").isValid() ? num(cur, "apparent_temperature") : temp },
        { QStringLiteral("humidity"), orZero(num(cur, "relative_humidity_2m")) },
        { QStringLiteral("windKmh"), orZero(num(cur, "wind_speed_10m")) },
        { QStringLiteral("windDir"), dir },
        { QStringLiteral("windCompass"), WeatherCodes::compassName(dir) },
        { QStringLiteral("gustKmh"), orZero(num(cur, "wind_gusts_10m")) },
        { QStringLiteral("pressure"), orZero(num(cur, "pressure_msl")) },
        { QStringLiteral("pressureTrend"), trend },
        { QStringLiteral("precip"), orZero(num(cur, "precipitation")) },
        { QStringLiteral("code"), code },
        { QStringLiteral("isDay"), isDay },
        { QStringLiteral("kind"), cc.kind },
        { QStringLiteral("text"), cc.text },
        { QStringLiteral("uv"), orZero(uv) },
        { QStringLiteral("visibilityKm"), vis.isValid() ? QVariant(vis.toDouble() / 1000.0) : QVariant(0.0) },
    };

    return QVariantMap {
        { QStringLiteral("current"), current },
        { QStringLiteral("hourly"), hourly },
        { QStringLiteral("daily"), daily },
        { QStringLiteral("nowLocal"), nowLocal },
        { QStringLiteral("nowIndex"), nowIndex },
        { QStringLiteral("utcOffset"), root.value(QLatin1String("utc_offset_seconds")).toInt() },
        { QStringLiteral("timezone"), root.value(QLatin1String("timezone")).toString() },
        { QStringLiteral("fetchedAt"), qint64(0) },
    };
}

QVariantList parseGeocoding(const QByteArray &json, QString *error)
{
    QJsonParseError pe;
    const QJsonDocument doc = QJsonDocument::fromJson(json, &pe);
    if (pe.error != QJsonParseError::NoError || !doc.isObject()) {
        if (error)
            *error = QStringLiteral("Unreadable search result");
        return {};
    }
    QVariantList out;
    const QJsonArray results = doc.object().value(QLatin1String("results")).toArray();   // absent when nothing matches
    for (const QJsonValue &v : results) {
        const QJsonObject o = v.toObject();
        if (!o.value(QLatin1String("latitude")).isDouble() || !o.value(QLatin1String("longitude")).isDouble())
            continue;
        const double lat = o.value(QLatin1String("latitude")).toDouble();
        const double lon = o.value(QLatin1String("longitude")).toDouble();
        out.append(QVariantMap {
            { QStringLiteral("id"), locationId(lat, lon) },
            { QStringLiteral("name"), o.value(QLatin1String("name")).toString() },
            { QStringLiteral("region"), o.value(QLatin1String("admin1")).toString() },
            { QStringLiteral("country"), o.value(QLatin1String("country")).toString() },
            { QStringLiteral("lat"), lat },
            { QStringLiteral("lon"), lon },
        });
    }
    return out;
}

} // namespace WeatherParser
