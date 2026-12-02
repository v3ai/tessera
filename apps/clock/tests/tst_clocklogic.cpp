// SPDX-License-Identifier: GPL-3.0-or-later
#include "alarmmanager.h"
#include "clocklogic.h"

#include <QDateTime>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QProcess>
#include <QStandardPaths>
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
    void stopwatchResumesAfterRestart();

    void managerPersistsAlarms();
    void managerFiresAndSwitchesOffOneTimeAlarm();
    void managerKeepsRepeatingAlarmAndSkipsLateOnes();
    void managerSnooze();
    void managerWritesAndRemovesUnits();
    void timerRingSharesTheAlert();
    void collidingAlertsAreQueued();
    void unitStartedAlarmDoesTheBookkeeping();
    void snoozeIsPersistedAndScheduled();
    void repeatingUnitDoesNotDependOnTheLastLaunch();
    void timersPersistAndGetUnits();
    void staleInstanceDoesNotOverwrite();
    void soundStopDoesNotBlockAndKillsStubbornPlayer();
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
    QCOMPARE(repeatLabel({}), QStringLiteral("Once"));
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
    // The unit finds the session itself: runtime dir, Wayland socket, platform.
    QVERIFY(svc.contains("ExecStart=/bin/sh -c '"));
    QVERIFY(svc.contains("XDG_RUNTIME_DIR"));
    QVERIFY(svc.contains("WAYLAND_DISPLAY"));
    QVERIFY(svc.contains("QT_QPA_PLATFORM=wayland"));
    QVERIFY(svc.contains("exec \"/usr/bin/tessera-app-clock\" --alarm=a1'\n"));
    QVERIFY(serviceUnit(QStringLiteral("t9"), QStringLiteral("/x"), QStringLiteral("timer")).contains("--timer=t9"));
    QCOMPARE(unitBaseName(QStringLiteral("t9"), QStringLiteral("timer")), QStringLiteral("tessera-clock-timer-t9"));
    // Repeating: weekday lines that do not depend on the previous launch; snoozes are extra absolute lines.
    const QByteArray rep = timerUnit(QStringLiteral("a1"), t, QStringLiteral("Europe/Berlin"), QStringLiteral("alarm"), 6, 45,
                                     {5, 1, 3}, {t + 9 * 60000});
    QVERIFY(rep.contains("OnCalendar=Mon,Wed,Fri *-*-* 06:45:00 Europe/Berlin\n"));
    QVERIFY(rep.contains("OnCalendar=2026-03-15 06:54:00 Europe/Berlin\n"));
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
    m.ringTimer(QStringLiteral("Second"));      // one alert at a time, the next one waits
    QCOMPARE(m.ring().value("title").toString(), QStringLiteral("Pasta"));
    m.stopRinging();
    QCOMPARE(m.ring().value("title").toString(), QStringLiteral("Second"));
    m.stopRinging();
    QVERIFY(!m.ringing());
}

void TstClockLogic::collidingAlertsAreQueued()
{
    QTemporaryDir dir;
    AlarmManager m(opts(dir.path()));
    const QString a = m.addAlarm(alarmMap(22, 0, {}, QStringLiteral("First")));
    const QString b = m.addAlarm(alarmMap(22, 0, {}, QStringLiteral("Second")));
    m.ringTimer(QStringLiteral("Pasta"));
    m.checkAt(at("2026-03-14T22:00:01", "Europe/Berlin"));   // both come due while a timer rings
    QCOMPARE(m.ring().value("title").toString(), QStringLiteral("Pasta"));
    QCOMPARE(m.alarm(a).value("enabled").toBool(), false);   // one-time: off, but it still rings
    m.stopRinging();
    QVERIFY(m.ringing());
    const QString t1 = m.ring().value("title").toString();
    m.stopRinging();
    QVERIFY(m.ringing());
    const QString t2 = m.ring().value("title").toString();
    QVERIFY(t1 != t2);
    QVERIFY((t1 == QLatin1String("First") && t2 == QLatin1String("Second")) || (t2 == QLatin1String("First") && t1 == QLatin1String("Second")));
    m.stopRinging();
    QVERIFY(!m.ringing());
    Q_UNUSED(b)
}

void TstClockLogic::unitStartedAlarmDoesTheBookkeeping()
{
    QTemporaryDir dir;
    AlarmManager m(opts(dir.path()));
    const QString once = m.addAlarm(alarmMap(22, 0, {}, QStringLiteral("Once")));
    const QString rep = m.addAlarm(alarmMap(23, 0, {1, 2, 3, 4, 5, 6, 7}, QStringLiteral("Daily")));
    m.fireAlarm(once);
    QVERIFY(m.ringing());
    QCOMPARE(m.alarm(once).value("enabled").toBool(), false);
    QCOMPARE(m.nextFireOf(once), qint64(0));
    QVERIFY(!QFile::exists(dir.path() + "/units/" + unitBaseName(once) + ".timer"));
    m.stopRinging();
    m.fireAlarm(once);                          // the same wake-up twice (checkAt and the unit): once
    QVERIFY(!m.ringing());
    m.fireAlarm(rep);
    QVERIFY(m.ringing());
    QCOMPARE(m.alarm(rep).value("enabled").toBool(), true);
    QVERIFY(m.nextFireOf(rep) > m.nowMs());
}

void TstClockLogic::snoozeIsPersistedAndScheduled()
{
    QTemporaryDir dir;
    QString id;
    qint64 until = 0;
    {
        AlarmManager m(opts(dir.path()));
        id = m.addAlarm(alarmMap(22, 0, {}, QStringLiteral("Nap")));
        m.checkAt(at("2026-03-14T22:00:01", "Europe/Berlin"));
        m.snoozeRinging();
        until = m.nowMs() + 9 * 60000;
        QCOMPARE(m.nextFireMs(), until);
        // The one-time alarm is off, yet its snooze has a unit.
        QFile f(dir.path() + "/units/" + unitBaseName(id) + ".timer");
        QVERIFY(f.open(QIODevice::ReadOnly));
        QVERIFY(f.readAll().contains("OnCalendar=2026-03-14 21:50:12 Europe/Berlin"));
    }
    AlarmManager again(opts(dir.path()));      // the app was closed and reopened
    QCOMPARE(again.nextFireMs(), until);
    again.checkAt(until + 1000);
    QVERIFY(again.ringing());
    QCOMPARE(again.ring().value("title").toString(), QStringLiteral("Nap"));
}

void TstClockLogic::repeatingUnitDoesNotDependOnTheLastLaunch()
{
    QTemporaryDir dir;
    AlarmManager m(opts(dir.path()));
    const QString id = m.addAlarm(alarmMap(6, 45, {1, 2, 3, 4, 5}, QStringLiteral("Work")));
    QFile f(dir.path() + "/units/" + unitBaseName(id) + ".timer");
    QVERIFY(f.open(QIODevice::ReadOnly));
    const QByteArray t = f.readAll();
    QVERIFY(t.contains("OnCalendar=Mon,Tue,Wed,Thu,Fri *-*-* 06:45:00 Europe/Berlin\n"));
    QVERIFY(!t.contains("OnCalendar=2026"));
}

void TstClockLogic::timersPersistAndGetUnits()
{
    QTemporaryDir dir;
    const qint64 end = AlarmManager(opts(dir.path())).nowMs() + 5 * 60000;
    QVariantList list{QVariantMap{{"id", "tx1"}, {"total", 300000}, {"label", "Tea"}, {"running", true}, {"endAt", end}, {"remaining", 300000}},
                      QVariantMap{{"id", "tx2"}, {"total", 60000}, {"label", "Paused"}, {"running", false}, {"endAt", 0}, {"remaining", 30000}}};
    {
        AlarmManager m(opts(dir.path()));
        m.setTimers(list);
        QVERIFY(QFile::exists(dir.path() + "/units/" + unitBaseName(QStringLiteral("tx1"), QStringLiteral("timer")) + ".timer"));
        QVERIFY(!QFile::exists(dir.path() + "/units/" + unitBaseName(QStringLiteral("tx2"), QStringLiteral("timer")) + ".timer"));
    }
    AlarmManager again(opts(dir.path()));
    QCOMPARE(again.timers().size(), 2);
    again.fireTimer(QStringLiteral("tx1"));      // --timer=tx1
    QVERIFY(again.ringing());
    QCOMPARE(again.ring().value("title").toString(), QStringLiteral("Tea"));
    QCOMPARE(again.timers().size(), 1);
    QVERIFY(!QFile::exists(dir.path() + "/units/" + unitBaseName(QStringLiteral("tx1"), QStringLiteral("timer")) + ".timer"));
}

void TstClockLogic::staleInstanceDoesNotOverwrite()
{
    QTemporaryDir dir;
    AlarmManager first(opts(dir.path()));
    const QString id = first.addAlarm(alarmMap(22, 0, {}, QStringLiteral("Once")));
    AlarmManager second(opts(dir.path()));      // a second process with its own copy
    QTest::qWait(20);
    second.fireAlarm(id);                       // switches the one-time alarm off and saves
    QTest::qWait(20);
    first.addAlarm(alarmMap(9, 0, {1}, QStringLiteral("Other")));   // must not resurrect "Once" as enabled
    AlarmManager third(opts(dir.path()));
    QCOMPARE(third.alarms().size(), 2);
    QCOMPARE(third.alarm(id).value("enabled").toBool(), false);
}

void TstClockLogic::soundStopDoesNotBlockAndKillsStubbornPlayer()
{
    QStandardPaths::setTestModeEnabled(true);
    QTemporaryDir dir;
    // A player that ignores SIGTERM, found through PATH.
    const QString pidFile = dir.filePath(QStringLiteral("pid"));
    QFile script(dir.filePath(QStringLiteral("pw-play")));
    QVERIFY(script.open(QIODevice::WriteOnly));
    script.write(QStringLiteral("#!/bin/sh\ntrap '' TERM\necho $$ > '%1'\nwhile :; do sleep 0.05; done\n").arg(pidFile).toUtf8());
    script.close();
    script.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner | QFileDevice::ExeOwner);
    const QByteArray oldPath = qgetenv("PATH");
    qputenv("PATH", dir.path().toUtf8());
    AlarmSound sound(false);
    sound.start();
    qputenv("PATH", oldPath);
    QTRY_VERIFY(QFile::exists(pidFile));
    QTRY_VERIFY(QFileInfo(pidFile).size() > 0);
    QFile f(pidFile);
    QVERIFY(f.open(QIODevice::ReadOnly));
    const QString pid = QString::fromUtf8(f.readAll()).trimmed();
    QElapsedTimer t;
    t.start();
    sound.stop();
    QVERIFY2(t.elapsed() < 100, "stop() blocked the caller");
    QVERIFY(!sound.playing());
    // SIGTERM is ignored: the single-shot kill ends it.
    QTRY_VERIFY_WITH_TIMEOUT(QProcess::execute(QStringLiteral("kill"), {QStringLiteral("-0"), pid}) != 0, 3000);
}

QTEST_GUILESS_MAIN(TstClockLogic)
// The persisted state is all a fresh process needs: with a fake clock the face continues where
// it was, a paused one stays put, and broken input is cleaned up.
void TstClockLogic::stopwatchResumesAfterRestart()
{
    const qint64 t0 = 1'800'000'000'000LL;
    QVariantMap saved{{"running", true}, {"startedAt", double(t0)}, {"accumulated", 5000.0},
                      {"laps", QVariantList{QVariantMap{{"lap", 1200.0}, {"total", 1200.0}},
                                            QVariantMap{{"lap", 2300.0}, {"total", 3500.0}}}}};
    // "restart": nothing but the map survives; three seconds later the face reads 8 s
    const QVariantMap restored = ClockLogic::normalizeStopwatch(saved, t0 + 3000);
    QCOMPARE(ClockLogic::stopwatchElapsed(restored, t0 + 3000), 8000);
    QCOMPARE(ClockLogic::stopwatchElapsed(restored, t0 + 60000), 65000);
    QCOMPARE(restored.value("laps").toList().size(), 2);
    QCOMPARE(restored.value("lastLapTotal").toLongLong(), 3500);
    QCOMPARE(restored.value("laps").toList().at(1).toMap().value("lap").toLongLong(), 2300);
    // paused: time does not move
    saved["running"] = false;
    QCOMPARE(ClockLogic::stopwatchElapsed(saved, t0 + 99999), 5000);
    QCOMPARE(ClockLogic::normalizeStopwatch(saved, t0).value("startedAt").toLongLong(), 0);
    // the wall clock went back: never negative, never in the future
    saved["running"] = true;
    QCOMPARE(ClockLogic::stopwatchElapsed(saved, t0 - 5000), 5000);
    // garbage
    const QVariantMap junk{{"accumulated", -40.0}, {"laps", QVariantList{QVariantMap{{"total", 900.0}}, QVariantMap{{"total", 100.0}}}}};
    const QVariantMap clean = ClockLogic::normalizeStopwatch(junk, t0);
    QCOMPARE(clean.value("accumulated").toLongLong(), 0);
    QCOMPARE(clean.value("laps").toList().size(), 1);
    QCOMPARE(ClockLogic::stopwatchElapsed({}, t0), 0);
}

#include "tst_clocklogic.moc"
