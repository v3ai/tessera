// SPDX-License-Identifier: GPL-3.0-or-later
#include "weathercodes.h"

#include <QCoreApplication>
#include <cmath>

namespace WeatherCodes {

Condition describe(int code, bool isDay)
{
    auto tr = [](const char *s) { return QCoreApplication::translate("Weather", s); };
    switch (code) {
    case 0:
        return { QStringLiteral("clear"), isDay ? tr("Sunny") : tr("Clear") };
    case 1:
        return { QStringLiteral("clear"), tr("Mostly clear") };
    case 2:
        return { QStringLiteral("partly"), tr("Partly cloudy") };
    case 3:
        return { QStringLiteral("cloudy"), tr("Overcast") };
    case 45:
        return { QStringLiteral("fog"), tr("Fog") };
    case 48:
        return { QStringLiteral("fog"), tr("Freezing fog") };
    case 51:
        return { QStringLiteral("drizzle"), tr("Light drizzle") };
    case 53:
        return { QStringLiteral("drizzle"), tr("Drizzle") };
    case 55:
        return { QStringLiteral("drizzle"), tr("Heavy drizzle") };
    case 56:
    case 57:
        return { QStringLiteral("sleet"), tr("Freezing drizzle") };
    case 61:
        return { QStringLiteral("rain"), tr("Light rain") };
    case 63:
        return { QStringLiteral("rain"), tr("Rain") };
    case 65:
        return { QStringLiteral("heavyrain"), tr("Heavy rain") };
    case 66:
    case 67:
        return { QStringLiteral("sleet"), tr("Freezing rain") };
    case 71:
        return { QStringLiteral("snow"), tr("Light snow") };
    case 73:
        return { QStringLiteral("snow"), tr("Snow") };
    case 75:
        return { QStringLiteral("snow"), tr("Heavy snow") };
    case 77:
        return { QStringLiteral("snow"), tr("Snow grains") };
    case 80:
        return { QStringLiteral("rain"), tr("Rain showers") };
    case 81:
        return { QStringLiteral("rain"), tr("Showers") };
    case 82:
        return { QStringLiteral("heavyrain"), tr("Violent showers") };
    case 85:
    case 86:
        return { QStringLiteral("snow"), tr("Snow showers") };
    case 95:
        return { QStringLiteral("thunder"), tr("Thunderstorm") };
    case 96:
    case 99:
        return { QStringLiteral("thunder"), tr("Thunderstorm with hail") };
    default:
        return { QStringLiteral("cloudy"), tr("Cloudy") };
    }
}

QString compassName(double degrees)
{
    static const char *names[] = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" };
    double d = std::fmod(degrees, 360.0);
    if (d < 0)
        d += 360.0;
    return QString::fromLatin1(names[int(std::floor((d + 22.5) / 45.0)) % 8]);
}

} // namespace WeatherCodes
