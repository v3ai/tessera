// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QVariant>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

// The phone an app runs on, as the shell found it (core DeviceCapabilities; docs/DEVICE.md). The shell
// hands it to every app it starts:
//   TESSERA_TIER=full|lite|minimal          performance tier (default settings, see tierDefault())
//   TESSERA_CAPS=camera=1,modem=0,...       hardware presence
//   TESSERA_DEVICE_MODEL="Phone Name"       the device profile's product name
// TESSERA_FAKE_CAPS (same syntax as TESSERA_CAPS, tests) is read when TESSERA_CAPS is absent. Without
// either (an app started outside the shell, mock runs) everything is present and the tier is "full".
// Apps use the has* flags to show "not available on this phone" instead of failing.
class KitDevice : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString tier READ tier WRITE setTier NOTIFY changed)
    Q_PROPERTY(QString model READ model CONSTANT)
    // Writable for tests (restore them afterwards).
    Q_PROPERTY(bool hasCamera READ hasCamera WRITE setHasCamera NOTIFY changed)
    Q_PROPERTY(bool hasModem READ hasModem WRITE setHasModem NOTIFY changed)
    Q_PROPERTY(bool hasHaptics READ hasHaptics WRITE setHasHaptics NOTIFY changed)
    Q_PROPERTY(bool hasAmbientLight READ hasAmbientLight WRITE setHasAmbientLight NOTIFY changed)
    Q_PROPERTY(bool hasProximity READ hasProximity NOTIFY changed)
    Q_PROPERTY(bool hasAccelerometer READ hasAccelerometer NOTIFY changed)

public:
    static KitDevice *instance();
    static KitDevice *create(QQmlEngine *, QJSEngine *);

    QString tier() const { return m_tier; }
    void setTier(const QString &tier);
    QString model() const { return m_model; }
    bool hasCamera() const { return flag(QStringLiteral("camera")); }
    bool hasModem() const { return flag(QStringLiteral("modem")); }
    bool hasHaptics() const { return flag(QStringLiteral("haptics")); }
    bool hasAmbientLight() const { return flag(QStringLiteral("ambientLight")); }
    bool hasProximity() const { return flag(QStringLiteral("proximity")); }
    bool hasAccelerometer() const { return flag(QStringLiteral("accelerometer")); }
    void setHasCamera(bool on) { setFlag(QStringLiteral("camera"), on); }
    void setHasModem(bool on) { setFlag(QStringLiteral("modem"), on); }
    void setHasHaptics(bool on) { setFlag(QStringLiteral("haptics"), on); }
    void setHasAmbientLight(bool on) { setFlag(QStringLiteral("ambientLight"), on); }

    // The default of a settings key (settings.json dotted keys, shell.conf plain keys) on this tier,
    // invalid when the tier does not set it. Same table as the shell (modules/core/assets/tiers.json).
    static QVariant tierDefault(const QString &key);
    // "a=1,b=0,gpu=x" -> map (bools as bool for the presence keys).
    static QVariantMap parseCaps(const QString &spec);

Q_SIGNALS:
    void changed();

private:
    explicit KitDevice(QObject *parent = nullptr);
    bool flag(const QString &key) const { return m_caps.value(key, true).toBool(); }
    void setFlag(const QString &key, bool on);

    QString m_tier = QStringLiteral("full");
    QString m_model;
    QVariantMap m_caps;
};
