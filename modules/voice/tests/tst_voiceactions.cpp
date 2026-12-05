// Vera's data side: the shared address book (vCards), fuzzy app names against the mock app list,
// timers and alarms (clock arithmetic, persistence, ringing).
#include <QDir>
#include <QFile>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

#include "settingsstore.h"
#include "voiceactions.h"

class TestVoiceActions : public QObject
{
    Q_OBJECT

    static void writeCard(const QDir &dir, const QString &uid, const QByteArray &body)
    {
        QFile f(dir.filePath(uid + QStringLiteral(".vcf")));
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write("BEGIN:VCARD\r\nVERSION:4.0\r\nUID:" + uid.toUtf8() + "\r\n" + body + "END:VCARD\r\n");
    }

private Q_SLOTS:
    void init() { VoiceActions::instance()->clearTimers(); }

    void contactsFromVcards()
    {
        QTemporaryDir tmp;
        QVERIFY(tmp.isValid());
        const QDir d(tmp.path());
        writeCard(d, QStringLiteral("a1"), "FN:Ada Brandt\r\nN:Brandt;Ada;;;\r\nTEL;TYPE=home:+1 555 0100\r\nTEL;TYPE=cell:+1 555 0143\r\n");
        writeCard(d, QStringLiteral("b2"), "FN:Sam Okafor\r\nNICKNAME:Sammy\r\nTEL;TYPE=work:+1 555 0177\r\n");
        writeCard(d, QStringLiteral("c3"), "FN:Mom\r\nTEL;TYPE=\"cell,voice\":+1 555 0101\r\n");
        writeCard(d, QStringLiteral("d4"), "FN:No Number\r\n");
        QFile junk(d.filePath(QStringLiteral("junk.txt")));
        QVERIFY(junk.open(QIODevice::WriteOnly));
        junk.close();

        VoiceActions *a = VoiceActions::instance();
        a->setContactsDir(tmp.path());
        QCOMPARE(a->contactCount(), 4);
        QVariantList r = a->findContacts(QStringLiteral("ada"));
        QCOMPARE(r.size(), 1);
        QCOMPARE(r.first().toMap().value(QStringLiteral("name")).toString(), QStringLiteral("Ada Brandt"));
        QCOMPARE(r.first().toMap().value(QStringLiteral("number")).toString(), QStringLiteral("+1 555 0143")); // the mobile one
        QCOMPARE(a->findContacts(QStringLiteral("brandt")).size(), 1);
        QCOMPARE(a->findContacts(QStringLiteral("Sam Okafor")).first().toMap().value(QStringLiteral("name")).toString(), QStringLiteral("Sam Okafor"));
        QCOMPARE(a->findContacts(QStringLiteral("sammy")).first().toMap().value(QStringLiteral("name")).toString(), QStringLiteral("Sam Okafor")); // nickname
        QCOMPARE(a->findContacts(QStringLiteral("mum")).first().toMap().value(QStringLiteral("name")).toString(), QStringLiteral("Mom"));   // family word
        QCOMPARE(a->findContacts(QStringLiteral("mother")).size(), 1);
        QVERIFY(a->findContacts(QStringLiteral("zebediah")).isEmpty());
        QVERIFY(a->findContacts(QString()).isEmpty());

        // a new file shows up without restarting
        writeCard(d, QStringLiteral("e5"), "FN:Priya Nair\r\nTEL:+1 555 0199\r\n");
        QCOMPARE(a->findContacts(QStringLiteral("priya")).size(), 1);

        // "mom I'll be late" -> the longest leading words that name a contact
        QVariantMap s = a->splitRecipient(QStringLiteral("mom I'll be late"));
        QCOMPARE(s.value(QStringLiteral("contact")).toString(), QStringLiteral("mom"));
        QCOMPARE(s.value(QStringLiteral("message")).toString(), QStringLiteral("I'll be late"));
        s = a->splitRecipient(QStringLiteral("ada brandt see you at eight"));
        QCOMPARE(s.value(QStringLiteral("contact")).toString(), QStringLiteral("ada brandt"));
        QCOMPARE(s.value(QStringLiteral("message")).toString(), QStringLiteral("See you at eight"));
        s = a->splitRecipient(QStringLiteral("priya that dinner is ready"));
        QCOMPARE(s.value(QStringLiteral("message")).toString(), QStringLiteral("Dinner is ready"));
        s = a->splitRecipient(QStringLiteral("zebediah hello"));
        QCOMPARE(s.value(QStringLiteral("message")).toString(), QString());
        a->setContactsDir(QString());
    }

    void emergencyNumbers()
    {
        VoiceActions *a = VoiceActions::instance();
        QVERIFY(a->isEmergencyNumber(QStringLiteral("911")));
        QVERIFY(a->isEmergencyNumber(QStringLiteral("1 1 2")));
        QVERIFY(!a->isEmergencyNumber(QStringLiteral("5550100")));
    }

    void appsMatchFuzzily_data()
    {
        QTest::addColumn<QString>("spoken");
        QTest::addColumn<QString>("name");
        QTest::newRow("exact") << "camera" << "Camera";
        QTest::newRow("case") << "Calendar" << "Calendar";
        QTest::newRow("typo calender") << "calender" << "Calendar";
        QTest::newRow("typo setings") << "setings" << "Settings";
        QTest::newRow("typo brouser") << "brouser" << "Browser";
        QTest::newRow("typo calculater") << "calculater" << "Calculator";
        QTest::newRow("generic name dialer") << "dialer" << "Phone";
        QTest::newRow("wifi settings") << "wifi settings" << "Settings";
        QTest::newRow("none") << "flux capacitor" << "";
    }
    void appsMatchFuzzily()
    {
        QFETCH(QString, spoken);
        QFETCH(QString, name);
        const QVariantMap m = VoiceActions::instance()->resolveApp(spoken);
        QCOMPARE(m.value(QStringLiteral("name")).toString(), name);
    }

    void secondsUntilClock()
    {
        VoiceActions *a = VoiceActions::instance();
        const QDateTime now(QDate(2026, 6, 1), QTime(10, 30), QTimeZone::UTC);
        QCOMPARE(a->secondsUntil(now, 11, 0, false), 30 * 60);
        QCOMPARE(a->secondsUntil(now, 7, 0, false), int((20 * 60 + 30) * 60));   // tomorrow
        QCOMPARE(a->secondsUntil(now, 10, 30, false), 24 * 3600);                // now means tomorrow
        QCOMPARE(a->secondsUntil(now, 7, 0, true), int(8.5 * 3600));              // 7: 19:00 comes before tomorrow 7:00
        QCOMPARE(a->secondsUntil(now, 11, 0, true), 30 * 60);                    // 11: in half an hour
        QCOMPARE(a->secondsUntil(now, 5, 0, true), int((6 * 60 + 30) * 60));     // 5: 17:00 comes first
        QCOMPARE(a->secondsUntil(now, 12, 0, true), int(90 * 60));               // 12: noon
        QCOMPARE(a->secondsUntil(now, 0, 0, false), int(13.5 * 3600));
    }

    void timersRingAndCancel()
    {
        VoiceActions *a = VoiceActions::instance();
        QSignalSpy fired(a, &VoiceActions::fired);
        a->addTimer(1, QStringLiteral("timer"), QString());
        a->addTimer(3600, QStringLiteral("alarm"), QString());
        QCOMPARE(a->timerCount(), 2);
        QCOMPARE(a->secondsLeft(QStringLiteral("alarm")) / 600, 6);
        QVERIFY(fired.wait(3000));
        QCOMPARE(fired.first().at(0).toString(), QStringLiteral("timer"));
        QCOMPARE(fired.first().at(2).toInt(), 1);
        QCOMPARE(a->timerCount(), 1);
        QCOMPARE(a->secondsLeft(QStringLiteral("timer")), -1);
        QCOMPARE(a->cancelAll(QStringLiteral("timer")), 0);
        QCOMPARE(a->cancelAll(QStringLiteral("alarm")), 1);
        QCOMPARE(a->timerCount(), 0);
        a->addTimer(60, QStringLiteral("timer"), QString());
        a->addTimer(90, QStringLiteral("timer"), QString());
        QCOMPARE(a->cancelAll(), 2);
    }

    void fireNowRings()
    {
        VoiceActions *a = VoiceActions::instance();
        QSignalSpy fired(a, &VoiceActions::fired);
        const QVariantMap t = a->addTimer(300, QStringLiteral("timer"), QString());
        a->fireNow(t.value(QStringLiteral("id")).toString());
        QCOMPARE(fired.count(), 1);
        QCOMPARE(a->timerCount(), 0);
    }

    // ---- review item 4: voice.timers survives a restart; overdue entries are never dropped silently
    void timersPersistAndRestore()
    {
        VoiceActions *a = VoiceActions::instance();
        a->addTimer(600, QStringLiteral("timer"), QString());
        a->addTimer(7200, QStringLiteral("alarm"), QString());
        const QVariantList saved = SettingsStore::instance()->value(QStringLiteral("voice.timers")).toList();
        QCOMPARE(saved.size(), 2);
        a->reload(); // as after a restart: the in-memory list is gone, the saved one is read
        QCOMPARE(a->timerCount(), 2);
        QVERIFY(a->secondsLeft(QStringLiteral("timer")) > 590);
        QVERIFY(a->secondsLeft(QStringLiteral("alarm")) > 7190);
        QVERIFY(a->takeMissed().isEmpty());
        QCOMPARE(a->cancelAll(), 2);
        QCOMPARE(SettingsStore::instance()->value(QStringLiteral("voice.timers")).toList().size(), 0);
    }

    void overdueEntriesRingOrBecomeANotification()
    {
        VoiceActions *a = VoiceActions::instance();
        const qint64 now = QDateTime::currentMSecsSinceEpoch();
        auto entry = [&](const QString &id, const QString &kind, qint64 lateMs, int seconds) {
            QVariantMap m;
            m.insert(QStringLiteral("id"), id);
            m.insert(QStringLiteral("kind"), kind);
            m.insert(QStringLiteral("label"), QString());
            m.insert(QStringLiteral("endMs"), now - lateMs);
            m.insert(QStringLiteral("seconds"), seconds);
            return m;
        };
        SettingsStore::instance()->setValue(
            QStringLiteral("voice.timers"),
            QVariantList{entry(QStringLiteral("a"), QStringLiteral("alarm"), 5 * 60 * 1000, 0),     // 5 min late: rings
                         entry(QStringLiteral("b"), QStringLiteral("timer"), 90 * 60 * 1000, 300),  // 90 min late: rings
                         entry(QStringLiteral("c"), QStringLiteral("alarm"), 3 * 3600 * 1000, 0),   // 3 h late: notification
                         entry(QStringLiteral("d"), QStringLiteral("alarm"), -3600 * 1000, 0)});    // still ahead: kept
        const int notified = a->notificationCount();
        a->reload();
        QCOMPARE(a->timerCount(), 1);
        QCOMPARE(SettingsStore::instance()->value(QStringLiteral("voice.timers")).toList().size(), 1);
        const QVariantList missed = a->takeMissed();
        QCOMPARE(missed.size(), 2);
        QCOMPARE(missed.at(0).toMap().value(QStringLiteral("kind")).toString(), QStringLiteral("alarm"));
        QVERIFY(missed.at(0).toMap().value(QStringLiteral("lateSec")).toInt() >= 300);
        QCOMPARE(missed.at(1).toMap().value(QStringLiteral("seconds")).toInt(), 300);
        QCOMPARE(a->notificationCount(), notified + 1);
        QVERIFY(a->lastNotification().startsWith(QStringLiteral("Missed alarm")));
        QVERIFY(a->takeMissed().isEmpty()); // each entry is reported once
        a->cancelAll();
    }

    void ringingFlag()
    {
        VoiceActions *a = VoiceActions::instance();
        QSignalSpy spy(a, &VoiceActions::ringingChanged);
        const int starts = a->ringStarts();
        a->startRinging();
        a->startRinging(); // idempotent
        QVERIFY(a->ringing());
        QCOMPARE(a->ringStarts(), starts + 1);
        a->stopRinging();
        QVERIFY(!a->ringing());
        QCOMPARE(spy.count(), 2);
    }

    void ambiguousAppListsTheOptions()
    {
        const QVariantMap m = VoiceActions::instance()->resolveApp(QStringLiteral("pho"));
        QVERIFY(m.value(QStringLiteral("ambiguous")).toBool());
        QStringList names;
        for (const QVariant &o : m.value(QStringLiteral("options")).toList())
            names << o.toMap().value(QStringLiteral("name")).toString();
        QVERIFY(names.contains(QStringLiteral("Phone")) && names.contains(QStringLiteral("Photos")));
        QVERIFY(!VoiceActions::instance()->resolveApp(QStringLiteral("camera")).value(QStringLiteral("ambiguous")).toBool());
    }

    // ---- review fixes: resume from suspend, the in-process ring tone, the sleep inhibitor
    void resumeAfterALongGapRingsImmediately()
    {
        VoiceActions *a = VoiceActions::instance();
        QSignalSpy fired(a, &VoiceActions::fired);
        a->addTimer(3600, QStringLiteral("alarm"), QString());
        a->addTimer(7200 * 10, QStringLiteral("timer"), QString());
        QCOMPARE(fired.count(), 0);
        // the phone slept for 2 h: the monotonic timer stood still, the wall clock did not
        a->shiftEntriesForTesting(2 * 3600 * 1000);
        QCOMPARE(fired.count(), 0);
        a->resumed();
        QCOMPARE(fired.count(), 1);
        QCOMPARE(fired.first().at(0).toString(), QStringLiteral("alarm"));
        QCOMPARE(a->timerCount(), 1); // the far one is re-armed
        a->cancelAll();
    }

    void sleepInhibitorWhileSomethingIsDueSoon()
    {
        VoiceActions *a = VoiceActions::instance();
        QVERIFY(!a->sleepInhibited());
        a->addTimer(3600, QStringLiteral("alarm"), QString());
        QVERIFY(a->sleepInhibited());
        a->cancelAll();
        QVERIFY(!a->sleepInhibited());
        a->addTimer(20 * 3600, QStringLiteral("alarm"), QString()); // too far away to hold the phone awake
        QVERIFY(!a->sleepInhibited());
        a->cancelAll();
    }

    void ringToneStartsAndStopsThePlayer()
    {
        VoiceActions *a = VoiceActions::instance();
        QVERIFY(!a->playerRunning());
        a->startRinging();
        QVERIFY(a->playerRunning());
        a->stopRinging();
        QVERIFY(!a->playerRunning());
    }

    void failingAudioIsRetriedAtMostOncePerSecond()
    {
        VoiceActions *a = VoiceActions::instance();
        a->setPlaybackFailsForTesting(true);
        const int before = a->playAttempts();
        a->startRinging();
        QVERIFY(!a->playerRunning());
        QTest::qWait(2500);
        const int tries = a->playAttempts() - before;
        QVERIFY2(tries >= 2 && tries <= 4, qPrintable(QString::number(tries))); // 1 + one per second, no tight loop
        a->setPlaybackFailsForTesting(false);
        QTest::qWait(1200); // the next retry succeeds
        QVERIFY(a->playerRunning());
        a->stopRinging();
        QVERIFY(!a->playerRunning());
        QVERIFY(!QFileInfo::exists(QDir::tempPath() + QStringLiteral("/tessera-vera-ring-u.wav"))); // no predictable temp file
    }
};

QTEST_MAIN(TestVoiceActions)
#include "tst_voiceactions.moc"
