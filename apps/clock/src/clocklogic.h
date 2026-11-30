// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QByteArray>
#include <QString>
#include <QVariantList>
#include <QVariantMap>

// Pure helpers behind the Clock app (no QML, no services): time zones, the bundled city
// list, the next alarm occurrence and the systemd --user unit texts.
namespace ClockLogic {

struct City {
    const char *name;
    const char *zone;    // IANA id
    const char *country;
};

// Bundled list (name, IANA zone, country), alphabetical by name.
const City *cityTable(int *count);
QVariantList cities();

// Zone details at a UTC instant (ms since epoch). Keys: hour, minute, second, offsetMinutes,
// deltaMinutes (relative to `localZone`), dayOffset (-1 / 0 / 1 against the local date),
// abbreviation, valid.
QVariantMap zoneInfo(const QString &zone, qint64 ms, const QString &localZone = QString());

// Next time the alarm fires strictly after fromMs (ms since epoch, 0 if never). `days` holds
// Qt day-of-week numbers 1 (Mon) .. 7 (Sun); empty = once (the next occurrence of the time).
qint64 nextFire(int hour, int minute, const QVariantList &days, qint64 fromMs, const QString &zone = QString());

// "Never", "Every day", "Weekdays", "Weekends", "Mon, Wed" ...
QString repeatLabel(const QVariantList &days);

// systemd --user units for a one-shot wake-up at an absolute time.
QByteArray timerUnit(const QString &id, qint64 fireMs, const QString &zone);
QByteArray serviceUnit(const QString &id, const QString &exe);
QString unitBaseName(const QString &id);

// Short alarm tone as a 16-bit mono WAV.
QByteArray alarmToneWav();

} // namespace ClockLogic
