#include <QtTest>

#include "vcard.h"

using namespace vcard;

class TstVcard : public QObject
{
    Q_OBJECT
private slots:
    void escapeRoundTrip()
    {
        const QString raw = QStringLiteral("a,b;c\\d\nline two");
        const QString esc = escapeText(raw);
        QCOMPARE(esc, QStringLiteral("a\\,b\\;c\\\\d\\nline two"));
        QCOMPARE(unescapeText(esc), raw);
        QCOMPARE(unescapeText(QStringLiteral("x\\Ny")), QStringLiteral("x\ny"));   // uppercase \N from older writers
    }

    void writerBasics()
    {
        Contact c;
        c.uid = QStringLiteral("u-1");
        c.given = QStringLiteral("Ada");
        c.family = QStringLiteral("Brandt");
        c.org = QStringLiteral("Brandt; Cycles, Ltd");
        c.phones = {{QStringLiteral("mobile"), QStringLiteral("+1 555 0100")}, {QStringLiteral("work"), QStringLiteral("+1 555 0190")}};
        c.emails = {{QStringLiteral("home"), QStringLiteral("a@b.example")}};
        c.birthday = QStringLiteral("1988-03-15");
        const QByteArray out = serialize(c);
        QVERIFY(out.startsWith("BEGIN:VCARD\r\nVERSION:4.0\r\n"));
        QVERIFY(out.endsWith("END:VCARD\r\n"));
        QVERIFY(out.contains("\r\nFN:Ada Brandt\r\n"));
        QVERIFY(out.contains("\r\nN:Brandt;Ada;;;\r\n"));
        QVERIFY(out.contains("\r\nORG:Brandt\\; Cycles\\, Ltd\r\n"));
        QVERIFY(out.contains("\r\nTEL;TYPE=cell:+1 555 0100\r\n"));
        QVERIFY(out.contains("\r\nTEL;TYPE=work:+1 555 0190\r\n"));
        QVERIFY(out.contains("\r\nBDAY:19880315\r\n"));
        // No bare LF anywhere.
        QVERIFY(!QString::fromUtf8(out).contains(QRegularExpression(QStringLiteral("[^\r]\n"))));
    }

    void roundTripAllFields()
    {
        Contact c;
        c.uid = QStringLiteral("urn-1");
        c.prefix = QStringLiteral("Dr.");
        c.given = QStringLiteral("Beatrix");
        c.middle = QStringLiteral("Q");
        c.family = QStringLiteral("Holm; Jr, III");
        c.suffix = QStringLiteral("PhD");
        c.nickname = QStringLiteral("Bea");
        c.org = QStringLiteral("Holm & Daughters");
        c.title = QStringLiteral("Founder");
        c.phones = {{QStringLiteral("mobile"), QStringLiteral("+46 555 0104")}, {QStringLiteral("home"), QStringLiteral("+46 555 0105")},
                    {QStringLiteral("fax"), QStringLiteral("+46 555 0106")}};
        c.emails = {{QStringLiteral("work"), QStringLiteral("bea@holm.example")}, {QStringLiteral("other"), QStringLiteral("b2@holm.example")}};
        c.addresses = {{QStringLiteral("home"), QStringLiteral("1 Main St; Apt 2"), QStringLiteral("Malmo"), QStringLiteral("Skane"),
                        QStringLiteral("211 11"), QStringLiteral("Sweden")}};
        c.birthday = QStringLiteral("--02-29");
        c.note = QStringLiteral("Line one\nLine two, with; punctuation \\ and a backslash");
        c.rev = QStringLiteral("20260101T120000Z");
        const QList<Contact> back = parse(serialize(c));
        QCOMPARE(back.size(), 1);
        const Contact &r = back.first();
        QCOMPARE(r.uid, c.uid);
        QCOMPARE(r.prefix, c.prefix);
        QCOMPARE(r.given, c.given);
        QCOMPARE(r.middle, c.middle);
        QCOMPARE(r.family, c.family);
        QCOMPARE(r.suffix, c.suffix);
        QCOMPARE(r.nickname, c.nickname);
        QCOMPARE(r.org, c.org);
        QCOMPARE(r.title, c.title);
        QCOMPARE(r.phones.size(), 3);
        QCOMPARE(r.phones[0].type, QStringLiteral("mobile"));
        QCOMPARE(r.phones[2].type, QStringLiteral("fax"));
        QCOMPARE(r.phones[1].value, QStringLiteral("+46 555 0105"));
        QCOMPARE(r.emails.size(), 2);
        QCOMPARE(r.emails[1].type, QStringLiteral("other"));
        QCOMPARE(r.addresses.size(), 1);
        QCOMPARE(r.addresses[0].street, c.addresses[0].street);
        QCOMPARE(r.addresses[0].postcode, QStringLiteral("211 11"));
        QCOMPARE(r.birthday, c.birthday);
        QCOMPARE(r.note, c.note);
        QCOMPARE(r.rev, c.rev);
    }

    void foldingLongLinesAndUtf8()
    {
        Contact c;
        c.uid = QStringLiteral("fold");
        c.given = QStringLiteral("Zoe");
        // 300 characters of a 3-byte glyph and plain text: folds must not split a sequence.
        c.note = QString(100, QChar(0x20AC)) + QString(200, QLatin1Char('x'));
        const QByteArray out = serialize(c);
        const QList<QByteArray> lines = out.split('\n');
        for (const QByteArray &l : lines) {
            QByteArray line = l;
            if (line.endsWith('\r'))
                line.chop(1);
            QVERIFY2(line.size() <= 75, line.constData());
            // Every physical line is valid UTF-8 on its own.
            QVERIFY(!QString::fromUtf8(line).contains(QChar::ReplacementCharacter));
        }
        QVERIFY(out.contains("\r\n "));
        QCOMPARE(parse(out).first().note, c.note);
    }

    void foldedInputAndLooseLineEndings()
    {
        const QByteArray in =
            "BEGIN:VCARD\nVERSION:4.0\nFN:Long\n Name Here\nN:Here;Long Name;;;\nNOTE:one\n\ttwo\r\n three\nEND:VCARD\n";
        const Contact c = parse(in).first();
        QCOMPARE(c.fn, QStringLiteral("LongName Here"));
        QCOMPARE(c.note, QStringLiteral("onetwothree"));
        QCOMPARE(c.given, QStringLiteral("Long Name"));
    }

    void multiplePhonesAndEmails()
    {
        const QByteArray in =
            "BEGIN:VCARD\r\nVERSION:4.0\r\nFN:Multi Person\r\n"
            "TEL;TYPE=\"voice,cell\";PREF=1:+1 111\r\n"
            "TEL;TYPE=work,voice:tel:+1-222\r\n"
            "TEL;HOME;VOICE:+1 333\r\n"      // vCard 2.1 style bare params
            "TEL:+1 444\r\n"
            "EMAIL;TYPE=work:one@example.org\r\n"
            "EMAIL;TYPE=home,internet:two@example.org\r\n"
            "item1.EMAIL:three@example.org\r\n"   // grouped property
            "END:VCARD\r\n";
        const Contact c = parse(in).first();
        QCOMPARE(c.phones.size(), 4);
        QCOMPARE(c.phones[0].type, QStringLiteral("mobile"));
        QCOMPARE(c.phones[1].type, QStringLiteral("work"));
        QCOMPARE(c.phones[1].value, QStringLiteral("+1-222"));   // tel: URI prefix stripped
        QCOMPARE(c.phones[2].type, QStringLiteral("home"));
        QCOMPARE(c.phones[3].type, QStringLiteral("other"));
        QCOMPARE(c.emails.size(), 3);
        QCOMPARE(c.emails[0].type, QStringLiteral("work"));
        QCOMPARE(c.emails[1].type, QStringLiteral("home"));
        QCOMPARE(c.emails[2].value, QStringLiteral("three@example.org"));
        // The order survives a write and a read.
        const Contact r = parse(serialize(c)).first();
        QCOMPARE(r.phones.size(), 4);
        for (int i = 0; i < 4; ++i)
            QCOMPARE(r.phones[i].value, c.phones[i].value);
    }

    void multipleCardsInOneFile()
    {
        Contact a, b;
        a.uid = QStringLiteral("a"); a.given = QStringLiteral("A");
        b.uid = QStringLiteral("b"); b.given = QStringLiteral("B");
        const QList<Contact> out = parse(serialize(QList<Contact>{a, b}));
        QCOMPARE(out.size(), 2);
        QCOMPARE(out[1].uid, QStringLiteral("b"));
    }

    void structuredNameKeepsEscapedSeparators()
    {
        const Contact c = parse("BEGIN:VCARD\r\nVERSION:4.0\r\nN:Smith\\;Jones;Mary\\, Ann;;Ms.;\r\nEND:VCARD\r\n").first();
        QCOMPARE(c.family, QStringLiteral("Smith;Jones"));
        QCOMPARE(c.given, QStringLiteral("Mary, Ann"));
        QCOMPARE(c.prefix, QStringLiteral("Ms."));
        QCOMPARE(c.displayName(), QStringLiteral("Ms. Mary, Ann Smith;Jones"));
    }

    void addressParsing()
    {
        const Contact c = parse("BEGIN:VCARD\r\nVERSION:3.0\r\nFN:X\r\n"
                                "ADR;TYPE=WORK:PO Box 5;Suite 9;12 High St;Leeds;West Yorkshire;LS1 4AB;UK\r\n"
                                "ADR;TYPE=HOME:;;;;;;\r\n"       // all empty: dropped
                                "END:VCARD\r\n").first();
        QCOMPARE(c.addresses.size(), 1);
        QCOMPARE(c.addresses[0].type, QStringLiteral("work"));
        QCOMPARE(c.addresses[0].street, QStringLiteral("PO Box 5, Suite 9, 12 High St"));
        QCOMPARE(c.addresses[0].city, QStringLiteral("Leeds"));
        QCOMPARE(c.addresses[0].region, QStringLiteral("West Yorkshire"));
        QCOMPARE(c.addresses[0].country, QStringLiteral("UK"));
    }

    void birthdayForms()
    {
        QCOMPARE(normalizeBirthday(QStringLiteral("19900315")), QStringLiteral("1990-03-15"));
        QCOMPARE(normalizeBirthday(QStringLiteral("1990-03-15")), QStringLiteral("1990-03-15"));
        QCOMPARE(normalizeBirthday(QStringLiteral("1990-03-15T00:00:00Z")), QStringLiteral("1990-03-15"));
        QCOMPARE(normalizeBirthday(QStringLiteral("--0315")), QStringLiteral("--03-15"));
        QCOMPARE(normalizeBirthday(QStringLiteral("--03-15")), QStringLiteral("--03-15"));
        QCOMPARE(normalizeBirthday(QStringLiteral("1990-02-30")), QString());
        QCOMPARE(normalizeBirthday(QStringLiteral("garbage")), QString());
        Contact c;
        c.given = QStringLiteral("X");
        c.birthday = QStringLiteral("--03-15");
        QVERIFY(serialize(c).contains("\r\nBDAY:--0315\r\n"));
    }

    void unknownPropertiesArePreserved()
    {
        const QByteArray in = "BEGIN:VCARD\r\nVERSION:4.0\r\nFN:Keep\r\nX-CUSTOM;FOO=bar:some value\r\nURL:https://example.org/x\r\nEND:VCARD\r\n";
        const Contact c = parse(in).first();
        QCOMPARE(c.extra.size(), 2);
        const QByteArray out = serialize(c);
        QVERIFY(out.contains("X-CUSTOM;FOO=bar:some value\r\n"));
        QVERIFY(out.contains("URL:https://example.org/x\r\n"));
    }

    void fnOnlyAndSortKey()
    {
        const Contact c = parse("BEGIN:VCARD\r\nVERSION:3.0\r\nFN:Ada Lovelace\r\nEND:VCARD\r\n").first();
        QCOMPARE(c.displayName(), QStringLiteral("Ada Lovelace"));
        QCOMPARE(c.sortKey(), QStringLiteral("Lovelace Ada"));
        Contact org;
        org.org = QStringLiteral("Tulip Studio");
        QCOMPARE(org.displayName(), QStringLiteral("Tulip Studio"));
        QCOMPARE(org.sortKey(), QStringLiteral("Tulip Studio"));
    }

    void malformedInput()
    {
        QVERIFY(parse("").isEmpty());
        QVERIFY(parse("not a vcard at all").isEmpty());
        // Unterminated card is dropped, the following complete one survives.
        const QList<Contact> r = parse("BEGIN:VCARD\r\nFN:Broken\r\nBEGIN:VCARD\r\nFN:Good\r\nEND:VCARD\r\n");
        QCOMPARE(r.size(), 1);
        QCOMPARE(r.first().fn, QStringLiteral("Good"));
        // BOM, lower-case names, junk lines.
        const QList<Contact> r2 = parse("\xEF\xBB\xBF" "begin:vcard\r\nversion:4.0\r\njunk line without colon\r\nfn:Low\r\ntel;type=cell:123\r\nend:vcard\r\n");
        QCOMPARE(r2.size(), 1);
        QCOMPARE(r2.first().phones.first().type, QStringLiteral("mobile"));
    }

    void mapRoundTripAndStaleFn()
    {
        Contact c = parse("BEGIN:VCARD\r\nVERSION:4.0\r\nUID:m1\r\nFN:Old Name\r\nN:Name;Old;;;\r\nTEL;TYPE=cell:5\r\nX-KEEP:1\r\nEND:VCARD\r\n").first();
        QVariantMap m = toMap(c);
        QCOMPARE(m.value(QStringLiteral("name")).toString(), QStringLiteral("Old Name"));
        m.insert(QStringLiteral("given"), QStringLiteral("New"));
        const Contact d = fromMap(m);
        QCOMPARE(d.displayName(), QStringLiteral("New Name"));
        QCOMPARE(d.extra, QStringList{QStringLiteral("X-KEEP:1")});
        QCOMPARE(d.phones.size(), 1);
        // Empty values are dropped.
        m.insert(QStringLiteral("phones"), QVariantList{QVariantMap{{QStringLiteral("type"), QStringLiteral("home")}, {QStringLiteral("value"), QStringLiteral("  ")}}});
        QVERIFY(fromMap(m).phones.isEmpty());
    }

    void quotedPrintableIsDecoded()
    {
        const QByteArray in = "BEGIN:VCARD\r\nVERSION:2.1\r\nN;ENCODING=QUOTED-PRINTABLE;CHARSET=UTF-8:M=C3=BCller;Jos=C3=A9;;;\r\n"
                              "NOTE;QUOTED-PRINTABLE:one=0Atwo =\r\nthree=3Bfour\r\nEND:VCARD\r\n";
        const auto cards = parse(in);
        QCOMPARE(cards.size(), 1);
        QCOMPARE(cards.first().family, QString::fromUtf8("M\xC3\xBCller"));
        QCOMPARE(cards.first().given, QString::fromUtf8("Jos\xC3\xA9"));
        QCOMPARE(cards.first().note, QStringLiteral("one\ntwo three;four"));
    }
};

QTEST_APPLESS_MAIN(TstVcard)
#include "tst_vcard.moc"
