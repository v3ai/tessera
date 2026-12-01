// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QByteArray>
#include <QString>
#include <QVariantList>
#include <QVariantMap>

// Turns Open-Meteo JSON into the plain maps the QML UI consumes. Times are "local wall clock
// milliseconds": the location's local date and time read as if it were UTC, so QML can use
// Date.getUTC*() to format them without any time zone database.
//
// Forecast map:
//   current  { temp feels humidity windKmh windDir windCompass gustKmh pressure precip code isDay
//              kind text uv visibilityKm pressureTrend (-1 falling, 0 steady, 1 rising) }
//   hourly   [ { t temp code isDay kind text pop uv visibilityKm feels humidity precip pressure
//                windKmh windDir gustKmh } ]                   (t = local wall clock ms; the metrics
//                                                               after pop may be null)
//   daily    [ { t min max code kind text pop precipSum sunrise sunset uvMax } ]
//   nowLocal (local wall clock ms of the observation), utcOffset (seconds), nowIndex (hourly index)
//   timezone, fetchedAt (UTC ms, set by the store)
namespace WeatherParser {

QVariantMap parseForecast(const QByteArray &json, QString *error);
// [ { id name region country lat lon } ]
QVariantList parseGeocoding(const QByteArray &json, QString *error);

qint64 parseLocalTime(const QString &text);      // "2026-11-30T14:00" or "2026-11-30" -> ms, -1 if invalid
QString locationId(double lat, double lon);      // "38.72,-9.14"

} // namespace WeatherParser
