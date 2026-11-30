// SPDX-License-Identifier: GPL-3.0-or-later
#include "alarmmanager.h"
#include "clocklogic.h"

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QTemporaryDir>
#include <QTimeZone>
#include <QtTest>

using namespace ClockLogic;

static qint64 at(const char *iso, const char *zone)
{
    return QDateTime(QDateTime::fromString(QString::fromLatin1(iso), Qt::ISODate).date(),
                     QDateTime::fromString(QString::fromLatin1(iso), Qt::ISODate).time(), QTimeZone(zone))
        .toMSecsSinceEpoch();
}

class TstClockLogic : public QObject
{
    Q_OBJECT
private slots:
    void cityListIsSortedAndAllZonesExist();
    void zoneInfoOffsetsAndDayShift();
    void nextFireOnce();
    void nextFireRepeatingDays();
    void nextFireAcrossDstChange();
    void repeatLabels();
    void unitFiles();
    void toneIsAValidWav();

    void managerPersistsAlarms();
    void managerFiresAndSwitchesOffOneTimeAlarm();
    void managerKeepsRepeatingAlarmAndSkipsLateOnes();
    void managerSnooze();
    void managerWritesAndRemovesUnits();
    void timerRingSharesTheAlert();
};

void TstClockLogic::cityListIsSortedAndAllZonesExist()
{
    int n = 0;
    const City *t = cityTable(&n);
    QVERIFY(n > 60);
    for (int i = 0; i < n; ++i) {
        QVERIFY2(QTimeZone(QByteArray(t[i].zone)).isValid(), t[i].zone);
        if (i > 0)
            QVERIFY2(QString::fromLatin1(t[i - 1].name) < QString::fromLatin1(t[i].name), t[i].name);
    }
}

void TstClockLogic::zoneInfoOffsetsAndDayShift()
{
    const qint64 now = at("2026-03-14T20:41:12", "UTC");
    const QVariantMap tokyo = zoneInfo(QStringLiteral("Asia/Tokyo"), now, QStringLiteral("Europe/Berlin"));
    QCOMPARE(tokyo.value("hour").toInt(), 5);
    QCOMPARE(tokyo.value("minute").toInt(), 41);
    QCOMPARE(tokyo.value("second").toInt(), 12);
    QCOMPARE(tokyo.value("offsetMinutes").toInt(), 540);
    QCOMPARE(tokyo.value("deltaMinutes").toInt(), 480);
    QCOMPARE(tokyo.value("dayOffset").toInt(), 1);
    const QVariantMap ny = zoneInfo(QStringLiteral("America/New_York"), now, QStringLiteral("Europe/Berlin"));
    QCOMPARE(ny.value("hour").toInt(), 16);             // EDT since 8 March
    QCOMPARE(ny.value("deltaMinutes").toInt(), -300);
    QCOMPARE(ny.value("dayOffset").toInt(), 0);
    const QVariantMap kolkata = zoneInfo(QStringLiteral("Asia/Kolkata"), now, QStringLiteral("Europe/Berlin"));
    QCOMPARE(kolkata.value("minute").toInt(), 11);      // half-hour zone
    QCOMPARE(kolkata.value("deltaMinutes").toInt(), 270);
    QVERIFY(!zoneInfo(QStringLiteral("Nowhere/Land"), now).value("valid").toBool());
}

void TstClockLogic::nextFireOnce()
{
    const QString z = QStringLiteral("Europe/Berlin");
    // 06:45 with it being 06:00: today. At 06:45:00 exactly: tomorrow (strictly after).
    QCOMPARE(nextFire(6, 45, {}, at("2026-03-14T06:00:00", "Europe/Berlin"), z), at("2026-03-14T06:45:00", "Europe/Berlin"));
    QCOMPARE(nextFire(6, 45, {}, at("2026-03-14T06:45:00", "Europe/Berlin"), z), at("2026-03-15T06:45:00", "Europe/Berlin"));
    QCOMPARE(nextFire(6, 45, {}, at("2026-03-14T21:41:12", "Europe/Berlin"), z), at("2026-03-15T06:45:00", "Europe/Berlin"));
}

void TstClockLogic::nextFireRepeatingDays()
{
    const QString z = QStringLiteral("Europe/Berlin");
    // 2026-03-14 is a Saturday. Weekdays at 06:45 -> Monday the 16th.
    const QVariantList weekdays{1, 2, 3, 4, 5};
    QCOMPARE(nextFire(6, 45, weekdays, at("2026-03-14T21:41:12", "Europe/Berlin"), z), at("2026-03-16T06:45:00", "Europe/Berlin"));
    // Friday evening after the time -> Monday, not Saturday.
    QCOMPARE(nextFire(6, 45, weekdays, at("2026-03-13T07:00:00", "Europe/Berlin"), z), at("2026-03-16T06:45:00", "Europe/Berlin"));
    // Only Sundays.
    QCOMPARE(nextFire(9, 0, QVariantList{7}, at("2026-03-14T21:41:12", "Europe/Berlin"), z), at("2026-03-15T09:00:00", "Europe/Berlin"));
}

void TstClockLogic::nextFireAcrossDstChange()
{
    const QString z = QStringLiteral("Europe/Berlin");
    // Clocks go forward on 2026-03-29 (02:00 -> 03:00): a 07:00 alarm stays at 07:00 local.
    const qint64 f = nextFire(7, 0, {}, at("2026-03-28T08:00:00", "Europe/Berlin"), z);
    QCOMPARE(f, at("2026-03-29T07:00:00", "Europe/Berlin"));
    QCOMPARE(QDateTime::fromMSecsSinceEpoch(f, QTimeZone("Europe/Berlin")).time(), QTime(7, 0));
    // 02:30 does not exist that day: it still fires once, just after the jump.
    const qint64 g = nextFire(2, 30, {}, at("2026-03-29T00:10:00", "Europe/Berlin"), z);
    QVERIFY(g > at("2026-03-29T00:10:00", "Europe/Berlin"));
    QVERIFY(g < at("2026-03-29T04:30:00", "Europe/Berlin"));
}

void TstClockLogic::repeatLabels()
{
    QCOMPARE(repeatLabel({}), QStringLiteral("Never"));
    QCOMPARE(repeatLabel({1, 2, 3, 4, 5, 6, 7}), QStringLiteral("Every day"));
    QCOMPARE(repeatLabel({5, 4, 3, 2, 1}), QStringLiteral("Weekdays"));
    QCOMPARE(repeatLabel({7, 6}), QStringLiteral("Weekends"));
    QCOMPARE(repeatLabel({1, 3}), QStringLiteral("Mon, Wed"));
}

void TstClockLogic::unitFiles()
{
    const qint64 t = at("2026-03-15T06:45:00", "Europe/Berlin");
    const QByteArray timer = timerUnit(QStringLiteral("a1"), t, QStringLiteral("Europe/Berlin"));
    QVERIFY(timer.contains("OnCalendar=2026-03-15 06:45:00 Europe/Berlin\n"));
    QVERIFY(timer.contains("Unit=tessera-clock-alarm-a1.service"));
    QVERIFY(timer.contains("WantedBy=timers.target"));
    const QByteArray svc = serviceUnit(QStringLiteral("a1"), QStringLiteral("/usr/bin/tessera-app-clock"));
    QVERIFY(svc.contains("ExecStart=\"/usr/bin/tessera-app-clock\" --alarm=a1\n"));
    QCOMPARE(unitBaseName(QStringLiteral("a/b c")), QStringLiteral("tessera-clock-alarm-a-b-c"));
}

void TstClockLogic::toneIsAValidWav()
{
    const QByteArray w = alarmToneWav();
    QVERIFY(w.size() > 44100);
    QCOMPARE(w.left(4), QByteArray("RIFF"));
    QCOMPARE(w.mid(8, 4), QByteArray("WAVE"));
    QCOMPARE(w.mid(36, 4), QByteArray("data"));
}

// ----------------------------------------------------------------- AlarmManager

static AlarmManager::Options opts(const QString &dir)
{
    AlarmManager::Options o;
    o.mock = true;                    // frozen clock, no player, no D-Bus
    o.storePath = dir + QStringLiteral("/clock.json");
    o.unitDir = dir + QStringLiteral("/units");
    o.zone = QStringLiteral("Europe/Berlin");
    o.exe = QStringLiteral("/opt/clock");
    o.systemctl = false;
    o.autoTick = false;
    return o;
}

static QVariantMap alarmMap(int h, int m, const QVariantList &days, const QString &label = {})
{
    return {{"hour", h}, {"minute", m}, {"days", days}, {"label", label}, {"enabled", true}, {"snooze", true}};
}

void TstClockLogic::managerPersistsAlarms()
{
    QTemporaryDir dir;
    QString id;
    {
        AlarmManager m(opts(dir.path()));
        QVERIFY(m.alarms().isEmpty());
        id = m.addAlarm(alarmMap(7, 30, {1, 2}, QStringLiteral("Gym")));
        m.addAlarm(alarmMap(6, 0, {}, QStringLiteral("Early")));
        QCOMPARE(m.alarms().size(), 2);
        // Kept sorted by time of day.
        QCOMPARE(m.alarms().at(0).toMap().value("label").toString(), QStringLiteral("Early"));
        m.setEnabled(id, false);
    }
    AlarmManager again(opts(dir.path()));
    QCOMPARE(again.alarms().size(), 2);
    const QVariantMap a = again.alarm(id);
    QCOMPARE(a.value("label").toString(), QStringLiteral("Gym"));
    QCOMPARE(a.value("enabled").toBool(), false);
    QCOMPARE(a.value("days").toList().size(), 2);
    again.removeAlarm(id);
    QCOMPARE(again.alarms().size(), 1);
}

void TstClockLogic::managerFiresAndSwitchesOffOneTimeAlarm()
{
    QTemporaryDir dir;
    AlarmManager m(opts(dir.path()));
    const qint64 now = m.nowMs();              // 2026-03-14 21:41:12 Berlin
    const QString id = m.addAlarm(alarmMap(22, 0, {}, QStringLiteral("Tea")));
    QCOMPARE(m.nextFireOf(id), at("2026-03-14T22:00:00", "Europe/Berlin"));
    QCOMPARE(m.nextFireMs(), m.nextFireOf(id));
    m.checkAt(now + 60 * 1000);                // too early
    QVERIFY(!m.ringing());
    m.checkAt(at("2026-03-14T22:00:01", "Europe/Berlin"));
    QVERIFY(m.ringing());
    QCOMPARE(m.ring().value("title").toString(), QStringLiteral("Tea"));
    QCOMPARE(m.ring().value("kind").toString(), QStringLiteral("alarm"));
    QVERIFY(m.soundPlaying());
    QVERIFY(m.events().contains(QStringLiteral("sound:start")));
    QVERIFY(m.events().contains(QStringLiteral("notify:Tea")));
    // One-time alarms turn themselves off.
    QCOMPARE(m.alarm(id).value("enabled").toBool(), false);
    QCOMPARE(m.nextFireOf(id), qint64(0));
    m.stopRinging();
    QVERIFY(!m.ringing());
    QVERIFY(!m.soundPlaying());
}

void TstClockLogic::managerKeepsRepeatingAlarmAndSkipsLateOnes()
{
    QTemporaryDir dir;
    AlarmManager m(opts(dir.path()));
    const QString id = m.addAlarm(alarmMap(6, 45, {1, 2, 3, 4, 5}));
    const qint64 mon = at("2026-03-16T06:45:00", "Europe/Berlin");
    QCOMPARE(m.nextFireOf(id), mon);
    m.checkAt(mon + 500);
    QVERIFY(m.ringing());
    QCOMPARE(m.alarm(id).value("enabled").toBool(), true);
    QCOMPARE(m.nextFireOf(id), at("2026-03-17T06:45:00", "Europe/Berlin"));
    m.stopRinging();
    // The app was suspended past the time by 10 minutes: no stale alarm, next one scheduled.
    m.checkAt(at("2026-03-17T06:55:00", "Europe/Berlin"));
    QVERIFY(!m.ringing());
    QCOMPARE(m.nextFireOf(id), at("2026-03-18T06:45:00", "Europe/Berlin"));
}

void TstClockLogic::managerSnooze()
{
    QTemporaryDir dir;
    AlarmManager m(opts(dir.path()));
    const QString id = m.addAlarm(alarmMap(22, 0, {1, 2, 3, 4, 5, 6, 7}, QStringLiteral("Up")));
    const qint64 t0 = at("2026-03-14T22:00:00", "Europe/Berlin");
    m.checkAt(t0 + 1000);
    QVERIFY(m.ringing());
    QVERIFY(m.ring().value("canSnooze").toBool());
    m.snoozeRinging();
    QVERIFY(!m.ringing());
    QVERIFY(m.events().contains(QStringLiteral("snooze:") + id));
    QCOMPARE(m.nextFireMs(), m.nowMs() + 9 * 60000);   // the snooze is the next event now
    m.checkAt(m.nowMs() + 8 * 60000);
    QVERIFY(!m.ringing());
    m.checkAt(m.nowMs() + 9 * 60000 + 2000);
    QVERIFY(m.ringing());
    m.stopRinging();

    // An alarm without snooze rings without the button, and snooze just stops it.
    QVariantMap nosn = alarmMap(23, 0, {});
    nosn.insert("snooze", false);
    const QString id2 = m.addAlarm(nosn);
    m.checkAt(at("2026-03-14T23:00:01", "Europe/Berlin"));
    QVERIFY(m.ringing());
    QVERIFY(!m.ring().value("canSnooze").toBool());
    m.snoozeRinging();
    QVERIFY(!m.ringing());
    QVERIFY(!m.events().contains(QStringLiteral("snooze:") + id2));
}

void TstClockLogic::managerWritesAndRemovesUnits()
{
    QTemporaryDir dir;
    AlarmManager m(opts(dir.path()));
    const QString id = m.addAlarm(alarmMap(6, 45, {}, QStringLiteral("x")));
    const QString base = unitBaseName(id);
    const QString timer = dir.path() + "/units/" + base + ".timer";
    const QString service = dir.path() + "/units/" + base + ".service";
    QVERIFY(QFile::exists(timer));
    QVERIFY(QFile::exists(service));
    QFile f(timer);
    QVERIFY(f.open(QIODevice::ReadOnly));
    QVERIFY(f.readAll().contains("OnCalendar=2026-03-15 06:45:00 Europe/Berlin"));
    f.close();
    m.setEnabled(id, false);                   // disabled: no unit
    QVERIFY(!QFile::exists(timer));
    QVERIFY(!QFile::exists(service));
    m.setEnabled(id, true);
    QVERIFY(QFile::exists(timer));
    m.removeAlarm(id);
    QVERIFY(!QFile::exists(timer));
}

void TstClockLogic::timerRingSharesTheAlert()
{
    QTemporaryDir dir;
    AlarmManager m(opts(dir.path()));
    m.ringTimer(QStringLiteral("Pasta"));
    QVERIFY(m.ringing());
    QCOMPARE(m.ring().value("kind").toString(), QStringLiteral("timer"));
    QVERIFY(!m.ring().value("canSnooze").toBool());
    QVERIFY(m.events().contains(QStringLiteral("notify:Pasta")));
    m.ringTimer(QStringLiteral("Second"));      // one alert at a time
    QCOMPARE(m.ring().value("title").toString(), QStringLiteral("Pasta"));
    m.stopRinging();
    QVERIFY(!m.ringing());
}

QTEST_GUILESS_MAIN(TstClockLogic)
#include "tst_clocklogic.moc"
