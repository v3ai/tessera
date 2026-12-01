// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QList>
#include <QObject>
#include <QString>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

#include <memory>

namespace settingsapp {

struct WifiNetwork {
    QString ssid;
    int strength = 0;        // 0..100
    bool secured = false;
    bool known = false;      // a saved profile exists
    bool connected = false;
    bool inRange = true;     // false: saved but not visible
};

// What the UI needs from a Wi-Fi stack. Implementations: MockWifiBackend (deterministic), NmWifiBackend
// (NetworkManager through NetworkManagerQt; only compiled when the library is present).
class WifiBackend : public QObject
{
    Q_OBJECT
public:
    using QObject::QObject;
    virtual bool available() const = 0;
    virtual bool enabled() const = 0;
    virtual void setEnabled(bool on) = 0;
    virtual bool scanning() const = 0;
    virtual void scan() = 0;
    virtual QList<WifiNetwork> networks() const = 0;
    // Result arrives as joinFinished(ssid, ok, error). An empty password re-uses the saved profile.
    virtual void join(const QString &ssid, const QString &password) = 0;
    virtual void disconnectFromNetwork() = 0;
    virtual void forget(const QString &ssid) = 0;
    // Network page: {configureIp, ipv4Address, subnetMask, router, configureDns, dns, autoJoin}. The address
    // values are filled for the current network only.
    virtual QVariantMap details(const QString &ssid) const = 0;
    virtual void setAutoJoin(const QString &ssid, bool on) = 0;
    // "Other...": a network that does not broadcast its name. An empty password means an open network.
    virtual void joinHidden(const QString &ssid, const QString &password) = 0;
Q_SIGNALS:
    void changed();
    void joinFinished(const QString &ssid, bool ok, const QString &error);
};

std::unique_ptr<WifiBackend> makeMockWifiBackend();
std::unique_ptr<WifiBackend> makeNmWifiBackend(); // nullptr when built without NetworkManagerQt

} // namespace settingsapp

class WifiService : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool available READ available NOTIFY changed)
    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY changed)
    Q_PROPERTY(bool scanning READ scanning NOTIFY changed)
    Q_PROPERTY(QVariantList networks READ networks NOTIFY changed)      // visible, strongest first
    Q_PROPERTY(QVariantList knownNetworks READ knownNetworks NOTIFY changed) // saved, out of range
    Q_PROPERTY(QVariantList known READ known NOTIFY changed)                 // every saved network, by name
    Q_PROPERTY(QString connectedSsid READ connectedSsid NOTIFY changed)
    Q_PROPERTY(QString joining READ joining NOTIFY changed)
    Q_PROPERTY(QString lastError READ lastError NOTIFY changed)

public:
    explicit WifiService(QObject *parent = nullptr);
    // Tests: inject a backend.
    explicit WifiService(std::unique_ptr<settingsapp::WifiBackend> backend, QObject *parent = nullptr);

    bool available() const { return m_b->available(); }
    bool enabled() const { return m_b->enabled(); }
    void setEnabled(bool on) { m_b->setEnabled(on); }
    bool scanning() const { return m_b->scanning(); }
    QVariantList networks() const;
    QVariantList knownNetworks() const;
    QVariantList known() const;
    QString connectedSsid() const;
    QString joining() const { return m_joining; }
    QString lastError() const { return m_error; }

    Q_INVOKABLE void scan() { m_b->scan(); }
    Q_INVOKABLE void join(const QString &ssid, const QString &password = QString());
    Q_INVOKABLE void disconnectFromNetwork() { m_b->disconnectFromNetwork(); }
    Q_INVOKABLE void forget(const QString &ssid) { m_b->forget(ssid); }
    Q_INVOKABLE QVariantMap details(const QString &ssid) const { return m_b->details(ssid); }
    Q_INVOKABLE void setAutoJoin(const QString &ssid, bool on) { m_b->setAutoJoin(ssid, on); }
    Q_INVOKABLE void joinHidden(const QString &ssid, const QString &password = QString());

Q_SIGNALS:
    void changed();
    void joinFinished(const QString &ssid, bool ok, const QString &error);

private:
    void init();
    std::unique_ptr<settingsapp::WifiBackend> m_b;
    QString m_joining;
    QString m_error;
};
