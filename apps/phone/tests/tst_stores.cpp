// Phone: vCard parsing, the contact directory, call log and favorites persistence, call engine.
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QtTest>

#include "callbackend.h"
#include "calllog.h"
#include "callengine.h"
#include "contactstore.h"
#include "favorites.h"
#include "phonelinks.h"
#include "phonenumber.h"
#include "phonesettings.h"
#include "vcard.h"

// A scripted backend: the tests emit what ModemManager would.
class FakeBackend : public CallBackend
{
    Q_OBJECT
public:
    bool up = true;
    QStringList dialed;
    bool available() const override { return up; }
    void dial(const QString &n) override { dialed << n; }
    void hangup() override {}
    void sendDtmf(const QString &) override {}
    void report(int st, const QString &n, bool in = false) { emit callChanged(st, n, in); }
};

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
        QCOMPARE(cards[0].numbers[2].label, QString("other"));   // untyped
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

    void vcardReadsTheWholeCard()
    {
        const QString text =
            "BEGIN:VCARD\r\nVERSION:4.0\r\nUID:x\r\nFN:Dr. Ada Brandt\r\nN:Brandt;Ada;Maria;Dr.;\r\n"
            "ORG:Brandt Cycles;Workshop\r\nTITLE:Lead\r\nNICKNAME:Addy\r\n"
            "TEL;TYPE=iphone:+1 555 0100\r\nTEL;TYPE=FAX:+1 555 0101\r\n"
            "EMAIL;TYPE=work:ada@brandt.example\r\nEMAIL:a@b.example\r\n"
            "ADR;TYPE=home:;;14 Cobble Lane\\, Unit 2;Portland;OR;97201;United States\r\n"
            "BDAY:--0315\r\nNOTE:Line one\\nLine two\\; ok\r\nEND:VCARD\r\n"
            "BEGIN:VCARD\r\nVERSION:4.0\r\nORG:Northway Clinic\r\nTEL:+44 555 0111\r\nEND:VCARD\r\n";
        const auto cards = phone::parseVCards(text);
        QCOMPARE(cards.size(), 2);
        const phone::VCard &a = cards[0];
        QCOMPARE(a.name, QString("Ada Maria Brandt"));   // given + family, not FN
        QCOMPARE(a.given, QString("Ada Maria"));
        QCOMPARE(a.family, QString("Brandt"));
        QCOMPARE(a.org, QString("Brandt Cycles"));
        QCOMPARE(a.title, QString("Lead"));
        QCOMPARE(a.nickname, QString("Addy"));
        QCOMPARE(a.numbers[0].label, QString("other"));
        QCOMPARE(a.numbers[1].label, QString("fax"));
        QCOMPARE(a.emails.size(), 2);
        QCOMPARE(a.emails[0].label, QString("work"));
        QCOMPARE(a.addresses.size(), 1);
        QCOMPARE(a.addresses[0].value, QString("14 Cobble Lane, Unit 2\nPortland OR 97201\nUnited States"));
        QCOMPARE(a.birthday, QString("--03-15"));
        QCOMPARE(a.note, QString("Line one\nLine two; ok"));
        QCOMPARE(cards[1].name, QString("Northway Clinic"));   // company only
        QCOMPARE(phone::sectionOf(cards[1]), QString("N"));
        QCOMPARE(phone::sectionOf(a), QString("B"));            // by family name
    }

    void contactStoreSortsByFamilyAndPutsSymbolsLast()
    {
        QTemporaryDir dir;
        auto write = [&](const QString &name, const QString &body) {
            QFile f(dir.filePath(name));
            QVERIFY(f.open(QIODevice::WriteOnly));
            f.write(body.toUtf8());
        };
        write("1.vcf", "BEGIN:VCARD\nUID:1\nN:Zeta;Ann;;;\nTEL:1\nEND:VCARD\n");
        write("2.vcf", QString::fromUtf8("BEGIN:VCARD\nUID:2\nN:\xc3\x89" "cole;Zed;;;\nTEL:2\nEND:VCARD\n"));   // accent ignored: E
        write("3.vcf", "BEGIN:VCARD\nUID:3\nFN:4 Seasons\nTEL:3\nEND:VCARD\n");
        write("4.vcf", "BEGIN:VCARD\nUID:4\nN:Adams;Bo;;;\nTEL:4\nEND:VCARD\n");
        ContactStore s;
        s.setDirectory(dir.path());
        QCOMPARE(s.count(), 4);
        QCOMPARE(s.get(0).value("uid").toString(), QString("4"));
        QCOMPARE(s.get(1).value("uid").toString(), QString("2"));
        QCOMPARE(s.get(3).value("uid").toString(), QString("3"));
        QCOMPARE(s.sections(), QStringList({ "A", "E", "Z", "#" }));
        QCOMPARE(s.rowForSection("Z"), 2);
        QCOMPARE(s.rowForSection("Q"), -1);
        QCOMPARE(s.index(0).data(Qt::UserRole + 6).toString(), QString("Bo"));      // lead
        QCOMPARE(s.index(0).data(Qt::UserRole + 7).toString(), QString("Adams"));   // bold
    }

    void contactStoreMockIsTheSharedBook()
    {
        ContactStore s;
        QCOMPARE(s.count(), 37);   // the Contacts app's mock people
        QCOMPARE(s.nameFor("+1 555 0101"), QString("Amir Haddad"));
        QCOMPARE(s.nameFor("+15550101"), QString("Amir Haddad"));
        QCOMPARE(s.get(0).value("name").toString(), QString("Zoe Abernathy"));   // sorted by family name
        QCOMPARE(s.me().value("name").toString(), QString("Sam Rivera"));
        const QVariantMap ada = s.contact("mock-01");
        QCOMPARE(ada.value("name").toString(), QString("Ada Brandt"));
        QCOMPARE(ada.value("numbers").toList().size(), 2);
        QCOMPARE(ada.value("emails").toList().size(), 2);
        QCOMPARE(ada.value("addresses").toList().size(), 1);
        QCOMPARE(ada.value("birthday").toString(), QString("1988-03-15"));
        QVERIFY(ada.value("note").toString().contains("\n"));
        QVERIFY(s.contact("nobody").isEmpty());
        s.setFilter("brandt.example");   // e-mail
        QCOMPARE(s.count(), 1);
        s.setFilter("Northway");         // company
        QCOMPARE(s.count(), 1);
        s.setFilter("");
    }

    void contactStorePrefersTheExactNumberOnAmbiguousTails()
    {
        QTemporaryDir dir;
        auto write = [&](const QString &name, const QString &body) {
            QFile f(dir.filePath(name));
            QVERIFY(f.open(QIODevice::WriteOnly));
            f.write(body.toUtf8());
        };
        // Both end in 151 2345678: "Aa" sorts first, but "Zz" stored exactly these digits.
        write("a.vcf", "BEGIN:VCARD\nUID:a\nN:Aa;Ann;;;\nTEL:+49 151 2345678\nEND:VCARD\n");
        write("z.vcf", "BEGIN:VCARD\nUID:z\nN:Zz;Zed;;;\nTEL:0151 2345678\nEND:VCARD\n");
        ContactStore s;
        s.setDirectory(dir.path());
        QCOMPARE(s.contactFor("01512345678").value("uid").toString(), QString("z"));
        QCOMPARE(s.contactFor("+491512345678").value("uid").toString(), QString("a"));
        QCOMPARE(s.contactFor("1512345678").value("uid").toString(), QString("a"));   // neither exact: first
    }

    void contactStoreReadsMyCard()
    {
        QTemporaryDir root;
        QVERIFY(QDir().mkpath(root.filePath("contacts")));
        QFile f(root.filePath("contacts-me.vcf"));
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write("BEGIN:VCARD\nUID:me\nN:Owner;Olga;;;\nTEL:+1 555 0999\nEND:VCARD\n");
        f.close();
        ContactStore s;
        s.setDirectory(root.filePath("contacts"));
        QCOMPARE(s.total(), 0);                                   // never listed
        QCOMPARE(s.me().value("name").toString(), QString("Olga Owner"));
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

            RecentsModel f;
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

    void recentsCoalesceAdjacentCallsOfOneKindAndDay()
    {
        CallLog log;
        log.clear();
        const qint64 day = QDateTime(QDate(2026, 3, 2), QTime(12, 0)).toMSecsSinceEpoch();
        log.add("+1 555 0101", "", "missed", 0, day - 3000000);
        log.add("+15550101", "", "missed", 0, day - 2000000);   // same number in another shape
        log.add("+1 555 0101", "", "missed", 0, day - 1000000);
        RecentsModel m;
        m.setSource(&log);
        QCOMPARE(m.count(), 1);
        QCOMPARE(m.get(0).value("count").toInt(), 3);
        QCOMPARE(m.get(0).value("time").toLongLong(), day - 1000000);   // newest
        QCOMPARE(m.get(0).value("calls").toList().size(), 3);
        const qint64 key = m.get(0).value("key").toLongLong();

        QSignalSpy inserted(&m, &QAbstractItemModel::rowsInserted);
        QSignalSpy reset(&m, &QAbstractItemModel::modelReset);
        QSignalSpy changed(&m, &QAbstractItemModel::dataChanged);
        log.add("+1 555 0101", "", "in", 30, day);              // answered: a new row on top
        QCOMPARE(m.count(), 2);
        QCOMPARE(inserted.size(), 1);
        QCOMPARE(reset.size(), 0);
        QCOMPARE(m.rowOfKey(key), 1);
        log.add("+1 555 0101", "", "in", 30, day + 1000);        // joins the top row
        QCOMPARE(m.count(), 2);
        QCOMPARE(m.get(0).value("count").toInt(), 2);
        QVERIFY(changed.size() >= 1);
        log.add("+1 555 0101", "", "in", 30, day + 86400000);    // next day: its own row
        QCOMPARE(m.count(), 3);

        m.setMissedOnly(true);
        QCOMPARE(m.count(), 1);
        QCOMPARE(m.get(0).value("key").toLongLong(), key);
        m.removeKey(key);                                        // deletes all three calls
        QCOMPARE(m.count(), 0);
        QCOMPARE(log.count(), 3);
        QCOMPARE(log.missedCount(), 0);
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
            QVERIFY(!f.add("u1", "Ada", "1 555 0100", "mobile"));   // same number, same action
            QVERIFY(f.add("u1", "Ada", "+1 555 0100", "mobile", "message"));   // a message favorite too
            QVERIFY(f.contains("+1 555 0100", "message"));
            f.removeNumber("+1 555 0100", "message");
            QVERIFY(!f.contains("+1 555 0100", "message"));
            QVERIFY(f.contains("+1 555 0100"));
            QVERIFY(f.add("u2", "Bo", "+1 555 0200", "home"));
            QVERIFY(f.contains("5550200"));
            f.move(1, 0);
            QCOMPARE(f.get(0).value("name").toString(), QString("Bo"));
        }
        Favorites g;
        g.setStoragePath(path);
        QCOMPARE(g.count(), 2);
        QCOMPARE(g.get(0).value("name").toString(), QString("Bo"));
        QCOMPARE(g.get(0).value("action").toString(), QString("call"));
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
    void dialableNormalisesNumbers()
    {
        QCOMPARE(phone::dialable("+1 555 0142"), QString("+15550142"));
        QCOMPARE(phone::dialable("(555) 123-4567"), QString("5551234567"));
        QCOMPARE(phone::dialable("0151-2345678"), QString("01512345678"));
        QCOMPARE(phone::dialable("12+3"), QString("123"));      // + only at the start
        QCOMPARE(phone::dialable("*#06#"), QString("*#06#"));
        QVERIFY(phone::isServiceCode("*#06#"));
        QVERIFY(phone::isServiceCode("*100#"));
        QVERIFY(!phone::isServiceCode("112"));
        QVERIFY(!phone::isServiceCode("#"));
    }

    void engineSendsNormalisedNumbersAndRejectsServiceCodes()
    {
        CallEngine e;
        auto *b = new FakeBackend;
        e.useBackend(b);
        QVERIFY(e.dial("+1 (555) 014-2"));
        QCOMPARE(b->dialed, QStringList { "+15550142" });
        b->report(CallBackend::Dialing, "+15550142");
        QCOMPARE(e.number(), QString("+1 (555) 014-2"));   // what the user typed stays on screen
        b->report(CallBackend::Ended, "+15550142");
        QTRY_COMPARE_WITH_TIMEOUT(e.state(), CallEngine::Idle, 3000);
        QVERIFY(!e.dial("*#06#"));
        QCOMPARE(b->dialed.size(), 1);
        QCOMPARE(e.state(), CallEngine::Ended);
        QVERIFY(!e.failure().isEmpty());
        QTRY_COMPARE_WITH_TIMEOUT(e.state(), CallEngine::Idle, 4000);
        delete b;
    }

    // ModemManager's order for an outgoing call: the backend maps UNKNOWN to dialing, so the engine
    // sees Dialing -> Dialing -> Ringing -> Active -> Ended and logs the call exactly once.
    void engineLogsAnOutgoingCallOnce()
    {
        CallEngine e;
        auto *b = new FakeBackend;
        e.useBackend(b);
        QSignalSpy finished(&e, &CallEngine::callFinished);
        QVERIFY(e.dial("5550100"));
        b->report(CallBackend::Dialing, "5550100");   // UNKNOWN (new outgoing)
        b->report(CallBackend::Dialing, "5550100");   // DIALING
        b->report(CallBackend::Ringing, "5550100");
        b->report(CallBackend::Active, "5550100");
        QCOMPARE(finished.size(), 0);
        b->report(CallBackend::Ended, "5550100");
        QCOMPARE(finished.size(), 1);
        QVERIFY(finished.at(0).at(4).toLongLong() > 0);   // start time
        QTRY_COMPARE_WITH_TIMEOUT(e.state(), CallEngine::Idle, 3000);
        delete b;
    }

    void engineShowsAFailedDialWithoutLogging()
    {
        CallEngine e;
        auto *b = new FakeBackend;
        e.useBackend(b);
        QSignalSpy finished(&e, &CallEngine::callFinished);
        QVERIFY(e.dial("5550100"));
        emit b->failed("5550100", "No SIM");
        QCOMPARE(e.state(), CallEngine::Ended);
        QCOMPARE(e.failure(), QString("No SIM"));
        QCOMPARE(e.number(), QString("5550100"));
        QCOMPARE(finished.size(), 0);
        QTRY_COMPARE_WITH_TIMEOUT(e.state(), CallEngine::Idle, 4000);
        QVERIFY(e.failure().isEmpty());
        b->up = false;   // no modem at all
        QVERIFY(!e.available());
        QVERIFY(!e.dial("5550100"));
        QCOMPARE(e.failure(), QString("No cellular service"));
        QCOMPARE(b->dialed.size(), 1);
        delete b;
    }

    void engineFollowsTheAudioDaemonNotItsOwnGuess()
    {
        CallEngine e;
        auto *b = new FakeBackend;
        e.useBackend(b);
        QVERIFY(e.dial("5550100"));
        b->report(CallBackend::Active, "5550100");
        emit b->micChanged(true);          // muted by someone else (the shell)
        QVERIFY(e.muted());
        e.setMuted(false);                 // our request alone changes nothing
        QVERIFY(e.muted());
        emit b->micChanged(false);
        QVERIFY(!e.muted());
        emit b->speakerChanged(true);
        QVERIFY(e.speaker());
        b->report(CallBackend::Ended, "5550100");
        QTRY_VERIFY_WITH_TIMEOUT(!e.speaker(), 3000);   // reset with the call
        delete b;
    }

    void callLogDeletesByIdAndCaps()
    {
        CallLog log;   // mock seed
        const qint64 first = log.get(0).value("id").toLongLong();
        const qint64 second = log.get(1).value("id").toLongLong();
        log.removeId(first);
        log.add("5550999", "", "out", 5);          // a new call shifts every row
        log.removeId(second);                      // still removes the intended row
        QVERIFY(log.getById(second).isEmpty());
        QCOMPARE(log.get(0).value("number").toString(), QString("5550999"));
        for (int i = 0; i < CallLog::kMaxRows + 20; ++i)
            log.add("5550999", "", "out", 1);
        QCOMPARE(log.count(), int(CallLog::kMaxRows));
    }

    void callLogKeepsAnUnreadableFile()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath("recents.json");
        {
            QFile f(path);
            QVERIFY(f.open(QIODevice::WriteOnly));
            f.write("{ not json");
        }
        CallLog log;
        log.setStoragePath(path);
        log.add("5550100", "", "out", 1);
        QVERIFY(QFile::exists(path + ".bad"));
        QFile bad(path + ".bad");
        QVERIFY(bad.open(QIODevice::ReadOnly));
        QCOMPARE(bad.readAll(), QByteArray("{ not json"));
    }

    void favoritesWithoutActionAreCalls()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath("favorites.json");
        QFile f(path);
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write(R"([{"uid":"u","name":"Old","number":"+1 555 0100","label":"mobile"}])");
        f.close();
        Favorites g;
        g.setStoragePath(path);
        QCOMPARE(g.count(), 1);
        QCOMPARE(g.get(0).value("action").toString(), QString("call"));
    }

    void favoritesMoveIsARealMove()
    {
        Favorites f;   // mock seed
        QSignalSpy moved(&f, &QAbstractItemModel::rowsMoved);
        const QString first = f.get(0).value("number").toString();
        f.move(0, 2);
        QCOMPARE(moved.size(), 1);
        QCOMPARE(f.get(2).value("number").toString(), first);
    }

    void settingsPersistTabAndVoicemail()
    {
        QTemporaryDir dir;
        {
            PhoneSettings s;
            QCOMPARE(s.lastTab(), -1);   // mock: nothing read
            s.setDirectory(dir.path());
            QCOMPARE(s.lastTab(), -1);
            s.setLastTab(1);
            s.setVoicemailNumber(" +1 555 0000 ");
        }
        PhoneSettings again;
        again.setDirectory(dir.path());
        QCOMPARE(again.lastTab(), 1);
        QCOMPARE(again.voicemailNumber(), QString("+1 555 0000"));
        QVERIFY(QFile::exists(dir.filePath("ui.json")));
        QVERIFY(QFile::exists(dir.filePath("voicemail.json")));
    }

    void linksParseTelAndRecordInMock()
    {
        QVariantMap t = PhoneLinks::parseTel("tel:+15550100?call=1");
        QCOMPARE(t.value("number").toString(), QString("+15550100"));
        QCOMPARE(t.value("call").toBool(), true);
        t = PhoneLinks::parseTel("tel:+1%20555%200100;phone-context=example.com");
        QCOMPARE(t.value("number").toString(), QString("+1 555 0100"));
        QCOMPARE(t.value("call").toBool(), false);
        QCOMPARE(PhoneLinks::parseTel("sms:123").value("number").toString(), QString());
        QCOMPARE(PhoneLinks::smsUri("+1 555 0100"), QString("sms:+15550100"));
        QCOMPARE(PhoneLinks::contactUri("new", "+1 555"), QString("x-tessera-contact:new?tel=%2B1%20555"));
        PhoneLinks l;
        QVERIFY(l.open("sms:+15550100"));
        QCOMPARE(l.lastOpened(), QString("sms:+15550100"));
        l.copy("+1 555 0100");
        QCOMPARE(l.clipboard(), QString("+1 555 0100"));
    }

    void engineHoldsCallEndedForAMoment()
    {
        CallEngine e;
        e.setMockDelay(10);
        QCOMPARE(e.endedHold(), 1200);
        QVERIFY(e.dial("5550100"));
        QTRY_COMPARE_WITH_TIMEOUT(e.state(), CallEngine::Active, 2000);
        e.hangup();
        QCOMPARE(e.state(), CallEngine::Ended);
        QTest::qWait(900);
        QCOMPARE(e.state(), CallEngine::Ended);   // still "Call Ended" after 0.9 s
        QTRY_COMPARE_WITH_TIMEOUT(e.state(), CallEngine::Idle, 2000);
    }

    void callLogLastOutgoing()
    {
        CallLog log;
        log.clear();
        QCOMPARE(log.lastOutgoing(), QString());
        log.add("1", "", "in", 1);
        log.add("2", "", "out", 1);
        log.add("3", "", "missed", 0);
        QCOMPARE(log.lastOutgoing(), QString("2"));
    }

    void contactStoreFollowsADirectoryCreatedLater()
    {
        QTemporaryDir root;
        QVERIFY(root.isValid());
        const QString dirPath = root.filePath("tessera/contacts");   // neither level exists
        ContactStore store;
        store.setDirectory(dirPath);
        QCOMPARE(store.rowCount(), 0);
        QVERIFY(QDir().mkpath(dirPath));
        auto write = [&](const QString &name, const QString &uid, const QString &fn) {
            QFile f(dirPath + "/" + name);
            QVERIFY(f.open(QIODevice::WriteOnly));
            f.write(QString("BEGIN:VCARD\nVERSION:4.0\nUID:%1\nFN:%2\nTEL:+1 555 0300\nEND:VCARD\n").arg(uid, fn).toUtf8());
        };
        write("a.vcf", "a", "Ada One");
        QTRY_COMPARE_WITH_TIMEOUT(store.rowCount(), 1, 3000);
        write("b.vcf", "b", "Bo Two");   // the watch must now be on the directory itself
        QTRY_COMPARE_WITH_TIMEOUT(store.rowCount(), 2, 3000);
    }
};

QTEST_MAIN(TstStores)
#include "tst_stores.moc"
