// SPDX-License-Identifier: GPL-3.0-or-later
// AlertScheduler: occurrences, delivery as notifications, taps, persistence.
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QtTest>

#include "alertscheduler.h"
#include "appwindowmodel.h"
#include "notificationstore.h"

namespace {
const QString kApp = QStringLiteral("org.tessera.mock.music");

// Local wall-clock times (independent of the test machine's zone).
QDateTime local(int y, int mo, int d, int h, int mi)
{
    return QDateTime(QDate(y, mo, d), QTime(h, mi));
}
QString iso(const QDateTime &t)
{
    return t.toString(Qt::ISODate);
}
} // namespace

class TestAlerts : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void init()
    {
        NotificationStore::instance()->clear();
        AppWindowModel::instance()->closeAll();
    }

    void cleanup()
    {
        NotificationStore::instance()->clear();
        AppWindowModel::instance()->closeAll();
    }

    void occurrences()
    {
        // 2026-06-05 is a Friday.
        const QDateTime fri7 = local(2026, 6, 5, 7, 0);
        QCOMPARE(AlertScheduler::nextOccurrence(fri7, QString(), local(2026, 6, 5, 6, 0)), fri7);
        QVERIFY(!AlertScheduler::nextOccurrence(fri7, QString(), local(2026, 6, 5, 8, 0)).isValid());
        QCOMPARE(AlertScheduler::nextOccurrence(fri7, QStringLiteral("daily"), local(2026, 6, 5, 8, 0)),
                 local(2026, 6, 6, 7, 0));
        QCOMPARE(AlertScheduler::nextOccurrence(fri7, QStringLiteral("daily"), local(2026, 9, 1, 6, 59)),
                 local(2026, 9, 1, 7, 0));
        QCOMPARE(AlertScheduler::nextOccurrence(fri7, QStringLiteral("weekdays"), local(2026, 6, 5, 8, 0)),
                 local(2026, 6, 8, 7, 0)); // Monday
        QCOMPARE(AlertScheduler::nextOccurrence(fri7, QStringLiteral("weekly"), local(2026, 6, 20, 12, 0)),
                 local(2026, 6, 26, 7, 0));
        // A weekday series that starts on a Saturday begins on Monday.
        QCOMPARE(AlertScheduler::nextOccurrence(local(2026, 6, 6, 7, 0), QStringLiteral("weekdays"),
                                                local(2026, 6, 1, 0, 0)),
                 local(2026, 6, 8, 7, 0));
        QVERIFY(!AlertScheduler::nextOccurrence(fri7, QStringLiteral("hourly"), fri7).isValid());
        QVERIFY(!AlertScheduler::parseWhen(QStringLiteral("tomorrow")).isValid());
        QCOMPARE(AlertScheduler::parseWhen(QStringLiteral("2026-06-05T07:00:00")), fri7);
    }

    void refusesBadRequests()
    {
        AlertScheduler s;
        const QDateTime t0 = local(2026, 6, 5, 7, 0);
        s.setNow(t0.toMSecsSinceEpoch());
        const QString later = iso(t0.addSecs(600));
        QVERIFY(!s.Schedule(QStringLiteral("org.example.Nope"), QStringLiteral("a"), later, {}));
        QVERIFY(!s.Schedule(kApp, QString(), later, {}));
        QVERIFY(!s.Schedule(kApp, QStringLiteral("a\nb"), later, {}));
        QVERIFY(!s.Schedule(kApp, QStringLiteral("a"), QStringLiteral("soon"), {}));
        QVERIFY(!s.Schedule(kApp, QStringLiteral("a"), later, {{QStringLiteral("repeat"), QStringLiteral("hourly")}}));
        QVERIFY(!s.Schedule(kApp, QStringLiteral("a"), later, {{QStringLiteral("uri"), QStringLiteral("--evil")}}));
        QVERIFY(!s.Schedule(kApp, QStringLiteral("a"), iso(t0.addDays(-2)), {}));
        QCOMPARE(s.count(), 0);
        for (int i = 0; i < AlertScheduler::kMaxPerApp; ++i)
            QVERIFY(s.Schedule(kApp, QString::number(i), later, {}));
        QVERIFY(!s.Schedule(kApp, QStringLiteral("one-too-many"), later, {}));
        QVERIFY(s.Schedule(kApp, QStringLiteral("0"), later, {})); // replacing is fine
        QCOMPARE(s.CancelAll(kApp), AlertScheduler::kMaxPerApp);
        QCOMPARE(s.count(), 0);
    }

    void deliversAndOpensTheApp()
    {
        AlertScheduler s;
        QSignalSpy delivered(&s, &AlertScheduler::delivered);
        QSignalSpy fired(&s, &AlertScheduler::Fired);
        const QDateTime t0 = local(2026, 6, 5, 7, 0);
        s.setNow(t0.toMSecsSinceEpoch());
        QVERIFY(s.Schedule(kApp, QStringLiteral("wake"), iso(t0.addSecs(300)),
                           {{QStringLiteral("title"), QStringLiteral("Wake up")},
                            {QStringLiteral("body"), QStringLiteral("Alarm")},
                            {QStringLiteral("uri"), QStringLiteral("x-tessera-alarm:wake")},
                            {QStringLiteral("urgent"), true}}));
        QVERIFY(s.Schedule(kApp, QStringLiteral("later"), iso(t0.addSecs(3600)), {}));
        QCOMPARE(s.Pending(kApp), (QStringList{QStringLiteral("wake"), QStringLiteral("later")}));
        QCOMPARE(s.deliverDue(), 0);

        s.setNow(t0.addSecs(300).toMSecsSinceEpoch());
        QCOMPARE(s.deliverDue(), 1);
        QCOMPARE(fired.count(), 1);
        QCOMPARE(delivered.count(), 1);
        QCOMPARE(delivered.at(0).at(1).toString(), QStringLiteral("wake"));
        const int nid = delivered.at(0).at(2).toInt();
        QVERIFY(nid > 0);
        const QVariantMap n = NotificationStore::instance()->get(nid);
        QCOMPARE(n.value(QStringLiteral("appId")).toString(), kApp);
        QCOMPARE(n.value(QStringLiteral("summary")).toString(), QStringLiteral("Wake up"));
        QCOMPARE(n.value(QStringLiteral("body")).toString(), QStringLiteral("Alarm"));
        QCOMPARE(n.value(QStringLiteral("urgency")).toInt(), 2);
        QCOMPARE(s.Pending(kApp), QStringList{QStringLiteral("later")}); // one-shot is gone
        QCOMPARE(s.alertForNotification(nid).value(QStringLiteral("uri")).toString(),
                 QStringLiteral("x-tessera-alarm:wake"));

        // Tapping it starts the app.
        QVERIFY(AppWindowModel::instance()->findByAppId(kApp) < 0);
        NotificationStore::instance()->invokeAction(nid, QStringLiteral("default"));
        QTRY_VERIFY(AppWindowModel::instance()->findByAppId(kApp) >= 0);
    }

    void repeatsMoveOn()
    {
        AlertScheduler s;
        const QDateTime t0 = local(2026, 6, 5, 7, 0);
        s.setNow(t0.addSecs(-60).toMSecsSinceEpoch());
        QVERIFY(s.Schedule(kApp, QStringLiteral("daily"), iso(t0), {{QStringLiteral("repeat"), QStringLiteral("daily")}}));
        // A repeating series that started long ago is accepted at its next occurrence.
        QVERIFY(s.Schedule(kApp, QStringLiteral("weekly"), iso(t0.addDays(-70)),
                           {{QStringLiteral("repeat"), QStringLiteral("weekly")}}));
        QCOMPARE(s.alert(kApp, QStringLiteral("weekly")).value(QStringLiteral("when")).toDateTime(), t0);
        s.setNow(t0.toMSecsSinceEpoch());
        QCOMPARE(s.deliverDue(), 2);
        QCOMPARE(s.alert(kApp, QStringLiteral("daily")).value(QStringLiteral("when")).toDateTime(), t0.addDays(1));
        QCOMPARE(s.alert(kApp, QStringLiteral("weekly")).value(QStringLiteral("when")).toDateTime(), t0.addDays(7));
        QCOMPARE(s.deliverDue(), 0);
        QVERIFY(s.Cancel(kApp, QStringLiteral("daily")));
        QVERIFY(!s.Cancel(kApp, QStringLiteral("daily")));
    }

    void survivesRestartsAndFiresMissedOnes()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath(QStringLiteral("state/alerts.json"));
        const QDateTime t0 = local(2026, 6, 5, 7, 0);
        {
            AlertScheduler s;
            s.setNow(t0.toMSecsSinceEpoch());
            s.setStorePath(path);
            QVERIFY(s.Schedule(kApp, QStringLiteral("soon"), iso(t0.addSecs(3600)), {{QStringLiteral("body"), QStringLiteral("Pay rent")}}));
            QVERIFY(s.Schedule(kApp, QStringLiteral("old"), iso(t0.addSecs(600)), {}));
            QVERIFY(s.Schedule(kApp, QStringLiteral("daily"), iso(t0.addSecs(600)), {{QStringLiteral("repeat"), QStringLiteral("daily")}}));
        }
        QVERIFY(QFile::exists(path));
        {
            // Back two hours later: "soon" and "old" are late but within the grace period.
            AlertScheduler s;
            QSignalSpy delivered(&s, &AlertScheduler::delivered);
            s.setNow(t0.addSecs(3 * 3600).toMSecsSinceEpoch());
            s.setStorePath(path);
            QCOMPARE(s.count(), 3);
            QCOMPARE(s.alert(kApp, QStringLiteral("soon")).value(QStringLiteral("when")).toDateTime(), t0.addSecs(3600));
            QCOMPARE(s.deliverDue(), 3);
            const QVariantMap n = NotificationStore::instance()->get(delivered.last().at(2).toInt());
            QVERIFY2(n.value(QStringLiteral("body")).toString().startsWith(QStringLiteral("Pay rent (missed")),
                     qPrintable(n.value(QStringLiteral("body")).toString()));
            QCOMPARE(s.Pending(kApp), QStringList{QStringLiteral("daily")});
        }
        {
            // Two days later still: the daily one is skipped (stale), not replayed.
            AlertScheduler s;
            s.setNow(t0.addDays(3).toMSecsSinceEpoch());
            s.setStorePath(path);
            QCOMPARE(s.count(), 1);
            QCOMPARE(s.deliverDue(), 0);
            QCOMPARE(s.alert(kApp, QStringLiteral("daily")).value(QStringLiteral("when")).toDateTime(),
                     t0.addDays(3).addSecs(600));
        }
        // A broken file is ignored, not fatal.
        QFile f(path);
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write("[{\"appId\": 3}, \"junk\", {\"appId\":\"x\",\"id\":\"y\",\"when\":\"never\"}]");
        f.close();
        AlertScheduler s;
        s.setStorePath(path);
        QCOMPARE(s.count(), 0);
    }
};

QTEST_GUILESS_MAIN(TestAlerts)
#include "tst_alerts.moc"
