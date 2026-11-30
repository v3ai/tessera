// Phone: vCard parsing, the contact directory, call log and favorites persistence, call engine.
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QtTest>

#include "calllog.h"
#include "callengine.h"
#include "contactstore.h"
#include "favorites.h"
#include "phonenumber.h"
#include "vcard.h"

class TstStores : public QObject
{
    Q_OBJECT
private slots:
    void initTestCase() { qputenv("TESSERA_MOCK", "1"); }

    void vcardParsesTelTypesAndFolding()
    {
        const QString text =
            "BEGIN:VCARD\r\nVERSION:4.0\r\nUID:urn:uuid:abc-1\r\nFN:Ada Love\r\n lace\r\n"
            "TEL;TYPE=cell,voice:+1 555 0100\r\nTEL;TYPE=\"work\":tel:+1-555-0101\r\nTEL;VALUE=uri:5550102\r\n"
            "END:VCARD\r\n"
            "BEGIN:VCARD\r\nVERSION:3.0\r\nN:Berg;Jonas;;;\r\nitem1.TEL;type=HOME:0151 234\r\nEND:VCARD\r\n"
            "BEGIN:VCARD\r\nVERSION:4.0\r\nNOTE:nothing here\r\nEND:VCARD\r\n";
        const auto cards = phone::parseVCards(text);
        QCOMPARE(cards.size(), 2);
        QCOMPARE(cards[0].uid, QString("abc-1"));
        QCOMPARE(cards[0].name, QString("Ada Lovelace"));
        QCOMPARE(cards[0].numbers.size(), 3);
        QCOMPARE(cards[0].numbers[0].label, QString("mobile"));   // cell -> mobile
        QCOMPARE(cards[0].numbers[1].label, QString("work"));
        QCOMPARE(cards[0].numbers[1].number, QString("+1-555-0101"));
        QCOMPARE(cards[0].numbers[2].label, QString("phone"));
        QCOMPARE(cards[1].name, QString("Jonas Berg"));
        QCOMPARE(cards[1].numbers[0].label, QString("home"));
    }

    void numbersMatchByTail()
    {
        QVERIFY(phone::sameNumber("+49 151 2345678", "0151 2345678"));
        QVERIFY(!phone::sameNumber("+49 151 2345678", "0151 2345679"));
        QVERIFY(phone::sameNumber("112", "112"));
        QVERIFY(!phone::sameNumber("112", "911"));
        QVERIFY(!phone::sameNumber("112", "0112"));   // short codes are exact
        QVERIFY(!phone::sameNumber("", ""));
    }

    void contactStoreReadsDirectoryAndFilters()
    {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        auto write = [&](const QString &name, const QString &body) {
            QFile f(dir.filePath(name));
            QVERIFY(f.open(QIODevice::WriteOnly));
            f.write(body.toUtf8());
        };
        write("a.vcf", "BEGIN:VCARD\nVERSION:4.0\nUID:a\nFN:Zed Zimmer\nTEL;TYPE=mobile:+1 555 0111\nEND:VCARD\n");
        write("b.vcf", "BEGIN:VCARD\nVERSION:4.0\nUID:b\nFN:Alma Ek\nTEL;TYPE=home:+1 555 0222\nEND:VCARD\n");
        write("readme.txt", "ignored");
        ContactStore s;
        s.setDirectory(dir.path());
        QCOMPARE(s.count(), 2);
        QCOMPARE(s.index(0).data(Qt::UserRole + 2).toString(), QString("Alma Ek"));   // sorted
        QCOMPARE(s.index(0).data(Qt::UserRole + 5).toString(), QString("A"));
        QCOMPARE(s.nameFor("0155 50223"), QString());                                 // no match
        QCOMPARE(s.nameFor("+1 555 0222"), QString("Alma Ek"));
        QCOMPARE(s.contactFor("+15550111").value("label").toString(), QString("mobile"));

        s.setFilter("zim");
        QCOMPARE(s.count(), 1);
        QCOMPARE(s.total(), 2);
        s.setFilter("0222");   // by number digits
        QCOMPARE(s.count(), 1);
        QCOMPARE(s.get(0).value("uid").toString(), QString("b"));
        s.setFilter("");
        QCOMPARE(s.count(), 2);

        // A new file shows up after reload (the directory watcher does this in the app).
        write("c.vcf", "BEGIN:VCARD\nVERSION:4.0\nUID:c\nFN:Mo Lind\nTEL:+1 555 0333\nEND:VCARD\n");
        const int rev = s.revision();
        s.reload();
        QCOMPARE(s.count(), 3);
        QVERIFY(s.revision() > rev);
    }

    void contactStoreMockHasPeople()
    {
        ContactStore s;
        QVERIFY(s.count() >= 5);
        QCOMPARE(s.nameFor("+1 555 0142"), QString("Mira Okonkwo"));
    }

    void callLogPersistsAndFilters()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath("sub/recents.json");
        {
            CallLog log;
            log.clear();
            log.setStoragePath(path);
            QCOMPARE(log.count(), 0);
            log.add("+1 555 0100", "Ada", "out", 30, 1000);
            log.add("+1 555 0101", "", "missed", 0, 2000);
            log.add("+1 555 0100", "Ada", "in", 5, 3000);
            QCOMPARE(log.count(), 3);
            QCOMPARE(log.missedCount(), 1);
            QCOMPARE(log.get(0).value("time").toLongLong(), qint64(3000));   // newest first
            QCOMPARE(log.forNumber("5550100").size(), 2);

            CallLogFilter f;
            f.setSource(&log);
            QCOMPARE(f.count(), 3);
            f.setMissedOnly(true);
            QCOMPARE(f.count(), 1);
            QCOMPARE(f.get(0).value("number").toString(), QString("+1 555 0101"));
            f.removeAt(0);   // removes the missed one from the source
            QCOMPARE(log.count(), 2);
            QCOMPARE(f.count(), 0);
        }
        CallLog again;
        again.setStoragePath(path);
        QCOMPARE(again.count(), 2);
        again.add("+1 555 0109", "", "out", 0, 4000);
        QVERIFY(again.get(0).value("id").toLongLong() > again.get(1).value("id").toLongLong());   // ids continue
        again.removeNumber("+1 555 0100");
        QCOMPARE(again.count(), 1);
    }

    void callLogMockSeedIsDeterministic()
    {
        CallLog a, b;
        QVERIFY(a.count() >= 8);
        QCOMPARE(a.count(), b.count());
        QVERIFY(a.missedCount() >= 2);
        QVERIFY(a.storagePath().isEmpty());   // memory only in mock mode
    }

    void favoritesDedupeAndPersist()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath("fav.json");
        {
            Favorites f;
            f.clear();
            f.setStoragePath(path);
            QVERIFY(f.add("u1", "Ada", "+1 555 0100", "mobile"));
            QVERIFY(!f.add("u1", "Ada", "0155 50100", "mobile"));   // same number
            QVERIFY(f.add("u2", "Bo", "+1 555 0200", "home"));
            QVERIFY(f.contains("5550200"));
            f.move(1, 0);
            QCOMPARE(f.get(0).value("name").toString(), QString("Bo"));
        }
        Favorites g;
        g.setStoragePath(path);
        QCOMPARE(g.count(), 2);
        QCOMPARE(g.get(0).value("name").toString(), QString("Bo"));
        g.removeNumber("+1 555 0200");
        QCOMPARE(g.count(), 1);
    }

    void engineRunsAMockCall()
    {
        CallEngine e;
        e.setMockDelay(30);
        QSignalSpy finished(&e, &CallEngine::callFinished);
        QSignalSpy tones(&e, &CallEngine::toneRequested);
        QVERIFY(!e.present());
        QVERIFY(!e.dial("  "));
        QVERIFY(e.dial("+1 555 0100"));
        QCOMPARE(e.state(), CallEngine::Dialing);
        QVERIFY(e.present());
        QVERIFY(!e.dial("+1 555 0101"));   // one call at a time
        QTRY_COMPARE_WITH_TIMEOUT(e.state(), CallEngine::Active, 2000);

        e.sendDtmf("5");
        e.sendDtmf("x");   // not a key
        e.sendDtmf("#");
        QCOMPARE(e.dtmf(), QString("5#"));
        QCOMPARE(tones.size(), 2);

        e.setMuted(true);
        QVERIFY(e.muted());
        QVERIFY(e.canHold());
        e.toggleHold();
        QCOMPARE(e.state(), CallEngine::Held);
        QVERIFY(e.held());
        e.toggleHold();
        QCOMPARE(e.state(), CallEngine::Active);

        QTRY_VERIFY_WITH_TIMEOUT(e.duration() >= 1, 3000);
        e.hangup();
        QCOMPARE(e.state(), CallEngine::Ended);
        QCOMPARE(finished.size(), 1);
        QCOMPARE(finished.at(0).at(0).toString(), QString("+1 555 0100"));
        QCOMPARE(finished.at(0).at(1).toBool(), false);   // outgoing
        QCOMPARE(finished.at(0).at(2).toBool(), true);    // answered
        QVERIFY(finished.at(0).at(3).toInt() >= 1);
        QTRY_COMPARE_WITH_TIMEOUT(e.state(), CallEngine::Idle, 3000);
        QVERIFY(!e.present());
        QVERIFY(e.dtmf().isEmpty());
    }

    void engineHangupWhileDialingIsUnanswered()
    {
        CallEngine e;
        e.setMockDelay(200);
        QSignalSpy finished(&e, &CallEngine::callFinished);
        QVERIFY(e.dial("112"));
        e.hangup();
        QCOMPARE(finished.size(), 1);
        QCOMPARE(finished.at(0).at(2).toBool(), false);
        QCOMPARE(finished.at(0).at(3).toInt(), 0);
        QTRY_COMPARE_WITH_TIMEOUT(e.state(), CallEngine::Idle, 3000);
    }

    void engineReflectsACallStartedElsewhere()
    {
        CallEngine e;
        QSignalSpy finished(&e, &CallEngine::callFinished);
        e.simulateRemoteCall("+1 555 0178", true);
        QCOMPARE(e.state(), CallEngine::Active);
        QVERIFY(e.present());
        QVERIFY(e.incoming());
        QCOMPARE(e.number(), QString("+1 555 0178"));
        e.simulateRemoteHangup();
        QCOMPARE(finished.size(), 1);
        QCOMPARE(finished.at(0).at(1).toBool(), true);   // incoming
        QCOMPARE(finished.at(0).at(2).toBool(), true);   // it had been answered
        QTRY_COMPARE_WITH_TIMEOUT(e.state(), CallEngine::Idle, 3000);
    }
};

QTEST_MAIN(TstStores)
#include "tst_stores.moc"
