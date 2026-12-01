// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QString>

// WMO weather interpretation codes (as used by Open-Meteo) mapped to a small set of
// condition kinds the UI draws, plus a plain-language description.
namespace WeatherCodes {

struct Condition {
    QString kind;  // clear | partly | cloudy | fog | drizzle | rain | heavyrain | sleet | snow | thunder
    QString text;
};

Condition describe(int code, bool isDay);

// Compass name ("N", "NE", ...) for a wind direction in degrees (where the wind comes from).
QString compassName(double degrees);

} // namespace WeatherCodes
