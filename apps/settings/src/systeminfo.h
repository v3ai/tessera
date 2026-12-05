// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QDateTime>
#include <QMap>
#include <QObject>
#include <QString>
#include <QTimer>
#include <QtQml/qqmlregistration.h>

// Read-only facts about the device, for About, Battery, Date & Time and Software Update.
// Mock mode returns fixed values (the clock follows TESSERA_FAKE_TIME when set).
class SystemInfo : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString deviceName READ deviceName NOTIFY deviceNameChanged)
    Q_PROPERTY(bool powerOffRequested READ powerOffRequested NOTIFY powerOffRequestedChanged)   // mock: what a real run would do
    // Display name of the product: the one place the Settings app takes it from (core: Session.productName).
    Q_PROPERTY(QString productName READ productName CONSTANT)
    Q_PROPERTY(QString model READ model CONSTANT)
    Q_PROPERTY(QString veraVersion READ veraVersion CONSTANT)   // the shell release, e.g. "0.7.0"
    Q_PROPERTY(QString osName READ osName CONSTANT)
    Q_PROPERTY(QString osVersion READ osVersion CONSTANT)
    Q_PROPERTY(QString kernel READ kernel CONSTANT)
    Q_PROPERTY(QString serial READ serial CONSTANT)
    Q_PROPERTY(qint64 storageTotal READ storageTotal NOTIFY storageChanged)
    Q_PROPERTY(qint64 storageFree READ storageFree NOTIFY storageChanged)
    Q_PROPERTY(bool batteryPresent READ batteryPresent NOTIFY batteryChanged)
    Q_PROPERTY(int batteryLevel READ batteryLevel NOTIFY batteryChanged)
    Q_PROPERTY(bool charging READ charging NOTIFY batteryChanged)
    Q_PROPERTY(QDateTime now READ now NOTIFY nowChanged)
    Q_PROPERTY(QString timeZone READ timeZone CONSTANT)

public:
    explicit SystemInfo(QObject *parent = nullptr);

    QString deviceName() const { return m_deviceName; }
    static QString productName() { return QStringLiteral("Vera"); }
    QString model() const { return m_model; }
    QString veraVersion() const
    {
#ifdef TESSERA_VERSION
        return QStringLiteral(TESSERA_VERSION);
#else
        return QString();
#endif
    }
    QString osName() const { return m_osName; }
    QString osVersion() const { return m_osVersion; }
    QString kernel() const { return m_kernel; }
    QString serial() const { return m_serial; }
    qint64 storageTotal() const { return m_total; }
    qint64 storageFree() const { return m_free; }
    bool batteryPresent() const { return m_batPresent; }
    int batteryLevel() const { return m_batLevel; }
    bool charging() const { return m_charging; }
    QDateTime now() const;
    QString timeZone() const { return m_tz; }

    // "63.4 GB" style (decimal units, like the storage numbers people compare with the box).
    Q_INVOKABLE QString formatBytes(qint64 bytes) const;
    Q_INVOKABLE void refresh();
    // Renames the phone: pretty name as typed, static hostname as a DNS-safe version of it (hostnamed).
    // Returns false for an empty name.
    Q_INVOKABLE bool setDeviceName(const QString &name);
    // "Vera Phone 2" -> "tessera-phone-2" (lower case, [a-z0-9-], at most 63 characters).
    static QString hostnameFor(const QString &name);
    // Plain text for a bug report or tester feedback: product, version, model, OS, kernel and the
    // device facts of Tessera.Kit's KitDevice (profile, tier and why, GPU, RAM, big cores, hardware).
    // Never contains the serial number, IMEI or the phone's name.
    Q_INVOKABLE QString deviceReport() const;
    // Puts deviceReport() on the clipboard; true when there was a clipboard to put it on.
    Q_INVOKABLE bool copyDeviceReport() const;
    // Shut Down: logind PowerOff (interactive). Mock: only records the request.
    Q_INVOKABLE void powerOff();
    bool powerOffRequested() const { return m_powerOff; }

    // KEY=value lines of /etc/os-release (quotes removed).
    // The model About shows: the device profile's name (TESSERA_DEVICE_MODEL, set by the shell), else
    // the device-tree model, else the DMI product name, else `fallback`. NULs and blanks are ignored.
    static QString modelName(const QString &profileName, const QString &dtModel, const QString &dmiName, const QString &fallback);
    static QMap<QString, QString> parseOsRelease(const QString &text);
    // First power_supply of type Battery under `root`: capacity, charging, present.
    static void readBattery(const QString &root, bool *present, int *level, bool *charging);

Q_SIGNALS:
    void storageChanged();
    void batteryChanged();
    void nowChanged();
    void deviceNameChanged();
    void powerOffRequestedChanged();

private:
    QString m_deviceName, m_model, m_osName, m_osVersion, m_kernel, m_serial, m_tz;
    qint64 m_total = 0, m_free = 0;
    bool m_batPresent = false;
    int m_batLevel = 0;
    bool m_charging = false;
    bool m_powerOff = false;
    QTimer m_tick;
    QDateTime m_mockNow;
};
