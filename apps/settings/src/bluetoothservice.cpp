// SPDX-License-Identifier: GPL-3.0-or-later
#include "bluetoothservice.h"

#include "common.h"

#include <QDBusArgument>
#include <QDBusMetaType>
#include <QDBusConnection>
#include <QDBusInterface>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QTimer>

using namespace settingsapp;

namespace {

// ---------------------------------------------------------------- mock

class MockBluetooth : public BluetoothBackend
{
public:
    MockBluetooth()
    {
        m_devs = {
            {QStringLiteral("AA:01"), QStringLiteral("Quiet Buds"), QStringLiteral("AA:BB:CC:00:00:01"), QStringLiteral("headphones"), true, true},
            {QStringLiteral("AA:02"), QStringLiteral("Car Audio"), QStringLiteral("AA:BB:CC:00:00:02"), QStringLiteral("other"), true, false},
            {QStringLiteral("AA:03"), QStringLiteral("Band 4"), QStringLiteral("AA:BB:CC:00:00:03"), QStringLiteral("watch"), true, false},
        };
        m_nearby = {
            {QStringLiteral("BB:01"), QStringLiteral("Desk Speaker"), QStringLiteral("AA:BB:CC:00:01:01"), QStringLiteral("other"), false, false},
            {QStringLiteral("BB:02"), QStringLiteral("Keys K2"), QStringLiteral("AA:BB:CC:00:01:02"), QStringLiteral("keyboard"), false, false},
            {QStringLiteral("BB:03"), QStringLiteral("Living Room TV"), QStringLiteral("AA:BB:CC:00:01:03"), QStringLiteral("other"), false, false},
        };
    }
    bool available() const override { return true; }
    bool enabled() const override { return m_on; }
    void setEnabled(bool on) override
    {
        m_on = on;
        if (!on) {
            m_disc = false;
            for (auto &d : m_devs)
                d.connected = false;
        }
        Q_EMIT changed();
    }
    bool discovering() const override { return m_disc; }
    void setDiscovering(bool on) override
    {
        if (on && !m_on)
            return;
        m_disc = on;
        Q_EMIT changed();
    }
    QList<BtDevice> devices() const override
    {
        if (!m_on)
            return {};
        QList<BtDevice> out = m_devs;
        if (m_disc)
            out += m_nearby;
        return out;
    }
    void pair(const QString &id) override
    {
        QTimer::singleShot(500, this, [this, id] {
            for (int i = 0; i < m_nearby.size(); ++i) {
                if (m_nearby[i].id != id)
                    continue;
                BtDevice d = m_nearby.takeAt(i);
                d.paired = true;
                d.connected = true;
                m_devs << d;
                Q_EMIT changed();
                Q_EMIT actionFinished(id, QStringLiteral("pair"), true, QString());
                return;
            }
            Q_EMIT actionFinished(id, QStringLiteral("pair"), false, QStringLiteral("Device not found"));
        });
    }
    void connectDevice(const QString &id) override
    {
        QTimer::singleShot(350, this, [this, id] {
            for (auto &d : m_devs)
                if (d.id == id)
                    d.connected = true;
            Q_EMIT changed();
            Q_EMIT actionFinished(id, QStringLiteral("connect"), true, QString());
        });
    }
    void disconnectDevice(const QString &id) override
    {
        for (auto &d : m_devs)
            if (d.id == id)
                d.connected = false;
        Q_EMIT changed();
    }
    void unpair(const QString &id) override
    {
        for (int i = 0; i < m_devs.size(); ++i)
            if (m_devs[i].id == id) {
                BtDevice d = m_devs.takeAt(i);
                d.paired = false;
                d.connected = false;
                m_nearby << d;
                break;
            }
        Q_EMIT changed();
    }
    bool discoverable() const override { return m_discoverable; }
    void setDiscoverable(bool on) override
    {
        m_discoverable = on;
        Q_EMIT changed();
    }

private:
    bool m_on = true;
    bool m_disc = false;
    bool m_discoverable = false;
    QList<BtDevice> m_devs;
    QList<BtDevice> m_nearby;
};

// ---------------------------------------------------------------- BlueZ over D-Bus

const QString kBluez = QStringLiteral("org.bluez");
const QString kAdapterIf = QStringLiteral("org.bluez.Adapter1");
const QString kDeviceIf = QStringLiteral("org.bluez.Device1");
const QString kPropsIf = QStringLiteral("org.freedesktop.DBus.Properties");

class BluezBackend : public BluetoothBackend
{
    Q_OBJECT
public:
    BluezBackend()
    {
        qDBusRegisterMetaType<QMap<QString, QVariantMap>>();
        qDBusRegisterMetaType<QMap<QDBusObjectPath, QMap<QString, QVariantMap>>>();
        QDBusConnection bus = QDBusConnection::systemBus();
        m_timer.setSingleShot(true);
        m_timer.setInterval(150);
        connect(&m_timer, &QTimer::timeout, this, [this] { refresh(); });
        if (!bus.isConnected())
            return;
        const auto hook = [&](const QString &iface, const QString &sig) {
            bus.connect(kBluez, QString(), iface, sig, this, SLOT(schedule()));
        };
        hook(QStringLiteral("org.freedesktop.DBus.ObjectManager"), QStringLiteral("InterfacesAdded"));
        hook(QStringLiteral("org.freedesktop.DBus.ObjectManager"), QStringLiteral("InterfacesRemoved"));
        bus.connect(kBluez, QString(), kPropsIf, QStringLiteral("PropertiesChanged"), this,
                    SLOT(onProps(QString,QVariantMap,QStringList)));
        refresh();
    }
    bool available() const override { return !m_adapter.isEmpty(); }
    bool enabled() const override { return m_powered; }
    void setEnabled(bool on) override
    {
        if (m_adapter.isEmpty())
            return;
        QDBusMessage m = QDBusMessage::createMethodCall(kBluez, m_adapter, kPropsIf, QStringLiteral("Set"));
        m << kAdapterIf << QStringLiteral("Powered") << QVariant::fromValue(QDBusVariant(on));
        auto *w = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(m), this);
        connect(w, &QDBusPendingCallWatcher::finished, this, [this, w, on] {
            w->deleteLater();
            // BlueZ answers NotReady to StartDiscovery until the adapter is powered: start on the Set reply.
            if (on && !w->isError()) {
                m_powered = true;
                startDiscoveryIfWanted();
            }
            schedule();
        });
    }
    bool discovering() const override { return m_discovering; }
    void setDiscovering(bool on) override
    {
        m_wantDiscovery = on;
        if (m_adapter.isEmpty() || (on && !m_powered))
            return;                       // started when the adapter powers up
        sendDiscovery(on);
    }
    void startDiscoveryIfWanted()
    {
        if (m_wantDiscovery && m_powered && !m_discovering)
            sendDiscovery(true);
    }
    void sendDiscovery(bool on)
    {
        QDBusMessage m = QDBusMessage::createMethodCall(kBluez, m_adapter, kAdapterIf,
                                                         on ? QStringLiteral("StartDiscovery") : QStringLiteral("StopDiscovery"));
        QDBusConnection::systemBus().asyncCall(m);
    }
    QList<BtDevice> devices() const override { return m_devs; }
    void pair(const QString &id) override { call(id, QStringLiteral("Pair"), QStringLiteral("pair"), true); }
    void connectDevice(const QString &id) override { call(id, QStringLiteral("Connect"), QStringLiteral("connect"), false); }
    void disconnectDevice(const QString &id) override { call(id, QStringLiteral("Disconnect"), QStringLiteral("disconnect"), false); }
    void unpair(const QString &id) override
    {
        if (m_adapter.isEmpty())
            return;
        QDBusMessage m = QDBusMessage::createMethodCall(kBluez, m_adapter, kAdapterIf, QStringLiteral("RemoveDevice"));
        m << QVariant::fromValue(QDBusObjectPath(id));
        QDBusConnection::systemBus().asyncCall(m);
    }
    bool discoverable() const override { return m_discoverable; }
    void setDiscoverable(bool on) override
    {
        m_wantDiscoverable = on;
        applyDiscoverable();
    }
    void applyDiscoverable()
    {
        if (m_adapter.isEmpty())
            return;                       // applied once the adapter shows up
        if (m_wantDiscoverable)           // 0 = no timeout: we switch it off ourselves when the page closes
            setProp(m_adapter, kAdapterIf, QStringLiteral("DiscoverableTimeout"), QVariant::fromValue(quint32(0)));
        setProp(m_adapter, kAdapterIf, QStringLiteral("Discoverable"), m_wantDiscoverable);
        m_discoverable = m_wantDiscoverable;
        Q_EMIT changed();
    }

public Q_SLOTS:
    void schedule() { m_timer.start(); }
    void onProps(const QString &, const QVariantMap &changed, const QStringList &invalidated)
    {
        if (!bluezChangeIsNoise(changed, invalidated))
            schedule();
    }

private:
    void setProp(const QString &path, const QString &iface, const QString &name, const QVariant &v)
    {
        if (path.isEmpty())
            return;
        QDBusMessage m = QDBusMessage::createMethodCall(kBluez, path, kPropsIf, QStringLiteral("Set"));
        m << iface << name << QVariant::fromValue(QDBusVariant(v));
        QDBusConnection::systemBus().asyncCall(m);
    }
    void call(const QString &id, const QString &method, const QString &action, bool thenConnect)
    {
        QDBusMessage m = QDBusMessage::createMethodCall(kBluez, id, kDeviceIf, method);
        auto *w = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(m, 60000), this);
        connect(w, &QDBusPendingCallWatcher::finished, this, [this, w, id, action, thenConnect] {
            w->deleteLater();
            const bool ok = !w->isError();
            if (ok && thenConnect) {
                // Trusted lets headsets and keyboards reconnect on their own later.
                setProp(id, kDeviceIf, QStringLiteral("Trusted"), true);
                connectDevice(id);
            }
            Q_EMIT actionFinished(id, action, ok, ok ? QString() : QStringLiteral("Could not complete"));
            schedule();
        });
    }
    void refresh()
    {
        QDBusMessage m = QDBusMessage::createMethodCall(kBluez, QStringLiteral("/"), QStringLiteral("org.freedesktop.DBus.ObjectManager"),
                                                         QStringLiteral("GetManagedObjects"));
        auto *w = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(m), this);
        connect(w, &QDBusPendingCallWatcher::finished, this, [this, w] {
            w->deleteLater();
            QDBusPendingReply<QMap<QDBusObjectPath, QMap<QString, QVariantMap>>> r = *w;
            if (r.isError())
                return;
            QString adapter;
            bool powered = false, disc = false;
            QList<BtDevice> devs;
            const auto objs = r.value();
            for (auto it = objs.constBegin(); it != objs.constEnd(); ++it) {
                const QString path = it.key().path();
                if (it.value().contains(kAdapterIf) && adapter.isEmpty()) {
                    adapter = path;
                    powered = it.value().value(kAdapterIf).value(QStringLiteral("Powered")).toBool();
                    disc = it.value().value(kAdapterIf).value(QStringLiteral("Discovering")).toBool();
                    m_discoverable = it.value().value(kAdapterIf).value(QStringLiteral("Discoverable")).toBool();
                }
                if (it.value().contains(kDeviceIf)) {
                    const QVariantMap p = it.value().value(kDeviceIf);
                    BtDevice d;
                    d.id = path;
                    d.address = p.value(QStringLiteral("Address")).toString();
                    d.name = p.value(QStringLiteral("Alias")).toString();
                    if (d.name.isEmpty() || d.name == QString(d.address).replace(QLatin1Char(':'), QLatin1Char('-')))
                        continue; // unnamed advertisers are noise
                    d.address = p.value(QStringLiteral("Address")).toString();
                    d.paired = p.value(QStringLiteral("Paired")).toBool();
                    d.connected = p.value(QStringLiteral("Connected")).toBool();
                    const QString icon = p.value(QStringLiteral("Icon")).toString();
                    d.kind = icon.contains(QLatin1String("headset")) || icon.contains(QLatin1String("headphones")) ? QStringLiteral("headphones")
                        : icon.contains(QLatin1String("phone"))    ? QStringLiteral("phone")
                        : icon.contains(QLatin1String("computer")) ? QStringLiteral("computer")
                        : icon.contains(QLatin1String("keyboard")) ? QStringLiteral("keyboard")
                                                                   : QStringLiteral("other");
                    devs << d;
                }
            }
            const bool wasPowered = m_powered;
            const bool adapterAppeared = m_adapter.isEmpty() && !adapter.isEmpty();
            m_adapter = adapter;
            m_powered = powered;
            m_discovering = disc;
            m_devs = devs;
            if (powered && !wasPowered)
                startDiscoveryIfWanted();
            if (adapterAppeared && m_wantDiscoverable != m_discoverable)
                applyDiscoverable();
            Q_EMIT changed();
        });
    }

    QString m_adapter;
    bool m_powered = false;
    bool m_discovering = false;
    bool m_wantDiscovery = false;
    bool m_discoverable = false;
    bool m_wantDiscoverable = false;
    QList<BtDevice> m_devs;
    QTimer m_timer;
};

} // namespace

namespace settingsapp {
bool bluezChangeIsNoise(const QVariantMap &changed, const QStringList &invalidated)
{
    static const QStringList noise = {QStringLiteral("RSSI"), QStringLiteral("TxPower"), QStringLiteral("ManufacturerData"),
                                      QStringLiteral("ServiceData"), QStringLiteral("AdvertisingFlags"), QStringLiteral("AdvertisingData")};
    if (changed.isEmpty() && invalidated.isEmpty())
        return false;
    for (auto it = changed.constBegin(); it != changed.constEnd(); ++it)
        if (!noise.contains(it.key()))
            return false;
    for (const QString &k : invalidated)
        if (!noise.contains(k))
            return false;
    return true;
}
std::unique_ptr<BluetoothBackend> makeMockBluetoothBackend() { return std::make_unique<MockBluetooth>(); }
std::unique_ptr<BluetoothBackend> makeBluezBackend() { return std::make_unique<BluezBackend>(); }
} // namespace settingsapp

BluetoothService::BluetoothService(QObject *parent)
    : QObject(parent)
    , m_b(mockMode() ? makeMockBluetoothBackend() : makeBluezBackend())
{
    init();
}

BluetoothService::BluetoothService(std::unique_ptr<BluetoothBackend> backend, QObject *parent)
    : QObject(parent)
    , m_b(std::move(backend))
{
    init();
}

void BluetoothService::init()
{
    m_b->setParent(this);
    connect(m_b.get(), &BluetoothBackend::changed, this, &BluetoothService::changed);
    connect(m_b.get(), &BluetoothBackend::actionFinished, this, [this](const QString &id, const QString &a, bool ok, const QString &e) {
        if (m_busy == id)
            m_busy.clear();
        Q_EMIT changed();
        Q_EMIT actionFinished(id, a, ok, e);
    });
}

void BluetoothService::setEnabled(bool on)
{
    m_b->setEnabled(on);
    if (on)
        m_b->setDiscovering(true);
}

void BluetoothService::pair(const QString &id)
{
    m_busy = id;
    Q_EMIT changed();
    m_b->pair(id);
}

void BluetoothService::connectDevice(const QString &id)
{
    m_busy = id;
    Q_EMIT changed();
    m_b->connectDevice(id);
}

static QVariantMap toMap(const BtDevice &d)
{
    return {{QStringLiteral("id"), d.id},         {QStringLiteral("name"), d.name},     {QStringLiteral("address"), d.address},
            {QStringLiteral("kind"), d.kind},     {QStringLiteral("paired"), d.paired}, {QStringLiteral("connected"), d.connected}};
}

QVariantList BluetoothService::myDevices() const
{
    QVariantList out;
    for (const auto &d : m_b->devices())
        if (d.paired)
            out << toMap(d);
    return out;
}

QVariantList BluetoothService::otherDevices() const
{
    QVariantList out;
    for (const auto &d : m_b->devices())
        if (!d.paired)
            out << toMap(d);
    return out;
}

#include "bluetoothservice.moc"
