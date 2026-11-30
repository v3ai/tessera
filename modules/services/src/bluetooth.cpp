// SPDX-License-Identifier: GPL-3.0-or-later
#include "bluetooth.h"

#include "hardwarekeys.h"
#include "registry.h"

#include <QJSEngine>

static QVariantList mockDevices()
{
    auto dev = [](const char *name, const char *addr, const char *type, bool con) {
        return QVariantMap{{QStringLiteral("name"), QString::fromUtf8(name)}, {QStringLiteral("address"), QString::fromUtf8(addr)},
                           {QStringLiteral("type"), QString::fromUtf8(type)}, {QStringLiteral("paired"), true},
                           {QStringLiteral("connected"), con}};
    };
    return {dev("Earbuds", "00:11:22:33:44:55", "headphones", false), dev("Car Kit", "66:77:88:99:AA:BB", "car", false)};
}

Bluetooth *Bluetooth::instance()
{
    static Bluetooth *s = new Bluetooth;
    return s;
}

Bluetooth *Bluetooth::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

Bluetooth::Bluetooth(QObject *parent)
    : QObject(parent)
    , m_available(true)
    , m_enabled(true)
    , m_connected(false)
    , m_devices(mockDevices())
{
    Registry::instance()->registerObject(QStringLiteral("Bluetooth"), this);
    // TODO(services): if (!Session::instance()->mock()) start the real backend.
}

void Bluetooth::connectDevice(const QString &address)
{
    Q_UNUSED(address) // TODO(services): BluezQt::Device::connectToDevice()
}

void Bluetooth::disconnectDevice(const QString &address)
{
    Q_UNUSED(address) // TODO(services): BluezQt::Device::disconnectFromDevice()
}
