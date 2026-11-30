// SPDX-License-Identifier: GPL-3.0-or-later
#include "network.h"

#include "hardwarekeys.h"
#include "registry.h"

#include <QJSEngine>

static QVariantList mockAccessPoints()
{
    auto ap = [](const char *ssid, qreal s, bool sec, bool con) {
        return QVariantMap{{QStringLiteral("ssid"), QString::fromUtf8(ssid)}, {QStringLiteral("strength"), s},
                           {QStringLiteral("secured"), sec}, {QStringLiteral("connected"), con}};
    };
    return {ap("Home Network", 0.9, true, true), ap("Cafe Guest", 0.55, false, false), ap("Neighbour 5G", 0.3, true, false)};
}

Network *Network::instance()
{
    static Network *s = new Network;
    return s;
}

Network *Network::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

Network::Network(QObject *parent)
    : QObject(parent)
    , m_airplaneMode(false)
    , m_wifiEnabled(true)
    , m_wifiConnected(true)
    , m_wifiSsid(QStringLiteral("Home Network"))
    , m_wifiStrength(0.9)
    , m_cellularEnabled(true)
    , m_cellularConnected(false)
    , m_cellularStrength(0.75)
    , m_cellularTechnology(QStringLiteral("LTE"))
    , m_hotspotEnabled(false)
    , m_vpnActive(false)
    , m_accessPoints(mockAccessPoints())
{
    Registry::instance()->registerObject(QStringLiteral("Network"), this);
    // TODO(services): if (!Session::instance()->mock()) start the real backend.
}

bool Network::connectToNetwork(const QString &ssid, const QString &password)
{
    Q_UNUSED(password)
    // TODO(services): NetworkManagerQt activate/add connection.
    setProperty("wifiSsid", ssid);
    setProperty("wifiConnected", true);
    return true;
}

void Network::scan()
{
    // TODO(services): NetworkManager::WirelessDevice::requestScan()
}
