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
//   TESSERA_DEVICE_INFO={json}              profile id, why the tier, GPU, RAM, big cores (Settings > About > Device)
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
    // What a bug report needs (TESSERA_DEVICE_INFO); "" / 0 when the shell did not say.
    Q_PROPERTY(QString profile READ profile NOTIFY changed)
    Q_PROPERTY(QString tierWhy READ tierWhy NOTIFY changed)
    Q_PROPERTY(QString gpu READ gpu NOTIFY changed)
    Q_PROPERTY(QString gpuClass READ gpuClass NOTIFY changed)
    Q_PROPERTY(int ramMb READ ramMb NOTIFY changed)
    Q_PROPERTY(QString bigCores READ bigCores NOTIFY changed)       // "6-7" style list, "" one cluster / unknown
    Q_PROPERTY(QStringList capabilities READ capabilities NOTIFY changed)   // names of the hardware this phone has
    Q_PROPERTY(QStringList missingCapabilities READ missingCapabilities NOTIFY changed)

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
    QString profile() const;
    // The tier and why: "pinned by the device profile", "forced for testing (TESSERA_FAKE_CAPS)" or
    // "probe: GPU class high, 5632 MiB RAM".
    QString tierWhy() const;
    QString gpu() const { return m_info.value(QStringLiteral("gpu")).toString(); }
    QString gpuClass() const { return m_info.value(QStringLiteral("gpuClass")).toString(); }
    int ramMb() const { return m_info.value(QStringLiteral("ramMb")).toInt(); }
    QString bigCores() const { return m_info.value(QStringLiteral("bigCores")).toString(); }
    Q_INVOKABLE bool hasCapability(const QString &key) const { return flag(key); }
    QStringList capabilities() const { return capabilityNames(true); }
    QStringList missingCapabilities() const { return capabilityNames(false); }
    // The facts above as plain text, for a bug report ("Profile: ...", one fact per line).
    Q_INVOKABLE QString report() const;
    // Replace TESSERA_DEVICE_INFO (tests).
    Q_INVOKABLE void setInfo(const QVariantMap &info);
    // Human names for the capability keys ("ambientLight" -> "ambient light sensor").
    Q_INVOKABLE static QString capabilityLabel(const QString &key);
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
    QStringList capabilityNames(bool present) const;

    QString m_tier = QStringLiteral("full");
    QString m_model;
    QVariantMap m_caps;
    QVariantMap m_info;
};
