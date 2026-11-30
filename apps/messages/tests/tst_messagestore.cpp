#include "contactbook.h"
#include "messagestore.h"

#include <QTemporaryDir>
#include <QtTest>

class TstMessageStore : public QObject
{
    Q_OBJECT
private:
    static SmsMessage msg(const QString &num, const QString &text, qint64 ts, bool out = false, bool read = true)
    {
        SmsMessage m;
        m.number = num;
        m.text = text;
        m.ts = ts;
        m.outgoing = out;
        m.status = out ? SmsMessage::Sent : SmsMessage::Received;
        m.read = read;
        return m;
    }

private slots:
    void normalizeNumbers()
    {
        QCOMPARE(MessageStore::normalize(QStringLiteral("+1 (555) 010-0100")), QStringLiteral("+15550100100"));
        QCOMPARE(MessageStore::normalize(QStringLiteral("  555 0100 ")), QStringLiteral("5550100"));
        QCOMPARE(MessageStore::normalize(QStringLiteral("BANK-INFO")), QStringLiteral("BANK-INFO"));
    }

    void sameNumberMatchesLocalAndInternational()
    {
        QVERIFY(MessageStore::sameNumber(QStringLiteral("+49 170 1234567"), QStringLiteral("0170 1234567")));
        QVERIFY(MessageStore::sameNumber(QStringLiteral("+15550100"), QStringLiteral("555-0100")));
        QVERIFY(!MessageStore::sameNumber(QStringLiteral("+15550100"), QStringLiteral("+15550101")));
        QVERIFY(!MessageStore::sameNumber(QStringLiteral("BANK"), QStringLiteral("BANKS")));
        QVERIFY(!MessageStore::sameNumber(QStringLiteral("123"), QStringLiteral("0123")));
    }

    void threadsGroupByNumberAndSortByTime()
    {
        MessageStore s;
        s.add(msg("+15550100", "b", 2000));
        s.add(msg("+15550100", "a", 1000));
        s.add(msg("0 15550100", "c", 3000, true));   // same line, written differently
        s.add(msg("+15550101", "other", 500));
        QCOMPARE(s.keys().size(), 2);
        const auto th = s.thread(s.keyFor(QStringLiteral("+15550100")));
        QCOMPARE(th.size(), 3);
        QCOMPARE(th[0].text, QStringLiteral("a"));
        QCOMPARE(th[2].text, QStringLiteral("c"));
    }

    void duplicatesFromModemReplayAreDropped()
    {
        MessageStore s;
        SmsMessage m = msg("+15550100", "hi", 1000);
        m.modemPath = QStringLiteral("/sms/1");
        QVERIFY(s.add(m));
        QVERIFY(!s.add(m));                    // same modem path
        m.modemPath = QStringLiteral("/sms/9");
        QVERIFY(!s.add(m));                    // same content and time
        QCOMPARE(s.count(), 1);
    }

    void readStateAndUnreadCounts()
    {
        MessageStore s;
        s.add(msg("+15550100", "1", 1, false, false));
        s.add(msg("+15550100", "2", 2, false, false));
        s.add(msg("+15550101", "3", 3, false, false));
        const QString k = s.keyFor(QStringLiteral("+15550100"));
        QCOMPARE(s.unread(k), 2);
        QCOMPARE(s.unreadTotal(), 3);
        QVERIFY(s.markRead(k));
        QCOMPARE(s.unread(k), 0);
        QVERIFY(!s.markRead(k));
        QVERIFY(s.markUnread(k));              // flags only the newest incoming one
        QCOMPARE(s.unread(k), 1);
    }

    void removeMessageAndConversation()
    {
        MessageStore s;
        SmsMessage a = msg("+15550100", "a", 1);
        a.modemPath = QStringLiteral("/sms/1");
        s.add(a);
        s.add(msg("+15550100", "b", 2));
        s.add(msg("+15550101", "c", 3));
        const QString k = s.keyFor(QStringLiteral("+15550100"));
        s.setPinned(k, true);
        QVERIFY(s.remove(s.thread(k).last().id));
        QCOMPARE(s.thread(k).size(), 1);
        const QStringList paths = s.removeConversation(k);
        QCOMPARE(paths, QStringList { QStringLiteral("/sms/1") });
        QVERIFY(s.thread(k).isEmpty());
        QVERIFY(!s.isPinned(k));
        QCOMPARE(s.keys().size(), 1);
    }

    void persistsAndInterruptedSendsFail()
    {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const QString path = dir.filePath(QStringLiteral("sub/messages.json"));
        QString k;
        {
            MessageStore s(path);
            s.add(msg("+15550100", "hello \"quoted\" äö", 1000, false, false));
            SmsMessage out = msg("+15550100", "pending", 2000, true);
            out.status = SmsMessage::Sending;
            s.add(out);
            k = s.keyFor(QStringLiteral("+15550100"));
            s.setPinned(k, true);
            QVERIFY(s.save());
        }
        MessageStore t(path);
        QVERIFY(t.load());
        const auto th = t.thread(k);
        QCOMPARE(th.size(), 2);
        QCOMPARE(th[0].text, QStringLiteral("hello \"quoted\" äö"));
        QVERIFY(!th[0].read);
        QCOMPARE(th[1].status, int(SmsMessage::Failed));
        QVERIFY(t.isPinned(k));
    }

    void vcardParsing()
    {
        const QByteArray vcf =
            "BEGIN:VCARD\r\nVERSION:4.0\r\nUID:urn:uuid:abc-1\r\nFN:Ada Lovelace\r\n"
            "TEL;TYPE=cell:+44 20 7946 0001\r\nTEL;TYPE=\"home,voice\":tel:+442079460002\r\nEND:VCARD\r\n"
            "BEGIN:VCARD\r\nVERSION:4.0\r\nN:Hopper;Grace;;;\r\nTEL:+15550199\r\nEND:VCARD\r\n"
            "BEGIN:VCARD\r\nVERSION:4.0\r\nFN:No Phone\r\nEND:VCARD\r\n";
        const auto cards = ContactBook::parse(vcf);
        QCOMPARE(cards.size(), 3);
        QCOMPARE(cards[0].uid, QStringLiteral("abc-1"));
        QCOMPARE(cards[0].name, QStringLiteral("Ada Lovelace"));
        QCOMPARE(cards[0].numbers.size(), 2);
        QCOMPARE(cards[0].numberLabels[0], QStringLiteral("mobile"));
        QCOMPARE(cards[0].numberLabels[1], QStringLiteral("home"));
        QCOMPARE(cards[0].numbers[1], QStringLiteral("+442079460002"));
        QCOMPARE(cards[1].name, QStringLiteral("Grace Hopper"));
    }

    void contactLookupAndSearch()
    {
        ContactBook b;
        b.setEntries(ContactBook::parse("BEGIN:VCARD\nVERSION:4.0\nFN:Ada Lovelace\nTEL:+44 20 7946 0001\nEND:VCARD\n"
                                         "BEGIN:VCARD\nVERSION:4.0\nFN:Adam Smith\nTEL:+15550102\nEND:VCARD\n"));
        QCOMPARE(b.nameFor(QStringLiteral("020 7946 0001")), QStringLiteral("Ada Lovelace"));
        QVERIFY(b.nameFor(QStringLiteral("+19998887777")).isEmpty());
        QCOMPARE(b.search(QStringLiteral("ada")).size(), 2);
        QCOMPARE(b.search(QStringLiteral("lace")).size(), 1);
        QCOMPARE(b.search(QStringLiteral("5550102")).size(), 1);
        QCOMPARE(b.search(QString()).size(), 2);
    }

    void contactsLoadFromDirectory()
    {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        QFile f(dir.filePath(QStringLiteral("u1.vcf")));
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write("BEGIN:VCARD\nVERSION:4.0\nFN:Zed\nTEL:+15550142\nEND:VCARD\n");
        f.close();
        ContactBook b;
        b.loadDir(dir.path());
        QCOMPARE(b.count(), 1);
        QCOMPARE(b.nameFor(QStringLiteral("+15550142")), QStringLiteral("Zed"));
    }
};

QTEST_GUILESS_MAIN(TstMessageStore)
#include "tst_messagestore.moc"
