// SPDX-License-Identifier: GPL-3.0-or-later
// Seam: apps post desktop notifications, the shell's notification server files them.
//
// The server is the shell's real NotificationStore in its own process (notifd helper) on a
// private D-Bus session. Messages (an incoming SMS), Reminders (a due reminder) and Clock (a
// timer going off) post through their real code paths. For each one the test checks what the
// shell needs to do its job:
//   * the desktop-entry hint names an installed app (the .desktop id, so the home screen badge
//     lands on that icon and a tap launches that app),
//   * the notification offers the "default" action (a tap activates it),
//   * the badge map has that app id,
//   * a tap (NotificationStore.activate, as NotificationActions does after the launch) reaches the
//     app as ActionInvoked("default"): Messages opens the conversation.
#include <QDBusConnection>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QtTest>

#include "alarmmanager.h"
#include "appmodel.h"
#include "messagesservice.h"
#include "remindernotifier.h"
#include "reminderstore.h"

class TstSeamNotifications : public QObject
{
    Q_OBJECT
    QProcess m_daemon, m_notifd;
    QTemporaryDir m_tmp;

    QByteArray ask(const QByteArray &cmd)
    {
        m_notifd.write(cmd + '\n');
        if (!m_notifd.waitForReadyRead(8000))
            return {};
        return m_notifd.readLine().trimmed();
    }
    QJsonArray list() { return QJsonDocument::fromJson(ask("list")).array(); }
    QJsonObject find(const QString &appId)
    {
        for (const QJsonValue &v : list())
            if (v.toObject().value("appId").toString() == appId)
                return v.toObject();
        return {};
    }
    static bool hasDefault(const QJsonObject &n)
    {
        for (const QJsonValue &a : n.value("actions").toArray())
            if (a.toString() == QLatin1String("default"))
                return true;
        return false;
    }
    QJsonObject badges() { return QJsonDocument::fromJson(ask("badges")).object(); }

private Q_SLOTS:
    void initTestCase()
    {
        QVERIFY(m_tmp.isValid());
        m_daemon.start(QStringLiteral("dbus-daemon"),
                       {QStringLiteral("--session"), QStringLiteral("--nofork"), QStringLiteral("--print-address=1"),
                        QStringLiteral("--address=unix:tmpdir=/tmp")});
        if (!m_daemon.waitForStarted() || !m_daemon.waitForReadyRead(5000))
            QSKIP("dbus-daemon not available");
        const QByteArray addr = m_daemon.readLine().trimmed();
        QVERIFY(addr.startsWith("unix:"));
        qputenv("DBUS_SESSION_BUS_ADDRESS", addr);

        // The shell's notification server, as its own process.
        QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
        env.insert(QStringLiteral("XDG_STATE_HOME"), m_tmp.path());
        m_notifd.setProcessEnvironment(env);
        m_notifd.setProcessChannelMode(QProcess::ForwardedErrorChannel);
        m_notifd.start(QStringLiteral(TESSERA_TESTS_DIR "/tessera_seam_notifd"));
        QVERIFY(m_notifd.waitForStarted());
        QVERIFY2(m_notifd.waitForReadyRead(8000), "notification server did not start");
        QCOMPARE(m_notifd.readLine().trimmed(), QByteArray("ready"));

        // No audio player may start for the alarm tone.
        qputenv("PATH", QByteArray());
    }
    void cleanupTestCase()
    {
        if (m_notifd.state() != QProcess::NotRunning) {
            m_notifd.write("quit\n");
            m_notifd.waitForFinished(3000);
            m_notifd.kill();
        }
        m_daemon.terminate();
        m_daemon.waitForFinished(3000);
    }

    void everyPostedAppIdIsAnInstalledApp()
    {
        // The set of ids the home screen can badge. (Checked again for each poster below.)
        AppModel *apps = AppModel::instance();
        apps->setApplicationDirs({QStringLiteral(TESSERA_APPS_DESKTOP_DIR)});
        QVERIFY(apps->indexOf(QStringLiteral("org.tessera.Messages")) >= 0);
        QVERIFY(apps->indexOf(QStringLiteral("org.tessera.Reminders")) >= 0);
        QVERIFY(apps->indexOf(QStringLiteral("org.tessera.Clock")) >= 0);
    }

    void messagesIncomingSmsBecomesATappableBadgedNotification()
    {
        QTemporaryDir data, contacts;
        MessagesService svc;
        svc.setMock(true);   // the simulated radio ...
        svc.setSeedMock(false);
        svc.setDataDir(data.path());
        svc.setContactsDir(contacts.path());
        svc.componentComplete();
        svc.setMock(false);  // ... but the real notification path (desktop session bus)
        svc.setAppActive(false);   // the app is in the background: a message notifies

        QSignalSpy opened(&svc, &MessagesService::openRequested);
        svc.simulateIncoming(QStringLiteral("+15550177"), QStringLiteral("Are you there?"));
        QTRY_VERIFY_WITH_TIMEOUT(!find(QStringLiteral("org.tessera.Messages")).isEmpty(), 5000);
        const QJsonObject n = find(QStringLiteral("org.tessera.Messages"));
        QCOMPARE(n.value("summary").toString(), svc.displayName(QStringLiteral("+15550177")));
        QCOMPARE(n.value("body").toString(), QStringLiteral("Are you there?"));
        QCOMPARE(n.value("category").toString(), QStringLiteral("im.received"));
        QVERIFY(hasDefault(n));
        QCOMPARE(badges().value("org.tessera.Messages").toInt(), 1);

        // The user taps it in the shell.
        QCOMPARE(ask("activate " + QByteArray::number(n.value("id").toInt())), QByteArray("ok"));
        QTRY_COMPARE_WITH_TIMEOUT(opened.size(), 1, 5000);
        QCOMPARE(opened.first().first().toString(), svc.keyFor(QStringLiteral("+15550177")));
        QTRY_VERIFY_WITH_TIMEOUT(badges().value("org.tessera.Messages").toInt() == 0, 5000);   // activated = gone
    }

    void remindersDueReminderIsFiledUnderReminders()
    {
        ReminderStore store{ReminderStore::Blank{}};
        store.openMemory(false);
        store.setMock(false);   // real delivery
        const QDateTime now = QDateTime(QDate(2026, 6, 1), QTime(10, 30));
        store.setNow(now);
        store.add(store.defaultListId(), QStringLiteral("Water the plants"),
                  {{"due", now.addSecs(-60).toString(QStringLiteral("yyyy-MM-ddTHH:mm:ss"))}, {"hasTime", true}});
        ReminderNotifier notifier;
        notifier.setStore(&store);
        QCOMPARE(notifier.check(), 1);   // delivered over the bus (the call is synchronous)

        const QJsonObject n = find(QStringLiteral("org.tessera.Reminders"));
        QVERIFY(!n.isEmpty());
        QCOMPARE(n.value("summary").toString(), QStringLiteral("Water the plants"));
        QCOMPARE(n.value("category").toString(), QStringLiteral("reminder"));
        QVERIFY2(hasDefault(n), "a tap needs a default action");
        QCOMPARE(badges().value("org.tessera.Reminders").toInt(), 1);
        QCOMPARE(notifier.check(), 0);   // not announced twice
    }

    void clockTimerAndAlarmAreFiledUnderClock()
    {
        AlarmManager::Options o;
        o.mock = false;
        o.storePath = m_tmp.path() + QStringLiteral("/clock.json");
        o.unitDir = m_tmp.path() + QStringLiteral("/units");
        o.systemctl = false;
        o.autoTick = false;
        AlarmManager clock(o);
        QVERIFY(!QDBusConnection::sessionBus().lastError().isValid());
        clock.ringTimer(QStringLiteral("Tea"));
        QTRY_VERIFY_WITH_TIMEOUT(!find(QStringLiteral("org.tessera.Clock")).isEmpty(), 5000);
        const QJsonObject n = find(QStringLiteral("org.tessera.Clock"));
        QVERIFY2(!n.isEmpty(), "Clock's notification carries no desktop-entry");
        QCOMPARE(n.value("category").toString(), QStringLiteral("alarm"));
        QCOMPARE(n.value("urgency").toInt(), 2);   // critical: stays until dealt with
        QVERIFY2(hasDefault(n), "a tap needs a default action");
        QCOMPARE(badges().value("org.tessera.Clock").toInt(), 1);
    }

    void everyBadgedAppIsOnTheHomeScreen()
    {
        AppModel *apps = AppModel::instance();
        const QJsonObject b = badges();
        QVERIFY(b.contains("org.tessera.Reminders") && b.contains("org.tessera.Clock"));
        for (auto it = b.begin(); it != b.end(); ++it)
            QVERIFY2(apps->indexOf(it.key()) >= 0, qPrintable(it.key() + " is not an installed app id"));
    }
};

QTEST_MAIN(TstSeamNotifications)
#include "tst_seam_notifications.moc"
