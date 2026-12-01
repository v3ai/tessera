// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QByteArray>
#include <QtGlobal>

namespace settingsapp {

// Mock mode: deterministic data, no system services, nothing written to the user's config.
// Same rule as Tessera.Kit (TESSERA_MOCK=1, or a screenshot run).
inline bool mockMode()
{
    return qEnvironmentVariable("TESSERA_MOCK") == QLatin1String("1") || qEnvironmentVariableIsSet("TESSERA_APP_SHOT");
}

} // namespace settingsapp
