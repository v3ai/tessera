// SPDX-License-Identifier: GPL-3.0-or-later
#include "systeminfo.h"

#include "common.h"
#include "kitdevice.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusPendingCall>
#include <QDBusVariant>
#include <QClipboard>
#include <QDir>
#include <QGuiApplication>
#include <QRegularExpression>
#include <QFile>
#include <QHostInfo>
#include <QStorageInfo>
#include <QSysInfo>
#include <QTimeZone>

namespace {
QString readLine(const QString &path)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    return QString::fromUtf8(f.readAll()).trimmed();
}
} // namespace

QString SystemInfo::modelName(const QString &profileName, const QString &dtModel, const QString &dmiName, const QString &fallback)
{
    for (QString s : {profileName, dtModel, dmiName}) {
        s.remove(QChar(0));
        s = s.trimmed();
        if (!s.isEmpty())
            return s;
    }
    return fallback;
}

QMap<QString, QString> SystemInfo::parseOsRelease(const QString &text)
{
    QMap<QString, QString> out;
    for (const QString &raw : text.split(QLatin1Char('\n'))) {
        const QString line = raw.trimmed();
        if (line.isEmpty() || line.startsWith(QLatin1Char('#')))
            continue;
        const int eq = line.indexOf(QLatin1Char('='));
        if (eq <= 0)
            continue;
        QString v = line.mid(eq + 1).trimmed();
        if (v.size() >= 2 && ((v.startsWith(QLatin1Char('"')) && v.endsWith(QLatin1Char('"'))) || (v.startsWith(QLatin1Char('\'')) && v.endsWith(QLatin1Char('\'')))))
            v = v.mid(1, v.size() - 2);
        out.insert(line.left(eq).trimmed(), v);
    }
    return out;
}

void SystemInfo::readBattery(const QString &root, bool *present, int *level, bool *charging)
{
    *present = false;
    *level = 0;
    *charging = false;
    const QDir d(root);
    for (const QString &name : d.entryList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name)) {
        const QString base = d.filePath(name);
        if (readLine(base + QStringLiteral("/type")) != QLatin1String("Battery"))
            continue;
        const QString cap = readLine(base + QStringLiteral("/capacity"));
        if (cap.isEmpty())
            continue;
        *present = true;
        *level = qBound(0, cap.toInt(), 100);
        const QString st = readLine(base + QStringLiteral("/status"));
        *charging = st == QLatin1String("Charging");
        return;
    }
}

SystemInfo::SystemInfo(QObject *parent)
    : QObject(parent)
{
    if (settingsapp::mockMode()) {
        m_deviceName = QStringLiteral("Vera Phone");
        // The shell's device profile name when it started us, else the reference profile's.
        m_model = modelName(qEnvironmentVariable("TESSERA_DEVICE_MODEL"), QString(), QString(), QStringLiteral("Reference Phone"));
        m_osName = QStringLiteral("postmarketOS");
        m_osVersion = QStringLiteral("v25.06");
        m_kernel = QStringLiteral("6.14.0-postmarketos");
        m_serial = QStringLiteral("TS0000000042");
        m_total = 128000000000LL;
        m_free = 83500000000LL;
        m_batPresent = true;
        m_batLevel = 78;
        m_charging = false;
        m_tz = QStringLiteral("Europe/Amsterdam");
        const QString fake = qEnvironmentVariable("TESSERA_FAKE_TIME");
        m_mockNow = fake.isEmpty() ? QDateTime(QDate(2026, 6, 1), QTime(10, 30)) : QDateTime::fromString(fake, Qt::ISODate);
        if (!m_mockNow.isValid())
            m_mockNow = QDateTime(QDate(2026, 6, 1), QTime(10, 30));
        return;
    }
    m_deviceName = QHostInfo::localHostName();
    {
        // The pretty name ("Rhea's Phone") when hostnamed has one.
        QDBusMessage m = QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.hostname1"), QStringLiteral("/org/freedesktop/hostname1"),
                                                         QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("Get"));
        m << QStringLiteral("org.freedesktop.hostname1") << QStringLiteral("PrettyHostname");
        // Asynchronously: hostnamed is started on demand, and the root page reads this
        // singleton (battery row) while the app starts. The host name stands in until then.
        auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(m, 2000), this);
        connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *w) {
            w->deleteLater();
            const QDBusPendingReply<QDBusVariant> reply = *w;
            const QString pretty = reply.isValid() ? reply.value().variant().toString() : QString();
            if (!pretty.isEmpty() && pretty != m_deviceName) {
                m_deviceName = pretty;
                Q_EMIT deviceNameChanged();
            }
        });
    }
    m_model = modelName(qEnvironmentVariable("TESSERA_DEVICE_MODEL"), readLine(QStringLiteral("/sys/firmware/devicetree/base/model")),
                        readLine(QStringLiteral("/sys/class/dmi/id/product_name")), QSysInfo::machineHostName());
    QFile f(QStringLiteral("/etc/os-release"));
    QMap<QString, QString> osr;
    if (f.open(QIODevice::ReadOnly))
        osr = parseOsRelease(QString::fromUtf8(f.readAll()));
    m_osName = osr.value(QStringLiteral("NAME"), QSysInfo::productType());
    m_osVersion = osr.value(QStringLiteral("VERSION_ID"), osr.value(QStringLiteral("VERSION"), QSysInfo::productVersion()));
    m_kernel = QSysInfo::kernelVersion();
    m_serial = readLine(QStringLiteral("/sys/firmware/devicetree/base/serial-number"));
    m_serial.remove(QChar(0));
    m_tz = QString::fromUtf8(QTimeZone::systemTimeZoneId());
    refresh();
    m_tick.setInterval(30000);
    connect(&m_tick, &QTimer::timeout, this, [this] {
        refresh();
        Q_EMIT nowChanged();
    });
    m_tick.start();
}

QDateTime SystemInfo::now() const
{
    return settingsapp::mockMode() ? m_mockNow : QDateTime::currentDateTime();
}

void SystemInfo::refresh()
{
    if (settingsapp::mockMode())
        return;
    QStorageInfo st(QStringLiteral("/"));
    st.refresh();
    if (st.bytesTotal() != m_total || st.bytesAvailable() != m_free) {
        m_total = st.bytesTotal();
        m_free = st.bytesAvailable();
        Q_EMIT storageChanged();
    }
    bool p, c;
    int l;
    readBattery(QStringLiteral("/sys/class/power_supply"), &p, &l, &c);
    if (p != m_batPresent || l != m_batLevel || c != m_charging) {
        m_batPresent = p;
        m_batLevel = l;
        m_charging = c;
        Q_EMIT batteryChanged();
    }
}

QString SystemInfo::formatBytes(qint64 bytes) const
{
    const double gb = bytes / 1e9;
    if (gb >= 100)
        return QStringLiteral("%1 GB").arg(qRound(gb));
    if (gb >= 1)
        return QStringLiteral("%1 GB").arg(gb, 0, 'f', 1);
    return QStringLiteral("%1 MB").arg(qRound(bytes / 1e6));
}

QString SystemInfo::hostnameFor(const QString &name)
{
    QString h = name.toLower();
    h.replace(QRegularExpression(QStringLiteral("[^a-z0-9]+")), QStringLiteral("-"));
    while (h.startsWith(QLatin1Char('-')))
        h.remove(0, 1);
    while (h.endsWith(QLatin1Char('-')))
        h.chop(1);
    return h.left(63);
}

bool SystemInfo::setDeviceName(const QString &name)
{
    const QString n = name.trimmed();
    if (n.isEmpty())
        return false;
    if (!settingsapp::mockMode()) {
        const auto call = [](const QString &method, const QString &value) {
            QDBusMessage m = QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.hostname1"), QStringLiteral("/org/freedesktop/hostname1"),
                                                             QStringLiteral("org.freedesktop.hostname1"), method);
            m << value << true;
            m.setInteractiveAuthorizationAllowed(true);
            QDBusConnection::systemBus().asyncCall(m);
        };
        call(QStringLiteral("SetPrettyHostname"), n);
        const QString host = hostnameFor(n);
        if (!host.isEmpty())
            call(QStringLiteral("SetStaticHostname"), host);
    }
    if (n != m_deviceName) {
        m_deviceName = n;
        Q_EMIT deviceNameChanged();
    }
    return true;
}

void SystemInfo::powerOff()
{
    m_powerOff = true;
    Q_EMIT powerOffRequestedChanged();
    if (settingsapp::mockMode())
        return;
    QDBusMessage m = QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.login1"), QStringLiteral("/org/freedesktop/login1"),
                                                     QStringLiteral("org.freedesktop.login1.Manager"), QStringLiteral("PowerOff"));
    m << true;
    m.setInteractiveAuthorizationAllowed(true);
    QDBusConnection::systemBus().asyncCall(m);
}


QString SystemInfo::deviceReport() const
{
    QStringList lines;
    lines << QStringLiteral("%1 %2").arg(productName(), veraVersion().isEmpty() ? QStringLiteral("(version unknown)") : veraVersion());
    lines << QStringLiteral("Model: ") + m_model;
    lines << QStringLiteral("Software: ") + (m_osName + QLatin1Char(' ') + m_osVersion).trimmed();
    lines << QStringLiteral("Kernel: ") + m_kernel;
    lines << KitDevice::instance()->report();
    return lines.join(QLatin1Char('\n'));
}

bool SystemInfo::copyDeviceReport() const
{
    QClipboard *c = QGuiApplication::clipboard();
    if (!c)
        return false;
    c->setText(deviceReport());
    return true;
}
