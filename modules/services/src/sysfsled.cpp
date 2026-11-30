// SPDX-License-Identifier: GPL-3.0-or-later
#include "sysfsled.h"

#include "sysbus.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDir>
#include <QFile>

namespace SysfsLed {
namespace {

int readInt(const QString &path)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return -1;
    bool ok = false;
    const int v = f.readAll().trimmed().toInt(&ok);
    return ok ? v : -1;
}

Device make(const QString &subsystem, const QString &name)
{
    Device d;
    d.subsystem = subsystem;
    d.name = name;
    d.dir = QStringLiteral("%1/class/%2/%3").arg(SysBus::sysfsRoot(), subsystem, name);
    d.max = qMax(0, readInt(d.dir + QStringLiteral("/max_brightness")));
    return d;
}

} // namespace

Device findBacklight()
{
    const QDir dir(SysBus::sysfsRoot() + QStringLiteral("/class/backlight"));
    Device best;
    int bestScore = -1;
    for (const QString &n : dir.entryList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name)) {
        Device d = make(QStringLiteral("backlight"), n);
        if (!d.valid())
            continue;
        QFile t(d.dir + QStringLiteral("/type"));
        const bool firmware = t.open(QIODevice::ReadOnly) && t.readAll().trimmed() == "firmware";
        const int score = d.max + (firmware ? 0 : 1000000);
        if (score > bestScore) {
            best = d;
            bestScore = score;
        }
    }
    return best;
}

Device findTorch()
{
    const QDir dir(SysBus::sysfsRoot() + QStringLiteral("/class/leds"));
    for (const QString &n : dir.entryList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name)) {
        if (!n.contains(QLatin1String("flash"), Qt::CaseInsensitive) && !n.contains(QLatin1String("torch"), Qt::CaseInsensitive))
            continue;
        Device d = make(QStringLiteral("leds"), n);
        if (d.valid())
            return d;
    }
    return {};
}

int readBrightness(const Device &d)
{
    return readInt(d.dir + QStringLiteral("/brightness"));
}

void writeBrightness(const Device &d, int value)
{
    value = qBound(0, value, d.max);
    const auto direct = [d, value] {
        QFile f(d.dir + QStringLiteral("/brightness"));
        if (f.open(QIODevice::WriteOnly | QIODevice::Truncate))
            f.write(QByteArray::number(value));
    };
    QDBusConnection bus = SysBus::connection(SysBus::System, QStringLiteral("sysfs"));
    if (!bus.isConnected()) {
        direct();
        return;
    }
    QDBusMessage m = QDBusMessage::createMethodCall(
        QStringLiteral("org.freedesktop.login1"), QStringLiteral("/org/freedesktop/login1/session/auto"),
        QStringLiteral("org.freedesktop.login1.Session"), QStringLiteral("SetBrightness"));
    m << d.subsystem << d.name << uint(value);
    // Asynchronous: the UI thread never waits for logind. No logind (or no
    // permission) -> write the attribute directly.
    auto *w = new QDBusPendingCallWatcher(bus.asyncCall(m, 1000));
    QObject::connect(w, &QDBusPendingCallWatcher::finished, w, [w, direct] {
        if (w->isError())
            direct();
        w->deleteLater();
    });
}

} // namespace SysfsLed
