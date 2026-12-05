// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

// What this phone has and how much it can draw: probed once at startup (cheap sysfs/procfs reads
// synchronously, the camera/sensor scan on a worker thread, ModemManager over D-Bus) and turned into
// a performance tier. See docs/DEVICE.md ("Capabilities and tiers").
//
// Every value has three layers, the first one that has it wins:
//   1. TESSERA_FAKE_CAPS="tier=lite,gpu=Mali-G52,ramMb=2048,camera=0,..." (tests, bring-up)
//   2. the device profile: "tier", "hasCutout" and a "capabilities" object with the same keys
//   3. the probe (TESSERA_MOCK: fixed values of a capable phone, nothing is probed)
//
// The tier sets DEFAULTS only (assets/tiers.json): SettingsStore and ShellState answer a key nobody
// stored with the tier's value; whatever the user chose stays. Launched apps learn the result through
// TESSERA_TIER / TESSERA_CAPS (AppModel::childEnvironment, read by Tessera.Kit).
class DeviceCapabilities : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    // "full" | "lite" | "minimal"
    Q_PROPERTY(QString tier READ tier NOTIFY tierChanged)
    // Why: "env", "profile" or "gpu <class>, <n> MiB".
    Q_PROPERTY(QString tierReason READ tierReason NOTIFY tierChanged)
    // GL_RENDERER once the scene graph is up; before that a name derived from the bound GPU driver.
    Q_PROPERTY(QString gpuRenderer READ gpuRenderer NOTIFY changed)
    // Kernel GPU driver ("adreno", "panfrost", "lima", "etnaviv-gpu", ...; "" unknown).
    Q_PROPERTY(QString gpuDriver READ gpuDriver NOTIFY changed)
    // "high" | "mid" | "low" | "software" | "unknown" (gpuClassFor)
    Q_PROPERTY(QString gpuClass READ gpuClass NOTIFY changed)
    Q_PROPERTY(bool softwareRendering READ softwareRendering NOTIFY changed)
    Q_PROPERTY(int memoryMb READ memoryMb NOTIFY changed)        // MemTotal in MiB, 0 unknown
    Q_PROPERTY(int cpuCount READ cpuCount NOTIFY changed)
    Q_PROPERTY(QVariantList bigCores READ bigCoresVariant NOTIFY changed) // empty: one cluster / unknown
    // Hardware presence. Until a slow probe answers (`probed` false) its value is true: the UI does not
    // hide a feature the phone may well have.
    Q_PROPERTY(bool hasCamera READ hasCamera NOTIFY changed)
    Q_PROPERTY(bool hasModem READ hasModem NOTIFY changed)
    Q_PROPERTY(bool hasHaptics READ hasHaptics NOTIFY changed)
    Q_PROPERTY(bool hasAmbientLight READ hasAmbientLight NOTIFY changed)
    Q_PROPERTY(bool hasProximity READ hasProximity NOTIFY changed)
    Q_PROPERTY(bool hasAccelerometer READ hasAccelerometer NOTIFY changed)
    Q_PROPERTY(bool hasCutout READ hasCutout NOTIFY changed)
    Q_PROPERTY(bool probed READ probed NOTIFY changed)

public:
    static DeviceCapabilities *instance();
    static DeviceCapabilities *create(QQmlEngine *, QJSEngine *);

    QString tier() const { return m_tier; }
    QString tierReason() const { return m_tierReason; }
    QString gpuRenderer() const { return value(QStringLiteral("gpu")).toString(); }
    QString gpuDriver() const { return value(QStringLiteral("gpuDriver")).toString(); }
    QString gpuClass() const;
    bool softwareRendering() const { return gpuClass() == QLatin1String("software"); }
    int memoryMb() const { return value(QStringLiteral("ramMb")).toInt(); }
    int cpuCount() const { return value(QStringLiteral("cpus")).toInt(); }
    QList<int> bigCores() const;
    QVariantList bigCoresVariant() const;
    bool hasCamera() const { return flag(QStringLiteral("camera")); }
    bool hasModem() const { return flag(QStringLiteral("modem")); }
    bool hasHaptics() const { return flag(QStringLiteral("haptics")); }
    bool hasAmbientLight() const { return flag(QStringLiteral("ambientLight")); }
    bool hasProximity() const { return flag(QStringLiteral("proximity")); }
    bool hasAccelerometer() const { return flag(QStringLiteral("accelerometer")); }
    bool hasCutout() const { return flag(QStringLiteral("cutout")); }
    bool probed() const { return m_pending == 0; }

    // The effective value of a capability key (layers above), invalid when nobody knows it.
    QVariant value(const QString &key) const;
    // "camera=1,modem=0,..." of the presence flags plus tier: what launched apps get as TESSERA_CAPS.
    QString capsString() const;

    // The real GL_RENDERER (shell main.cpp, from sceneGraphInitialized; any thread).
    void setGpuRenderer(const QString &renderer);
    // Re-read the profile layer (Session.device changed) and the env layer.
    void reloadOverrides();

    // ---- pure helpers (unit-tested)
    static QString gpuClassFor(const QString &renderer);
    static QString tierFor(const QString &gpuClass, int memoryMb);
    static int memoryMbFrom(const QString &meminfo);
    // Settings defaults of a tier from assets/tiers.json (settings.json keys are dotted; plain keys
    // belong to shell.conf). Unknown tiers answer "full".
    static QVariantMap tierDefaults(const QString &tier);
    static QStringList tiers() { return {QStringLiteral("full"), QStringLiteral("lite"), QStringLiteral("minimal")}; }
    // TESSERA_FAKE_CAPS syntax: comma separated key=value; a piece without '=' continues the previous
    // value ("gpu=llvmpipe (LLVM 17, 256 bits)", "bigCores=4,6-7"). Bool keys take 0/1/true/false.
    static QVariantMap parseCaps(const QString &spec);
    // The profile layer: "tier", "hasCutout"/cutout geometry and the "capabilities" object.
    static QVariantMap profileLayer(const QVariantMap &device);
    // A renderer-like name and the driver of the GPU a kernel driver is bound to, from
    // <root>/sys/bus/platform/drivers (adreno, panfrost, panthor, lima, etnaviv-gpu, v3d, vc4, powervr).
    struct Gpu { QString renderer; QString driver; };
    static Gpu probeGpuSysfs(const QString &root = QString());
    // A camera sensor (or a UVC camera) among the V4L2 devices and subdevices.
    static bool probeCameraSysfs(const QString &root = QString());
    // A vibration motor: an input device with force feedback, or a legacy vibrator class device.
    static bool probeHapticsSysfs(const QString &root = QString());
    struct Sensors { bool ambientLight = false; bool proximity = false; bool accelerometer = false; };
    static Sensors probeSensorsSysfs(const QString &root = QString());

Q_SIGNALS:
    void tierChanged();
    void changed();

private Q_SLOTS:
    void modemObjectsChanged();

private:
    explicit DeviceCapabilities(QObject *parent = nullptr);
    bool flag(const QString &key) const;
    void probeSync();
    void probeAsync();
    void probeModem();
    void setProbed(const QVariantMap &values);
    void recompute();

    QVariantMap m_env;
    QVariantMap m_profile;
    QVariantMap m_probed;
    QString m_tier;
    QString m_tierReason;
    int m_pending = 0;
};
