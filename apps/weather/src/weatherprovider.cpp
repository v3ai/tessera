// SPDX-License-Identifier: GPL-3.0-or-later
#include "weatherprovider.h"
#include "weathercodes.h"
#include "weatherparser.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QTimer>
#include <QTimeZone>
#include <QUrlQuery>
#include <QtMath>
#include <algorithm>

// ------------------------------------------------------------------ mock

const QList<MockProvider::City> &MockProvider::cities()
{
    static const QList<City> list = {
        { "Lisbon", "Lisbon", "Portugal", 38.72, -9.14, 0, 16, 7, 62, 14, 3.5, 445, 1040,
          { 0, 1, 2, 2, 61, 63, 3, 1, 0, 0 } },
        { "Reykjavik", "Capital Region", "Iceland", 64.15, -21.94, 0, -1, 4, 80, 28, 0.6, 665, 950,
          { 73, 71, 75, 3, 2, 73, 71, 3, 2, 1 } },
        { "Singapore", "Singapore", "Singapore", 1.29, 103.85, 8, 28, 5, 84, 11, 9, 420, 1150,
          { 95, 80, 81, 95, 2, 80, 3, 95, 81, 2 } },
        { "Oslo", "Oslo", "Norway", 59.91, 10.75, 1, 3, 4, 85, 16, 0.5, 500, 920,
          { 61, 63, 3, 3, 61, 2, 3, 71, 3, 61 } },
        { "Sydney", "New South Wales", "Australia", -33.87, 151.21, 11, 21, 6, 60, 18, 11, 340, 1195,
          { 0, 0, 1, 2, 0, 0, 2, 61, 80, 1 } },
        { "Tokyo", "Tokyo", "Japan", 35.68, 139.69, 9, 11, 7, 55, 12, 3, 390, 990,
          { 0, 1, 0, 3, 45, 0, 2, 0, 1, 0 } },
        { "Nairobi", "Nairobi", "Kenya", -1.29, 36.82, 3, 21, 9, 65, 13, 11, 380, 1110,
          { 2, 80, 81, 2, 3, 80, 2, 2, 81, 2 } },
        { "Denver", "Colorado", "United States", 39.74, -104.99, -7, 4, 14, 40, 20, 3, 430, 995,
          { 0, 1, 0, 2, 3, 71, 0, 0, 2, 1 } },
        { "Lima", "Lima", "Peru", -12.05, -77.04, -5, 21, 4, 78, 15, 10, 330, 1080,
          { 3, 3, 45, 3, 2, 3, 45, 3, 2, 3 } },
        { "Paris", "Ile-de-France", "France", 48.85, 2.35, 1, 6, 5, 80, 15, 1, 480, 1015,
          { 3, 45, 3, 61, 3, 2, 2, 61, 3, 3 } },
    };
    return list;
}

QVariantMap MockProvider::locationOf(const City &c)
{
    return {
        { QStringLiteral("id"), WeatherParser::locationId(c.lat, c.lon) },
        { QStringLiteral("name"), QString::fromUtf8(c.name) },
        { QStringLiteral("region"), QString::fromUtf8(c.region) },
        { QStringLiteral("country"), QString::fromUtf8(c.country) },
        { QStringLiteral("lat"), c.lat },
        { QStringLiteral("lon"), c.lon },
    };
}

namespace {

QString stamp(const QDateTime &t) { return t.toString(QStringLiteral("yyyy-MM-ddTHH:mm")); }

int popFor(const QString &kind, int i)
{
    int base = 5;
    if (kind == QLatin1String("clear"))
        base = 0;
    else if (kind == QLatin1String("partly"))
        base = 10;
    else if (kind == QLatin1String("cloudy"))
        base = 20;
    else if (kind == QLatin1String("fog"))
        base = 10;
    else if (kind == QLatin1String("drizzle"))
        base = 55;
    else if (kind == QLatin1String("rain"))
        base = 70;
    else if (kind == QLatin1String("heavyrain"))
        base = 90;
    else if (kind == QLatin1String("sleet"))
        base = 65;
    else if (kind == QLatin1String("snow"))
        base = 70;
    else if (kind == QLatin1String("thunder"))
        base = 85;
    const int jitter = ((i * 13) % 11) - 5;
    return qBound(0, (base + (base > 0 ? jitter : 0)) / 5 * 5, 100);
}

} // namespace

QByteArray MockProvider::forecastJson(const City &c)
{
    const qint64 nowLocal = kNowUtc + qint64(c.offsetHours) * 3600 * 1000;
    const QDateTime localNow = QDateTime::fromMSecsSinceEpoch(nowLocal, QTimeZone::UTC);
    const QDateTime midnight(localNow.date(), QTime(0, 0), QTimeZone::UTC);
    constexpr int kHours = 240;

    QJsonArray hTime, hTemp, hCode, hDay, hPop, hUv, hVis;
    QJsonArray hFeels, hHum, hPrecip, hPress, hWind, hWindDir, hGust;
    QList<double> temps;
    QList<int> pops;
    QList<double> uvs;
    for (int i = 0; i < kHours; ++i) {
        const int d = i / 24;
        const int h = i % 24;
        int code = c.codes[d];
        if (d > 0 && (i * 7) % 11 == 0)
            code = c.codes[d - 1];
        const auto cond = WeatherCodes::describe(code, true);
        const double temp = qRound((c.base + 0.5 * c.swing * qSin(2 * M_PI * (h - 9) / 24.0)
                                    + 2.2 * qSin(d * 1.1 + c.lat)) * 10.0) / 10.0;
        const int minutes = h * 60;
        const bool day = minutes >= c.sunrise && minutes < c.sunset;
        double uv = 0;
        if (day) {
            uv = c.uvPeak * qSin(M_PI * (minutes - c.sunrise) / double(c.sunset - c.sunrise));
            if (cond.kind != QLatin1String("clear") && cond.kind != QLatin1String("partly"))
                uv *= 0.3;
            uv = qRound(uv * 10.0) / 10.0;
        }
        const int pop = popFor(cond.kind, i);
        temps.append(temp);
        pops.append(pop);
        uvs.append(uv);
        hTime.append(stamp(midnight.addSecs(qint64(i) * 3600)));
        hTemp.append(temp);
        hCode.append(code);
        hDay.append(day ? 1 : 0);
        hPop.append(pop);
        hUv.append(uv);
        hVis.append(cond.kind == QLatin1String("fog") ? 800 : (pop >= 50 ? 8000 : 24000));
        const double windH = qRound((c.wind + 2 * qSin(i) + 3 * qSin(i / 7.0)) * 10.0) / 10.0;
        const int hum = qBound(20, int(c.humidity + 12 * qCos(2 * M_PI * (h - 4) / 24.0)), 100);
        const bool wetHour = pop >= 60;
        const double heavyH = cond.kind == QLatin1String("heavyrain") || cond.kind == QLatin1String("thunder") ? 2.5 : 0.6;
        hFeels.append(qRound((temp + (hum - 60) * 0.02 - windH * 0.15) * 10.0) / 10.0);
        hHum.append(hum);
        hPrecip.append(wetHour ? qRound(pop / 100.0 * heavyH * 10.0) / 10.0 : 0.0);
        hPress.append(qRound(((cond.kind == QLatin1String("clear") ? 1021.0 : 1004.0) + 3 * qSin(i / 9.0)) * 10.0) / 10.0);
        hWind.append(windH);
        hWindDir.append(int(qAbs(c.lat) * 7 + 200 + 20 * qSin(i / 5.0) + 360) % 360);
        hGust.append(qRound(windH * 16.0) / 10.0);
    }

    QJsonArray dTime, dCode, dMin, dMax, dRise, dSet, dUv, dPop, dSum;
    for (int d = 0; d < kHours / 24; ++d) {
        const auto first = temps.begin() + d * 24;
        const auto minmax = std::minmax_element(first, first + 24);
        const auto popMax = *std::max_element(pops.begin() + d * 24, pops.begin() + d * 24 + 24);
        const auto uvMax = *std::max_element(uvs.begin() + d * 24, uvs.begin() + d * 24 + 24);
        const QDateTime day = midnight.addDays(d);
        const QString kind = WeatherCodes::describe(c.codes[d], true).kind;
        const double heavy = kind == QLatin1String("heavyrain") || kind == QLatin1String("thunder") ? 12.0 : 4.0;
        dTime.append(day.toString(QStringLiteral("yyyy-MM-dd")));
        dCode.append(c.codes[d]);
        dMin.append(*minmax.first);
        dMax.append(*minmax.second);
        dRise.append(stamp(day.addSecs(c.sunrise * 60)));
        dSet.append(stamp(day.addSecs(c.sunset * 60)));
        dUv.append(uvMax);
        dPop.append(popMax);
        dSum.append(popMax >= 50 ? qRound(popMax / 100.0 * heavy * 10.0) / 10.0 : 0.0);
    }

    const int idx = localNow.time().hour();
    const double wind = c.wind + 2 * qSin(idx);
    const int code = c.codes[0];
    const QString kind = WeatherCodes::describe(code, true).kind;
    const double temp = temps.at(idx);
    QJsonObject current {
        { "time", stamp(midnight.addSecs(qint64(idx) * 3600)) },
        { "interval", 900 },
        { "temperature_2m", temp },
        { "relative_humidity_2m", c.humidity },
        { "apparent_temperature", qRound((temp + (c.humidity - 60) * 0.02 - wind * 0.15) * 10.0) / 10.0 },
        { "is_day", hDay.at(idx) },
        { "precipitation", pops.at(idx) >= 60 ? 0.6 : 0.0 },
        { "weather_code", code },
        { "pressure_msl", hPress.at(idx).toDouble() },
        { "wind_speed_10m", qRound(wind * 10.0) / 10.0 },
        { "wind_direction_10m", int(qAbs(c.lat) * 7 + 200) % 360 },
        { "wind_gusts_10m", qRound(wind * 16.0) / 10.0 },
    };

    QJsonObject root {
        { "latitude", c.lat },
        { "longitude", c.lon },
        { "utc_offset_seconds", c.offsetHours * 3600 },
        { "timezone", QStringLiteral("Mock/%1").arg(QString::fromUtf8(c.name)) },
        { "current", current },
        { "hourly", QJsonObject {
            { "time", hTime }, { "temperature_2m", hTemp }, { "weather_code", hCode }, { "is_day", hDay },
            { "precipitation_probability", hPop }, { "uv_index", hUv }, { "visibility", hVis },
            { "apparent_temperature", hFeels }, { "relative_humidity_2m", hHum }, { "precipitation", hPrecip },
            { "pressure_msl", hPress }, { "wind_speed_10m", hWind }, { "wind_direction_10m", hWindDir },
            { "wind_gusts_10m", hGust } } },
        { "daily", QJsonObject {
            { "time", dTime }, { "weather_code", dCode }, { "temperature_2m_min", dMin },
            { "temperature_2m_max", dMax }, { "sunrise", dRise }, { "sunset", dSet }, { "uv_index_max", dUv },
            { "precipitation_probability_max", dPop }, { "precipitation_sum", dSum } } },
    };
    return QJsonDocument(root).toJson(QJsonDocument::Compact);
}

MockProvider::MockProvider(QObject *parent)
    : WeatherProvider(parent)
{
}

qint64 MockProvider::nowMs() const
{
    return kNowUtc;
}

void MockProvider::fetchForecast(const QString &id, double lat, double lon)
{
    const City *found = nullptr;
    for (const City &c : cities()) {
        if (WeatherParser::locationId(c.lat, c.lon) == id) {
            found = &c;
            break;
        }
    }
    // Unknown place: borrow the first city's weather so the app still has something to show.
    const City &city = found ? *found : cities().first();
    Q_UNUSED(lat)
    Q_UNUSED(lon)
    QTimer::singleShot(m_delay, this, [this, id, &city] {
        QString err;
        const QVariantMap fc = WeatherParser::parseForecast(forecastJson(city), &err);
        if (fc.isEmpty())
            emit forecastFailed(id, err);
        else
            emit forecastReady(id, fc);
    });
}

void MockProvider::search(const QString &query)
{
    QTimer::singleShot(m_delay, this, [this, query] {
        QVariantList out;
        const QString q = query.trimmed();
        for (const City &c : cities()) {
            if (QString::fromUtf8(c.name).contains(q, Qt::CaseInsensitive)
                || QString::fromUtf8(c.country).contains(q, Qt::CaseInsensitive))
                out.append(locationOf(c));
        }
        emit searchReady(query, out);
    });
}

// ------------------------------------------------------------------ Open-Meteo

OpenMeteoProvider::OpenMeteoProvider(QObject *parent)
    : WeatherProvider(parent)
    , m_net(new QNetworkAccessManager(this))
{
    m_net->setTransferTimeout(15000);
}

QUrl OpenMeteoProvider::forecastUrl(double lat, double lon)
{
    QUrl url(QStringLiteral("https://api.open-meteo.com/v1/forecast"));
    QUrlQuery q;
    q.addQueryItem(QStringLiteral("latitude"), QString::number(lat, 'f', 4));
    q.addQueryItem(QStringLiteral("longitude"), QString::number(lon, 'f', 4));
    q.addQueryItem(QStringLiteral("current"),
                   QStringLiteral("temperature_2m,relative_humidity_2m,apparent_temperature,is_day,precipitation,"
                                  "weather_code,pressure_msl,wind_speed_10m,wind_direction_10m,wind_gusts_10m"));
    q.addQueryItem(QStringLiteral("hourly"),
                   QStringLiteral("temperature_2m,precipitation_probability,weather_code,is_day,uv_index,visibility,"
                                  "apparent_temperature,relative_humidity_2m,precipitation,pressure_msl,"
                                  "wind_speed_10m,wind_direction_10m,wind_gusts_10m"));
    q.addQueryItem(QStringLiteral("daily"),
                   QStringLiteral("weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,uv_index_max,"
                                  "precipitation_sum,precipitation_probability_max"));
    q.addQueryItem(QStringLiteral("timezone"), QStringLiteral("auto"));
    q.addQueryItem(QStringLiteral("forecast_days"), QStringLiteral("10"));
    q.addQueryItem(QStringLiteral("wind_speed_unit"), QStringLiteral("kmh"));
    url.setQuery(q);
    return url;
}

QUrl OpenMeteoProvider::geocodingUrl(const QString &query, int count)
{
    QUrl url(QStringLiteral("https://geocoding-api.open-meteo.com/v1/search"));
    QUrlQuery q;
    q.addQueryItem(QStringLiteral("name"), query);
    q.addQueryItem(QStringLiteral("count"), QString::number(count));
    q.addQueryItem(QStringLiteral("language"), QStringLiteral("en"));
    q.addQueryItem(QStringLiteral("format"), QStringLiteral("json"));
    url.setQuery(q);
    return url;
}

QString OpenMeteoProvider::errorText(QNetworkReply *reply)
{
    const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    if (status == 429)
        return QStringLiteral("The weather service is busy. Try again in a minute.");
    if (status >= 400)
        return QStringLiteral("The weather service returned an error (%1).").arg(status);
    return QStringLiteral("Can't reach the weather service.");
}

void OpenMeteoProvider::fetchForecast(const QString &id, double lat, double lon)
{
    if (auto *old = m_forecastReplies.value(id).data())
        old->abort();
    QNetworkRequest req(forecastUrl(lat, lon));
    req.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("tessera-weather"));
    QNetworkReply *reply = m_net->get(req);
    m_forecastReplies.insert(id, reply);
    connect(reply, &QNetworkReply::finished, this, [this, id, reply] {
        reply->deleteLater();
        if (m_forecastReplies.value(id) == reply)
            m_forecastReplies.remove(id);
        if (reply->error() == QNetworkReply::OperationCanceledError)
            return;
        if (reply->error() != QNetworkReply::NoError) {
            emit forecastFailed(id, errorText(reply));
            return;
        }
        QString err;
        const QVariantMap fc = WeatherParser::parseForecast(reply->readAll(), &err);
        if (fc.isEmpty())
            emit forecastFailed(id, err);
        else
            emit forecastReady(id, fc);
    });
}

void OpenMeteoProvider::search(const QString &query)
{
    if (m_searchReply)
        m_searchReply->abort();
    QNetworkRequest req(geocodingUrl(query));
    req.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("tessera-weather"));
    QNetworkReply *reply = m_net->get(req);
    m_searchReply = reply;
    connect(reply, &QNetworkReply::finished, this, [this, query, reply] {
        reply->deleteLater();
        if (reply->error() == QNetworkReply::OperationCanceledError)
            return;
        if (reply->error() != QNetworkReply::NoError) {
            emit searchFailed(query, errorText(reply));
            return;
        }
        QString err;
        const QVariantList results = WeatherParser::parseGeocoding(reply->readAll(), &err);
        if (!err.isEmpty())
            emit searchFailed(query, err);
        else
            emit searchReady(query, results);
    });
}
