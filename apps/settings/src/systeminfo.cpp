// SPDX-License-Identifier: GPL-3.0-or-later
#include "systeminfo.h"

#include "common.h"

#include <QDir>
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
        m_deviceName = QStringLiteral("Tessera Phone");
        m_model = QStringLiteral("Fairphone 4");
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
    m_model = readLine(QStringLiteral("/sys/firmware/devicetree/base/model"));
    m_model.remove(QChar(0));
    if (m_model.isEmpty())
        m_model = readLine(QStringLiteral("/sys/class/dmi/id/product_name"));
    if (m_model.isEmpty())
        m_model = QSysInfo::machineHostName();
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
