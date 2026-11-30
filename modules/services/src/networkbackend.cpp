// SPDX-License-Identifier: GPL-3.0-or-later
#include "networkbackend.h"

#include <QTimer>

MockNetworkBackend::MockNetworkBackend(QObject *parent)
    : NetworkBackend(parent)
{
    auto ap = [](const char *ssid, qreal s, bool sec, bool known) {
        AccessPointInfo a;
        a.ssid = QString::fromUtf8(ssid);
        a.strength = s;
        a.secured = sec;
        a.known = known;
        return a;
    };
    m_visible = {ap("Home Network", 0.9, true, true), ap("Cafe Guest", 0.55, false, false), ap("Neighbour 5G", 0.3, true, false)};
    m_s.wifiAvailable = true;
    m_s.wifiEnabled = true;
    m_s.wifiConnected = true;
    m_s.wifiSsid = QStringLiteral("Home Network");
    m_s.wifiStrength = 0.9;
    m_s.cellularAvailable = true;
    m_s.wwanRadio = true;
    m_s.cellularData = true;
    m_s.cellularConnected = false;
    m_s.hotspotSsid = QStringLiteral("Tessera Hotspot");
    m_s.hotspotPassword = QStringLiteral("mock-hotspot-psk");
    refreshAps();
}

void MockNetworkBackend::refreshAps()
{
    m_s.accessPoints.clear();
    if (m_s.wifiEnabled) {
        for (AccessPointInfo a : std::as_const(m_visible)) {
            a.connected = m_s.wifiConnected && a.ssid == m_s.wifiSsid;
            m_s.accessPoints.append(a);
        }
    }
    if (m_s.wifiConnected) {
        for (const AccessPointInfo &a : std::as_const(m_s.accessPoints))
            if (a.connected)
                m_s.wifiStrength = a.strength;
    } else {
        m_s.wifiStrength = 0;
    }
    m_s.cellularConnected = m_s.wwanRadio && m_s.cellularData && !m_s.wifiConnected;
}

void MockNetworkBackend::setVisible(const QList<AccessPointInfo> &aps)
{
    m_visible = aps;
    refreshAps();
    Q_EMIT changed();
}

void MockNetworkBackend::setWifiEnabled(bool on)
{
    if (m_s.wifiEnabled == on)
        return;
    m_s.wifiEnabled = on;
    if (!on) {
        m_s.wifiConnected = false; // the ssid is remembered: autoconnect on re-enable
    } else {
        for (const AccessPointInfo &a : std::as_const(m_visible))
            if (a.known && a.ssid == m_s.wifiSsid)
                m_s.wifiConnected = true;
    }
    refreshAps();
    Q_EMIT changed();
}

void MockNetworkBackend::setWwanRadio(bool on)
{
    if (m_s.wwanRadio == on)
        return;
    m_s.wwanRadio = on;
    refreshAps();
    Q_EMIT changed();
}

void MockNetworkBackend::setCellularData(bool on)
{
    if (m_s.cellularData == on)
        return;
    m_s.cellularData = on;
    refreshAps();
    Q_EMIT changed();
}

void MockNetworkBackend::scan()
{
    ++m_scans;
    QTimer::singleShot(200, this, &NetworkBackend::scanFinished);
}

void MockNetworkBackend::connectWifi(const QString &ssid, const QString &password)
{
    if (!m_s.wifiEnabled) {
        Q_EMIT connectFinished(ssid, false, QStringLiteral("Wi-Fi is off"));
        return;
    }
    for (AccessPointInfo &a : m_visible) {
        if (a.ssid != ssid)
            continue;
        if (a.secured && !a.known) {
            const QString need = m_psk.value(ssid);
            if (password.isEmpty() || (!need.isEmpty() && need != password)) {
                Q_EMIT connectFinished(ssid, false, QStringLiteral("Incorrect password"));
                return;
            }
        }
        a.known = true;
        m_s.wifiConnected = true;
        m_s.wifiSsid = ssid;
        refreshAps();
        Q_EMIT changed();
        Q_EMIT connectFinished(ssid, true, QString());
        return;
    }
    Q_EMIT connectFinished(ssid, false, QStringLiteral("Network not found"));
}

void MockNetworkBackend::disconnectWifi()
{
    if (!m_s.wifiConnected)
        return;
    m_s.wifiConnected = false;
    refreshAps();
    Q_EMIT changed();
}

void MockNetworkBackend::forgetWifi(const QString &ssid)
{
    for (AccessPointInfo &a : m_visible)
        if (a.ssid == ssid)
            a.known = false;
    if (m_s.wifiConnected && m_s.wifiSsid == ssid)
        m_s.wifiConnected = false;
    if (m_s.wifiSsid == ssid)
        m_s.wifiSsid.clear();
    refreshAps();
    Q_EMIT changed();
}

void MockNetworkBackend::setHotspot(bool on)
{
    if (m_s.hotspotEnabled == on)
        return;
    m_s.hotspotEnabled = on;
    Q_EMIT changed();
}
