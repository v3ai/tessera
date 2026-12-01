#include <QtTest>

#include "contactstore.h"

class TstStore : public QObject
{
    Q_OBJECT
    static QVariantMap person(const QString &given, const QString &family, const QString &phone = {})
    {
        QVariantMap m;
        m.insert(QStringLiteral("given"), given);
        m.insert(QStringLiteral("family"), family);
        if (!phone.isEmpty())
            m.insert(QStringLiteral("phones"), QVariantList{QVariantMap{{QStringLiteral("type"), QStringLiteral("mobile")}, {QStringLiteral("value"), phone}}});
        return m;
    }
    static QString nameAt(ContactStore &s, int row) { return s.data(s.index(row), ContactStore::NameRole).toString(); }

private slots:
    void mockDataIsSortedAndSectioned()
    {
        ContactStore s;
        s.loadMock();
        QVERIFY(s.memoryOnly());
        QVERIFY(s.rowCount() >= 30);
        QCOMPARE(s.sections().first(), QStringLiteral("A"));
        QVERIFY(s.hasMe());
        // Sorted by family name: Abernathy before Alvarez before Berg.
        QCOMPARE(nameAt(s, 0), QStringLiteral("Zoe Abernathy"));
        const int a = s.indexOfSection(QStringLiteral("A")), b = s.indexOfSection(QStringLiteral("B"));
        QVERIFY(a == 0 && b > a);
        // "24h Locksmith" (company only, starts with a digit) is the last row, under "#".
        QCOMPARE(s.sections().last(), QStringLiteral("#"));
        QCOMPARE(nameAt(s, s.rowCount() - 1), QStringLiteral("24h Locksmith"));
        QVERIFY(s.totalCount() >= 40);
        // Every row's section is the first letter of its bold (family) part; sections ascend, "#" last.
        QString prev;
        for (int i = 0; i < s.rowCount(); ++i) {
            QString sec = s.data(s.index(i), ContactStore::SectionRole).toString();
            if (sec == QLatin1String("#"))
                sec = QStringLiteral("~");
            QVERIFY(prev <= sec);
            prev = sec;
        }
    }

    void saveCreatesFileAndReloads()
    {
        QTemporaryDir tmp;
        QVERIFY(tmp.isValid());
        const QString dir = tmp.path() + QStringLiteral("/tessera/contacts");
        {
            ContactStore s;
            s.setDirectory(dir);
            QCOMPARE(s.rowCount(), 0);
            const QString uid = s.save(person(QStringLiteral("Ada"), QStringLiteral("Brandt"), QStringLiteral("+1 555 0100")));
            QVERIFY(!uid.isEmpty());
            QVERIFY(QFile::exists(dir + QLatin1Char('/') + uid + QStringLiteral(".vcf")));
            QCOMPARE(s.rowCount(), 1);
            QCOMPARE(s.contact(uid).value(QStringLiteral("name")).toString(), QStringLiteral("Ada Brandt"));
            QVERIFY(!s.contact(uid).value(QStringLiteral("rev")).toString().isEmpty());
        }
        ContactStore s2;       // a fresh process reads the same file
        s2.setDirectory(dir);
        QCOMPARE(s2.rowCount(), 1);
        QCOMPARE(nameAt(s2, 0), QStringLiteral("Ada Brandt"));
        QCOMPARE(s2.contact(s2.data(s2.index(0), ContactStore::UidRole).toString()).value(QStringLiteral("phones")).toList().size(), 1);
    }

    void editKeepsUidAndFile()
    {
        QTemporaryDir tmp;
        ContactStore s;
        s.setDirectory(tmp.path() + QStringLiteral("/c"));
        const QString uid = s.save(person(QStringLiteral("Bao"), QStringLiteral("Nguyen")));
        QVariantMap m = s.contact(uid);
        m.insert(QStringLiteral("given"), QStringLiteral("Bao Minh"));
        QCOMPARE(s.save(m), uid);
        QCOMPARE(s.rowCount(), 1);
        QCOMPARE(nameAt(s, 0), QStringLiteral("Bao Minh Nguyen"));
        QCOMPARE(QDir(tmp.path() + QStringLiteral("/c")).entryList({QStringLiteral("*.vcf")}).size(), 1);
    }

    void filteringAndRenamingNeverResetTheModel()
    {
        ContactStore s;
        s.loadMock();
        QSignalSpy reset(&s, &QAbstractItemModel::modelReset);
        s.setFilter(QStringLiteral("h"));
        const int hits = s.rowCount();
        QVERIFY(hits > 1 && hits < s.totalCount());
        s.setFilter(QStringLiteral("ha"));
        QVERIFY(s.rowCount() < hits);
        s.setFilter(QString());
        QCOMPARE(s.rowCount(), s.totalCount());
        // Renaming a contact moves its row to the new sorted place.
        const QString uid = QStringLiteral("mock-ada");     // Ada Brandt, section B
        QVariantMap m = s.contact(uid);
        m.insert(QStringLiteral("family"), QStringLiteral("Zimmer"));
        QCOMPARE(s.save(m), uid);
        QCOMPARE(s.rowCount(), s.totalCount());
        const int zi = s.indexOfSection(QStringLiteral("#")) - 1;     // last row before the "#" section
        QCOMPARE(nameAt(s, zi), QStringLiteral("Ada Zimmer"));
        QCOMPARE(s.data(s.index(zi), ContactStore::SectionRole).toString(), QStringLiteral("Z"));
        // The list stays sorted and free of duplicates.
        QStringList seen;
        for (int i = 0; i < s.rowCount(); ++i)
            seen << s.data(s.index(i), ContactStore::UidRole).toString();
        QCOMPARE(QSet<QString>(seen.begin(), seen.end()).size(), seen.size());
        QCOMPARE(reset.size(), 0);
    }

    void emptyContactIsRejected()
    {
        ContactStore s;
        s.loadMock();
        const int n = s.rowCount();
        QVERIFY(s.save(s.blank()).isEmpty());
        QCOMPARE(s.rowCount(), n);
    }

    void removeDeletesFileAndRow()
    {
        QTemporaryDir tmp;
        const QString dir = tmp.path() + QStringLiteral("/c");
        ContactStore s;
        s.setDirectory(dir);
        const QString a = s.save(person(QStringLiteral("A"), QStringLiteral("One")));
        s.save(person(QStringLiteral("B"), QStringLiteral("Two")));
        QSignalSpy removed(&s, &QAbstractItemModel::rowsRemoved);
        QSignalSpy reset(&s, &QAbstractItemModel::modelReset);
        QVERIFY(s.remove(a));
        QCOMPARE(removed.size(), 1);        // a plain row removal, not a reset (keeps the scroll position)
        QCOMPARE(reset.size(), 0);
        QCOMPARE(s.rowCount(), 1);
        QVERIFY(!QFile::exists(dir + QLatin1Char('/') + a + QStringLiteral(".vcf")));
        QVERIFY(!s.remove(a));
    }

    void filterMatchesNameOrgPhoneEmail()
    {
        ContactStore s;
        s.loadMock();
        const int all = s.rowCount();
        s.setFilter(QStringLiteral("berg"));
        QCOMPARE(s.rowCount(), 2);              // Henrik and Jonas Berg
        s.setFilter(QStringLiteral("NOVAK"));
        QCOMPARE(s.rowCount(), 1);              // name and org both hit the same contact
        s.setFilter(QStringLiteral("tulip"));   // organisation only
        QCOMPARE(nameAt(s, 0), QStringLiteral("Anouk de Vries"));
        s.setFilter(QStringLiteral("555 0126"));    // phone number
        QCOMPARE(s.rowCount(), 1);
        s.setFilter(QStringLiteral("5550126"));     // digits without the spaces
        QCOMPARE(s.rowCount(), 1);
        s.setFilter(QStringLiteral("@calloway"));   // email
        QCOMPARE(nameAt(s, 0), QStringLiteral("Wren Calloway"));
        s.setFilter(QStringLiteral("zzzz"));
        QCOMPARE(s.rowCount(), 0);
        QVERIFY(s.sections().isEmpty());
        s.setFilter(QString());
        QCOMPARE(s.rowCount(), all);
    }

    void sectionsHashForNonLetters()
    {
        ContactStore s;
        s.loadMock();
        s.save(person(QStringLiteral("Zed"), QStringLiteral("42nd")));      // family starts with a digit -> "#"
        QCOMPARE(s.sections().last(), QStringLiteral("#"));
        QVERIFY(s.indexOfSection(QStringLiteral("#")) < s.rowCount() - 1);     // "42nd" joins "24h Locksmith"
        QCOMPARE(s.data(s.index(s.rowCount() - 1), ContactStore::SectionRole).toString(), QStringLiteral("#"));
        s.save(person(QStringLiteral("Ana"), QStringLiteral("Ångström")));  // accented letter sorts under A
        QVERIFY(s.indexOfSection(QStringLiteral("A")) == 0);
    }

    void meCardIsSeparateFromContacts()
    {
        QTemporaryDir tmp;
        const QString dir = tmp.path() + QStringLiteral("/tessera/contacts");
        ContactStore s;
        s.setDirectory(dir);
        QVERIFY(!s.hasMe());
        s.saveMe(person(QStringLiteral("Sam"), QStringLiteral("Rivera"), QStringLiteral("+1 555 0199")));
        QVERIFY(s.hasMe());
        QCOMPARE(s.rowCount(), 0);      // not listed among the contacts
        QVERIFY(QFile::exists(tmp.path() + QStringLiteral("/tessera/contacts-me.vcf")));
        QCOMPARE(QDir(dir).entryList({QStringLiteral("*.vcf")}).size(), 0);
        ContactStore s2;
        s2.setDirectory(dir);
        QCOMPARE(s2.me().value(QStringLiteral("name")).toString(), QStringLiteral("Sam Rivera"));
        s2.saveMe(QVariantMap());       // clearing removes the file
        QVERIFY(!s2.hasMe());
        QVERIFY(!QFile::exists(tmp.path() + QStringLiteral("/tessera/contacts-me.vcf")));
    }

    void foreignFilesAreReadAndKeepTheirName()
    {
        QTemporaryDir tmp;
        const QString dir = tmp.path() + QStringLiteral("/c");
        QDir().mkpath(dir);
        QFile f(dir + QStringLiteral("/legacy-card.vcf"));
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write("BEGIN:VCARD\nVERSION:3.0\nFN:Legacy Person\nN:Person;Legacy;;;\nTEL;TYPE=CELL:123\nEND:VCARD\n");
        f.close();
        QFile junk(dir + QStringLiteral("/broken.vcf"));
        QVERIFY(junk.open(QIODevice::WriteOnly));
        junk.write("garbage");
        junk.close();
        ContactStore s;
        s.setDirectory(dir);
        QCOMPARE(s.rowCount(), 1);
        const QString uid = s.data(s.index(0), ContactStore::UidRole).toString();
        QCOMPARE(uid, QStringLiteral("legacy-card"));       // no UID: file name stands in
        QVariantMap m = s.contact(uid);
        m.insert(QStringLiteral("org"), QStringLiteral("Acme"));
        QCOMPARE(s.save(m), uid);
        QCOMPARE(QDir(dir).entryList({QStringLiteral("legacy-card.vcf")}).size(), 1);   // rewritten in place
        QCOMPARE(QDir(dir).entryList({QStringLiteral("*.vcf")}).size(), 2);             // the junk file is left alone
    }

    void externalChangesAreWatched()
    {
        QTemporaryDir tmp;
        const QString dir = tmp.path() + QStringLiteral("/c");
        QDir().mkpath(dir);
        ContactStore s;
        s.setDirectory(dir);
        QCOMPARE(s.rowCount(), 0);
        QFile f(dir + QStringLiteral("/ext.vcf"));
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write("BEGIN:VCARD\r\nVERSION:4.0\r\nUID:ext\r\nFN:Outside Writer\r\nEND:VCARD\r\n");
        f.close();
        QTRY_COMPARE_WITH_TIMEOUT(s.rowCount(), 1, 3000);
        // Our own save does not make the model reset.
        QSignalSpy reset(&s, &QAbstractItemModel::modelReset);
        s.save(person(QStringLiteral("Self"), QStringLiteral("Writer")));
        QTest::qWait(500);
        QCOMPARE(reset.size(), 0);
        QCOMPARE(s.rowCount(), 2);
    }

    void importExportRoundTrip()
    {
        ContactStore s;
        s.loadMock();                       // memory only; export goes to the temp dir
        const QString all = s.exportAll();
        QVERIFY(!all.isEmpty());
        QVERIFY(QFile::exists(all));
        QFile f(all);
        QVERIFY(f.open(QIODevice::ReadOnly));
        const QByteArray data = f.readAll();
        QCOMPARE(data.count("BEGIN:VCARD"), s.totalCount());
        ContactStore t;
        t.setDirectory(QString());          // empty store
        t.loadMock();
        const int before = t.totalCount();
        QCOMPARE(t.importFile(all), before);        // same uids: replaces instead of duplicating
        QCOMPARE(t.totalCount(), before);

        const QString one = s.exportContact(QStringLiteral("mock-ada"));
        QVERIFY(one.endsWith(QStringLiteral("Ada_Brandt.vcf")));
        QCOMPARE(t.importFile(QStringLiteral("/nonexistent/file.vcf")), -1);

        // The sample import offered in mock mode.
        const QVariantList cands = s.importCandidates();
        QVERIFY(!cands.isEmpty());
        QString sample;
        for (const QVariant &c : cands)
            if (c.toMap().value(QStringLiteral("name")).toString() == QStringLiteral("Sample contacts.vcf"))
                sample = c.toMap().value(QStringLiteral("path")).toString();
        QVERIFY(!sample.isEmpty());
        const int n = t.importFile(sample);
        QCOMPARE(n, 2);
        QCOMPARE(t.totalCount(), before + 2);
    }

    void importWithoutUidGetsOne()
    {
        QTemporaryDir tmp;
        QFile f(tmp.path() + QStringLiteral("/in.vcf"));
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write("BEGIN:VCARD\r\nVERSION:3.0\r\nFN:No Uid\r\nEND:VCARD\r\nBEGIN:VCARD\r\nVERSION:3.0\r\nFN:No Uid\r\nEND:VCARD\r\n");
        f.close();
        ContactStore s;
        s.setDirectory(tmp.path() + QStringLiteral("/c"));
        QCOMPARE(s.importFile(f.fileName()), 2);
        QCOMPARE(s.rowCount(), 2);          // two cards, two distinct generated uids
    }

    void birthdayFormatting()
    {
        ContactStore s;
        QCOMPARE(s.formatBirthday(QStringLiteral("1988-03-15")), QStringLiteral("15 March 1988"));
        QCOMPARE(s.formatBirthday(QStringLiteral("--12-01")), QStringLiteral("1 December"));
        QCOMPARE(s.formatBirthday(QString()), QString());
    }

    // Spec 4.1 launch links.
    void contactUrisAreParsed()
    {
        ContactStore s;
        QVariantMap r = s.parseContactUri(QStringLiteral("x-tessera-contact:mock-ada"));
        QCOMPARE(r.value(QStringLiteral("action")).toString(), QStringLiteral("show"));
        QCOMPARE(r.value(QStringLiteral("uid")).toString(), QStringLiteral("mock-ada"));
        r = s.parseContactUri(QStringLiteral("x-tessera-contact:mock-ada?edit=1"));
        QCOMPARE(r.value(QStringLiteral("action")).toString(), QStringLiteral("edit"));
        r = s.parseContactUri(QStringLiteral("x-tessera-contact:new?tel=%2B15550177&name=Parcel%20Desk"));
        QCOMPARE(r.value(QStringLiteral("action")).toString(), QStringLiteral("new"));
        QCOMPARE(r.value(QStringLiteral("tel")).toString(), QStringLiteral("+15550177"));
        QCOMPARE(r.value(QStringLiteral("name")).toString(), QStringLiteral("Parcel Desk"));
        r = s.parseContactUri(QStringLiteral("x-tessera-contact:new?tel=+15550100"));       // unencoded '+'
        QCOMPARE(r.value(QStringLiteral("tel")).toString(), QStringLiteral("+15550100"));
        r = s.parseContactUri(QStringLiteral("x-tessera-contact:add?tel=5550100"));
        QCOMPARE(r.value(QStringLiteral("action")).toString(), QStringLiteral("add"));
        QCOMPARE(r.value(QStringLiteral("tel")).toString(), QStringLiteral("5550100"));
        QVERIFY(s.parseContactUri(QStringLiteral("tel:5550100")).value(QStringLiteral("action")).toString().isEmpty());
    }

    void sideEffectsAreRecordedInMock()
    {
        ContactStore s;
        s.loadMock();
        s.openUri(QStringLiteral("tel:+15550100"));
        QCOMPARE(s.lastOpened(), QStringLiteral("tel:+15550100"));
        s.copyText(QStringLiteral("hello"));
        QCOMPARE(s.lastOpened(), QStringLiteral("copy:hello"));
    }

    static void writeFile(const QString &path, const QByteArray &data)
    {
        QDir().mkpath(QFileInfo(path).absolutePath());
        QFile f(path);
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write(data);
    }
    static QByteArray card(const QString &uid, const QString &fn)
    {
        return "BEGIN:VCARD\r\nVERSION:4.0\r\n" + (uid.isEmpty() ? QByteArray() : "UID:" + uid.toUtf8() + "\r\n") + "FN:" + fn.toUtf8()
               + "\r\nEND:VCARD\r\n";
    }

    void multiCardFileIsSplitNotTruncated()
    {
        QTemporaryDir tmp;
        const QString dir = tmp.path() + QStringLiteral("/c");
        writeFile(dir + QStringLiteral("/many.vcf"), card(QStringLiteral("u1"), QStringLiteral("Ann One")) + card(QStringLiteral("u2"), QStringLiteral("Bob Two"))
                                                         + card(QString(), QStringLiteral("Cy Three")));
        ContactStore s;
        s.setDirectory(dir);
        QCOMPARE(s.rowCount(), 3);
        QVERIFY(QFile::exists(dir + QStringLiteral("/u1.vcf")));
        QVERIFY(QFile::exists(dir + QStringLiteral("/u2.vcf")));
        QVERIFY(QFile::exists(dir + QStringLiteral("/many.vcf.orig")));
        QVERIFY(!QFile::exists(dir + QStringLiteral("/many.vcf")));
        // Editing and deleting one card leaves the others.
        QVariantMap m = s.contact(QStringLiteral("u1"));
        m.insert(QStringLiteral("given"), QStringLiteral("Anna"));
        QCOMPARE(s.save(m), QStringLiteral("u1"));
        QVERIFY(s.remove(QStringLiteral("u2")));
        ContactStore t;
        t.setDirectory(dir);
        QCOMPARE(t.rowCount(), 2);
    }

    void unsplittableMultiCardFileIsReadOnly()
    {
        QTemporaryDir tmp;
        const QString dir = tmp.path() + QStringLiteral("/c");
        // A file already sitting on the second card's split target makes the split impossible.
        writeFile(dir + QStringLiteral("/b.vcf"), card(QStringLiteral("p1"), QStringLiteral("Pat")) + card(QStringLiteral("p2"), QStringLiteral("Quinn")));
        QDir().mkpath(dir + QStringLiteral("/p2.vcf"));      // a directory: not a *.vcf file, but blocks the target
        ContactStore s;
        s.setDirectory(dir);
        QCOMPARE(s.rowCount(), 2);
        QVERIFY(!s.remove(QStringLiteral("p2")));
        QVariantMap m = s.contact(QStringLiteral("p2"));
        m.insert(QStringLiteral("given"), QStringLiteral("Changed"));
        QVERIFY(s.save(m).isEmpty());
        QVERIFY(QFile::exists(dir + QStringLiteral("/b.vcf")));     // original untouched
        QFile f(dir + QStringLiteral("/b.vcf"));
        QVERIFY(f.open(QIODevice::ReadOnly));
        QCOMPARE(f.readAll().count("BEGIN:VCARD"), 2);
    }

    void emptyUidFallsBackToBasename()
    {
        QTemporaryDir tmp;
        const QString dir = tmp.path() + QStringLiteral("/c");
        writeFile(dir + QStringLiteral("/nouid.vcf"), card(QString(), QStringLiteral("No Uid")));
        ContactStore s;
        s.setDirectory(dir);
        QCOMPARE(s.rowCount(), 1);
        QCOMPARE(s.contact(QStringLiteral("nouid")).value(QStringLiteral("name")).toString(), QStringLiteral("No Uid"));
    }

    void duplicateUidIsSkippedAndUntouched()
    {
        QTemporaryDir tmp;
        const QString dir = tmp.path() + QStringLiteral("/c");
        writeFile(dir + QStringLiteral("/a.vcf"), card(QStringLiteral("same"), QStringLiteral("First")));
        writeFile(dir + QStringLiteral("/b.vcf"), card(QStringLiteral("same"), QStringLiteral("Second")));
        QTest::ignoreMessage(QtWarningMsg, "contacts: b.vcf: uid same already used by a.vcf, card skipped");
        ContactStore s;
        s.setDirectory(dir);
        QCOMPARE(s.rowCount(), 1);
        QCOMPARE(s.contact(QStringLiteral("same")).value(QStringLiteral("name")).toString(), QStringLiteral("First"));
        QVERIFY(s.remove(QStringLiteral("same")));
        QVERIFY(!QFile::exists(dir + QStringLiteral("/a.vcf")));
        QVERIFY(QFile::exists(dir + QStringLiteral("/b.vcf")));     // the hidden twin is never removed or overwritten
    }

    void uidMeIsRenamedOnSave()
    {
        ContactStore s;
        s.loadMock();
        QVariantMap m = person(QStringLiteral("Mia"), QStringLiteral("Me"));
        m.insert(QStringLiteral("uid"), QStringLiteral("me"));
        const QString uid = s.save(m);
        QVERIFY(!uid.isEmpty());
        QVERIFY(uid != QStringLiteral("me"));
    }

    void openUriReportsMissingHandler()
    {
        ContactStore s;
        s.loadMock();
        QSignalSpy spy(&s, &ContactStore::openFailed);
        QVERIFY(s.openUri(QStringLiteral("tel:+15550100")));
        QCOMPARE(spy.count(), 0);
        qputenv("TESSERA_CONTACTS_NOHANDLER", "1");
        QVERIFY(!s.openUri(QStringLiteral("tel:+15550100")));
        qunsetenv("TESSERA_CONTACTS_NOHANDLER");
        QCOMPARE(spy.count(), 1);
    }

    void mockExportsUsePerProcessDirectory()
    {
        ContactStore a, b;
        a.loadMock();
        b.loadMock();
        QVERIFY(a.exportDirectory() != b.exportDirectory());
    }
};

QTEST_MAIN(TstStore)
#include "tst_store.moc"
