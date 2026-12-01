// SPDX-License-Identifier: GPL-3.0-or-later
// Seam: Contacts writes vCards, Phone and Messages read them.
//
// A contact is created by the Contacts app's own backend (a separate process: Phone defines a
// class named ContactStore too), into the directory all three apps resolve from $XDG_DATA_HOME.
// Phone's ContactStore (names for recents, the Contacts tab) and Messages' ContactBook and
// ConversationModel (thread names, "known" flag, recipient suggestions) must see it, also live
// while they already run, and must forget it again when it is deleted.
#include <QProcess>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QtTest>

#include "contactbook.h"
#include "contactstore.h"
#include "messagesservice.h"

namespace {
QString runWriter(const QStringList &args, int *exitCode = nullptr)
{
    QProcess p;
    p.start(QStringLiteral(TESSERA_TESTS_DIR "/tessera_seam_contacts_writer"), args);
    if (!p.waitForFinished(15000)) {
        p.kill();
        return {};
    }
    if (exitCode)
        *exitCode = p.exitCode();
    return QString::fromUtf8(p.readAllStandardOutput()).trimmed();
}
} // namespace

class TstSeamContacts : public QObject
{
    Q_OBJECT
    QTemporaryDir m_home;
    QString m_dir;

    QString save(const QString &given, const QString &family, const QString &phone)
    {
        int code = -1;
        const QString uid = runWriter({m_dir, QStringLiteral("save"), given, family, phone}, &code);
        return code == 0 ? uid : QString();
    }

private Q_SLOTS:
    void initTestCase()
    {
        QVERIFY(m_home.isValid());
        // The one place every app resolves: $XDG_DATA_HOME/tessera/contacts.
        qputenv("XDG_DATA_HOME", m_home.path().toUtf8());
        m_dir = m_home.path() + QStringLiteral("/tessera/contacts");
        QCOMPARE(ContactBook::defaultDir(), m_dir);
    }

    void phoneSeesContactCreatedInContacts()
    {
        ContactStore real;   // Phone's, not mock: reads the XDG directory
        QCOMPARE(real.directory(), m_dir);
        QCOMPARE(real.total(), 0);

        const int rev = real.revision();
        const QString uid = save(QStringLiteral("Ada"), QStringLiteral("Lovelace"), QStringLiteral("+44 20 7946 0958"));
        QVERIFY(!uid.isEmpty());
        QTRY_VERIFY_WITH_TIMEOUT(real.total() == 1, 5000);   // live: the directory watcher
        QVERIFY(real.revision() > rev);

        QCOMPARE(real.nameFor(QStringLiteral("+44 20 7946 0958")), QStringLiteral("Ada Lovelace"));
        // The modem reports numbers in other shapes than people type them.
        QCOMPARE(real.nameFor(QStringLiteral("+442079460958")), QStringLiteral("Ada Lovelace"));
        QCOMPARE(real.nameFor(QStringLiteral("020 7946 0958")), QStringLiteral("Ada Lovelace"));
        QCOMPARE(real.nameFor(QStringLiteral("+44 20 7946 0959")), QString());
        const QVariantMap c = real.contactFor(QStringLiteral("+442079460958"));
        QCOMPARE(c.value("uid").toString(), uid);
        QCOMPARE(c.value("label").toString(), QStringLiteral("mobile"));
        // The Contacts tab row.
        QCOMPARE(real.get(0).value("name").toString(), QStringLiteral("Ada Lovelace"));
        QCOMPARE(real.get(0).value("number").toString(), QStringLiteral("+44 20 7946 0958"));
    }

    void messagesSeesTheSameContact()
    {
        ContactBook book;
        book.loadDir(m_dir);
        QCOMPARE(book.count(), 1);
        QCOMPARE(book.nameFor(QStringLiteral("+442079460958")), QStringLiteral("Ada Lovelace"));
        QCOMPARE(book.nameFor(QStringLiteral("020 7946 0958")), QStringLiteral("Ada Lovelace"));
        QCOMPARE(book.nameFor(QStringLiteral("+442079460999")), QString());
        const QVariantList hits = book.search(QStringLiteral("lovel"));
        QCOMPARE(hits.size(), 1);
        QCOMPARE(hits.first().toMap().value("number").toString(), QStringLiteral("+44 20 7946 0958"));
        QCOMPARE(hits.first().toMap().value("label").toString(), QStringLiteral("mobile"));
    }

    void messageThreadsResolveAndFollowLiveChanges()
    {
        QTemporaryDir data;
        QVERIFY(data.isValid());
        MessagesService svc;
        svc.setMock(true);               // simulated radio, but the contacts come from the real directory
        svc.setSeedMock(false);
        svc.setDataDir(data.path());
        svc.setContactsDir(m_dir);
        svc.componentComplete();
        QCOMPARE(svc.displayName(QStringLiteral("+442079460958")), QStringLiteral("Ada Lovelace"));
        QVERIFY(svc.isKnown(QStringLiteral("+442079460958")));

        // A message from a number nobody has yet: the thread is titled with the number ...
        svc.simulateIncoming(QStringLiteral("+4915112345678"), QStringLiteral("hello"));
        auto *model = qobject_cast<QAbstractListModel *>(svc.conversations());
        QVERIFY(model);
        auto rowName = [&](const QString &key) {
            for (int i = 0; i < model->rowCount(); ++i)
                if (model->data(model->index(i, 0), ConversationModel::KeyRole).toString() == svc.keyFor(key))
                    return model->data(model->index(i, 0), ConversationModel::NameRole).toString();
            return QStringLiteral("<no thread>");
        };
        QVERIFY(!svc.isKnown(QStringLiteral("+4915112345678")));
        QCOMPARE(rowName(QStringLiteral("+4915112345678")), svc.displayName(QStringLiteral("+4915112345678")));

        // ... and as soon as Contacts saves a contact with it, the running thread list renames it.
        QVERIFY(!save(QStringLiteral("Grace"), QStringLiteral("Hopper"), QStringLiteral("0151 1234 5678")).isEmpty());
        QTRY_COMPARE_WITH_TIMEOUT(rowName(QStringLiteral("+4915112345678")), QStringLiteral("Grace Hopper"), 5000);
        QVERIFY(model->data(model->index(0, 0), ConversationModel::KnownRole).toBool());
        // Recipient suggestions in the compose sheet.
        QVERIFY(!svc.suggest(QStringLiteral("hopper")).isEmpty());
    }

    void deletedContactIsForgotten()
    {
        ContactStore real;
        QTRY_VERIFY_WITH_TIMEOUT(real.total() == 2, 5000);
        const QString uid = real.contactFor(QStringLiteral("+4915112345678")).value("uid").toString();
        QVERIFY(!uid.isEmpty());
        QCOMPARE(runWriter({m_dir, QStringLiteral("remove"), uid}), QString());
        QTRY_VERIFY_WITH_TIMEOUT(real.total() == 1, 5000);
        QCOMPARE(real.nameFor(QStringLiteral("+4915112345678")), QString());
        ContactBook book;
        book.loadDir(m_dir);
        QCOMPARE(book.nameFor(QStringLiteral("+4915112345678")), QString());
    }

    void unicodeAndFoldedNamesSurvive()
    {
        const QString uid = save(QStringLiteral("Zoë"), QStringLiteral("Müller-Östergaard-Wolfeschlegelsteinhausenbergerdorff"),
                                 QStringLiteral("+49 30 901820"));
        QVERIFY(!uid.isEmpty());   // long enough that the writer folds the FN line at 75 octets
        ContactStore real;
        ContactBook book;
        book.loadDir(m_dir);
        const QString want = QStringLiteral("Zoë Müller-Östergaard-Wolfeschlegelsteinhausenbergerdorff");
        QCOMPARE(real.nameFor(QStringLiteral("+49 30 901820")), want);
        QCOMPARE(book.nameFor(QStringLiteral("+49 30 901820")), want);
    }
};

QTEST_MAIN(TstSeamContacts)
#include "tst_seam_contacts.moc"
