#include "messagesservice.h"

#include <QSignalSpy>
#include <QTemporaryDir>
#include <QtTest>

class TstMessagesService : public QObject
{
    Q_OBJECT
private:
    static constexpr qint64 kNow = 1'700'000'000'000LL;   // fixed clock

    static std::unique_ptr<MessagesService> make(const QString &dataDir = QString(), bool seed = false)
    {
        auto s = std::make_unique<MessagesService>();
        s->setMock(true);
        s->setSeedMock(seed);
        s->setNowMs(kNow);
        if (!dataDir.isEmpty())
            s->setDataDir(dataDir);
        s->componentComplete();
        s->mockBackend()->sendDelayMs = 5;
        s->mockBackend()->deliveryDelayMs = 5;
        return s;
    }

    static QVariant role(QAbstractItemModel *m, int row, const char *name)
    {
        const auto roles = m->roleNames();
        for (auto it = roles.begin(); it != roles.end(); ++it)
            if (it.value() == name)
                return m->data(m->index(row, 0), it.key());
        return {};
    }

private slots:
    // M-6: pinned conversations live in the grid above the list, not in it.
    void seededMockPinsLiveInTheGrid()
    {
        auto s = make(QString(), true);
        auto *m = qobject_cast<QAbstractItemModel *>(s->conversations());
        QVERIFY(m->rowCount() >= 4);
        for (int i = 0; i < m->rowCount(); ++i)
            QVERIFY(!role(m, i, "pinned").toBool());
        const QVariantList pins = s->pinnedConversations();
        QCOMPARE(pins.size(), 2);
        QCOMPARE(pins[0].toMap().value(QStringLiteral("name")).toString(), QStringLiteral("Maya Chen"));   // contact resolved
        QVERIFY(s->unreadTotal() >= 3);
        // newest first
        for (int i = 1; i < m->rowCount(); ++i)
            QVERIFY(role(m, i - 1, "ts").toLongLong() >= role(m, i, "ts").toLongLong());
    }

    // M-1: the mock threads are with people of the shared fictional address book, the same file
    // Contacts loads in mock mode (so every cross-app demo shows one set of people).
    void seededConversationsUseTheSharedMockBook()
    {
        ContactBook book;
        book.loadBuiltin();
        QVERIFY2(book.count() >= 40, qPrintable(QString::number(book.count())));
        for (const ContactEntry &e : book.entries())
            QVERIFY2(!e.owner && !e.name.isEmpty() && !e.numbers.isEmpty(), qPrintable(e.uid));
        QVERIFY(book.contactFor(QStringLiteral("+15550199")).isEmpty());          // My Card is not a recipient
        auto s = make(QString(), true);
        auto *m = qobject_cast<QAbstractItemModel *>(s->conversations());
        int unknown = 0;
        for (int i = 0; i < m->rowCount(); ++i) {
            const QString key = role(m, i, "key").toString();
            if (!s->isKnown(key)) {
                ++unknown;
                continue;
            }
            const QVariantMap c = s->contacts().contactFor(key);
            QVERIFY(c.value(QStringLiteral("uid")).toString().startsWith(QStringLiteral("mock-")));
        }
        QCOMPARE(unknown, 1);                    // the parcel service, on purpose
        // Same bytes as the Contacts app's fixture (both apps carry a copy until the Kit has one).
        const QString contacts = QStringLiteral(QT_TESTCASE_SOURCEDIR "/../../contacts/assets/mock-contacts.vcf");
        if (QFile::exists(contacts)) {
            QFile a(contacts), b(ContactBook::mockBookPath());
            QVERIFY(a.open(QIODevice::ReadOnly) && b.open(QIODevice::ReadOnly));
            QCOMPARE(b.readAll(), a.readAll());
        }
    }

    // Spec 2.1: a digit-for-digit match beats a contact that only shares the tail.
    void exactNumberWinsOverTailMatch()
    {
        ContactBook book;
        ContactEntry a, b;
        a.uid = QStringLiteral("a");
        a.name = QStringLiteral("Tail Match");
        a.numbers << QStringLiteral("+44 20 5550 1234");
        a.numberLabels << QStringLiteral("work");
        b.uid = QStringLiteral("b");
        b.name = QStringLiteral("Exact Match");
        b.numbers << QStringLiteral("+49 20 5550 1234");
        b.numberLabels << QStringLiteral("mobile");
        book.setEntries({ a, b });
        QCOMPARE(book.contactFor(QStringLiteral("+492055501234")).value(QStringLiteral("uid")).toString(), QStringLiteral("b"));
        QCOMPARE(book.contactFor(QStringLiteral("02055501234")).value(QStringLiteral("uid")).toString(), QStringLiteral("a"));
        QCOMPARE(book.contactFor(QStringLiteral("+492055501234")).value(QStringLiteral("label")).toString(), QStringLiteral("mobile"));
        QVERIFY(book.contactFor(QStringLiteral("12")).isEmpty());
    }

    void sendWalksThroughSentAndDelivered()
    {
        auto s = make();
        QVERIFY(!s->send(QStringLiteral("+15550100"), QStringLiteral("   ")));
        QVERIFY(s->send(QStringLiteral("+1 555 0100"), QStringLiteral(" hello ")));
        const QString key = s->keyFor(QStringLiteral("+15550100"));
        auto th = s->store().thread(key);
        QCOMPARE(th.size(), 1);
        QCOMPARE(th[0].text, QStringLiteral("hello"));
        QCOMPARE(th[0].status, int(SmsMessage::Sending));
        QTRY_COMPARE(s->store().thread(key)[0].status, int(SmsMessage::Delivered));
        QVERIFY(!s->store().thread(key)[0].modemPath.isEmpty());
    }

    void failedSendCanBeRetried()
    {
        auto s = make();
        QVERIFY(s->send(QStringLiteral("+15550000"), QStringLiteral("nope")));   // numbers ending 0000 fail
        const QString key = s->keyFor(QStringLiteral("+15550000"));
        QTRY_COMPARE(s->store().thread(key)[0].status, int(SmsMessage::Failed));
        ThreadModel tm;
        tm.setService(s.get());
        tm.setKey(key);
        QVERIFY(role(&tm, 0, "statusLabel").toString().contains(QStringLiteral("Not Delivered")));
        const QString id = s->store().thread(key)[0].id;
        s->retry(id);
        QCOMPARE(s->store().thread(key)[0].status, int(SmsMessage::Sending));
    }

    void incomingMessageNotifiesOnlyWhenNotFocused()
    {
        auto s = make();
        QSignalSpy got(s.get(), &MessagesService::messageReceived);
        s->setAppActive(true);
        s->simulateIncoming(QStringLiteral("+15550101"), QStringLiteral("while focused"));
        QCOMPARE(got.count(), 1);
        QCOMPARE(s->notificationCount(), 0);
        QCOMPARE(s->unreadTotal(), 1);

        s->setAppActive(false);
        s->simulateIncoming(QStringLiteral("+15550101"), QStringLiteral("while away"));
        QCOMPARE(s->notificationCount(), 1);
        const QVariantMap n = s->lastNotification();
        QCOMPARE(n.value(QStringLiteral("body")).toString(), QStringLiteral("while away"));
        QCOMPARE(n.value(QStringLiteral("desktopEntry")).toString(), QStringLiteral("org.tessera.Messages"));
        QCOMPARE(s->unreadTotal(), 2);
    }

    void openConversationReceivesAsRead()
    {
        auto s = make();
        s->simulateIncoming(QStringLiteral("+15550101"), QStringLiteral("first"));
        const QString key = s->keyFor(QStringLiteral("+15550101"));
        QCOMPARE(s->unreadTotal(), 1);
        s->setOpenConversation(key);               // opening marks read
        QCOMPARE(s->unreadTotal(), 0);
        s->simulateIncoming(QStringLiteral("+15550101"), QStringLiteral("second"));
        QCOMPARE(s->unreadTotal(), 0);             // arrives into the open thread
        QCOMPARE(s->notificationCount(), 0);
    }

    // M-7: the conversation filter matches names and numbers; message text is found by
    // searchMessages, with the match in bold.
    void modelsFilterPinAndDelete()
    {
        auto s = make(QString(), true);
        auto *m = qobject_cast<QAbstractItemModel *>(s->conversations());
        const int all = m->rowCount();
        s->setFilter(QStringLiteral("jonas"));
        QCOMPARE(m->rowCount(), 1);
        QCOMPARE(role(m, 0, "group").toString(), QStringLiteral("Conversations"));
        s->setFilter(QStringLiteral("rose"));                     // pinned ones are found too
        QCOMPARE(m->rowCount(), 1);
        QCOMPARE(role(m, 0, "name").toString(), QStringLiteral("Grandma Rose"));
        s->setFilter(QStringLiteral("lemon"));                    // only in a message
        QCOMPARE(m->rowCount(), 0);
        const QVariantList hits = s->searchMessages(QStringLiteral("lemon"));
        QCOMPARE(hits.size(), 1);
        const QVariantMap hit = hits[0].toMap();
        QCOMPARE(hit.value(QStringLiteral("name")).toString(), QStringLiteral("Grandma Rose"));
        QVERIFY(hit.value(QStringLiteral("snippet")).toString().contains(QStringLiteral("<b>lemon</b>"), Qt::CaseInsensitive));
        s->setFilter(QString());
        QCOMPARE(m->rowCount(), all);

        const QString leo = s->keyFor(QStringLiteral("+15550104"));
        s->setPinned(leo, true);
        QCOMPARE(m->rowCount(), all - 1);                         // moved into the grid
        const QVariantList pins = s->pinnedConversations();
        QCOMPARE(pins.size(), 3);
        QCOMPARE(pins.last().toMap().value(QStringLiteral("key")).toString(), leo);   // appended in pin order
        s->deleteConversation(leo);
        QCOMPARE(s->pinnedConversations().size(), 2);
        QCOMPARE(m->rowCount(), all - 1);
    }

    // M-8: a muted conversation is marked in the list and never posts a notification.
    void mutedConversationDoesNotNotify()
    {
        auto s = make();
        s->setAppActive(false);
        s->simulateIncoming(QStringLiteral("+15550101"), QStringLiteral("first"));
        const QString key = s->keyFor(QStringLiteral("+15550101"));
        const int before = s->notificationCount();
        s->setMuted(key, true);
        QVERIFY(s->isMuted(key));
        s->simulateIncoming(QStringLiteral("+15550101"), QStringLiteral("quiet"));
        QCOMPARE(s->notificationCount(), before);
        QCOMPARE(s->unreadTotal(), 2);                            // still unread
        auto *m = qobject_cast<QAbstractItemModel *>(s->conversations());
        QVERIFY(role(m, 0, "muted").toBool());
        s->setMuted(key, false);
        s->simulateIncoming(QStringLiteral("+15550101"), QStringLiteral("loud"));
        QCOMPARE(s->notificationCount(), before + 1);
    }

    // M-5: drafts are kept per conversation; empty text removes them.
    void draftsAreKeptPerConversation()
    {
        auto s = make(QString(), true);
        const QString key = s->keyFor(QStringLiteral("+15550101"));
        s->setDraft(key, QStringLiteral("half a thought"));
        QCOMPARE(s->draft(key), QStringLiteral("half a thought"));
        auto *m = qobject_cast<QAbstractItemModel *>(s->conversations());
        bool shown = false;
        for (int i = 0; i < m->rowCount(); ++i)
            if (role(m, i, "draft").toString() == QStringLiteral("half a thought"))
                shown = true;
        QVERIFY(shown);
        s->setDraft(key, QStringLiteral("   "));
        QVERIFY(s->draft(key).isEmpty());
    }

    // sms: URIs (spec 2.6): one or more numbers, an optional percent-encoded body.
    void smsUrisAreParsed()
    {
        auto s = make();
        QVariantMap r = s->parseSmsUri(QStringLiteral("sms:+15550100?body=Hi%20there"));
        QCOMPARE(r.value(QStringLiteral("numbers")).toStringList(), QStringList { QStringLiteral("+15550100") });
        QCOMPARE(r.value(QStringLiteral("body")).toString(), QStringLiteral("Hi there"));
        r = s->parseSmsUri(QStringLiteral("smsto://+15550100,+15550101"));
        QCOMPARE(r.value(QStringLiteral("numbers")).toStringList().size(), 2);
        r = s->parseSmsUri(QStringLiteral("mailto:x@example.org"));
        QVERIFY(r.value(QStringLiteral("numbers")).toStringList().isEmpty());
    }

    void threadModelGroupsAndHeaders()
    {
        auto s = make();
        const qint64 min = 60'000;
        s->mockBackend()->simulateIncoming(QStringLiteral("+15550100"), QStringLiteral("a"), kNow - 200 * min);
        s->mockBackend()->simulateIncoming(QStringLiteral("+15550100"), QStringLiteral("b"), kNow - 199 * min);
        s->mockBackend()->simulateIncoming(QStringLiteral("+15550100"), QStringLiteral("c"), kNow - 10 * min);
        const QString key = s->keyFor(QStringLiteral("+15550100"));
        ThreadModel tm;
        tm.setService(s.get());
        tm.setKey(key);
        QCOMPARE(tm.rowCount(), 3);
        QVERIFY(!role(&tm, 0, "header").toString().isEmpty());     // first message
        QVERIFY(role(&tm, 1, "header").toString().isEmpty());      // a minute later
        QVERIFY(!role(&tm, 2, "header").toString().isEmpty());     // > 1 h gap
        QVERIFY(role(&tm, 0, "startsRun").toBool());
        QVERIFY(!role(&tm, 0, "endsRun").toBool());
        QVERIFY(!role(&tm, 1, "startsRun").toBool());
        QVERIFY(role(&tm, 1, "endsRun").toBool());

        // New rows are appended, not a reset.
        QSignalSpy inserted(&tm, &QAbstractItemModel::rowsInserted);
        QSignalSpy reset(&tm, &QAbstractItemModel::modelReset);
        s->mockBackend()->simulateIncoming(QStringLiteral("+15550100"), QStringLiteral("d"), kNow - 5 * min);
        QCOMPARE(inserted.count(), 1);
        QCOMPARE(reset.count(), 0);
        QCOMPARE(tm.rowCount(), 4);
    }

    void deletingOneMessageKeepsTheRest()
    {
        auto s = make();
        s->mockBackend()->simulateIncoming(QStringLiteral("+15550100"), QStringLiteral("a"), kNow - 3000);
        s->mockBackend()->simulateIncoming(QStringLiteral("+15550100"), QStringLiteral("b"), kNow - 2000);
        const QString key = s->keyFor(QStringLiteral("+15550100"));
        const QString id = s->store().thread(key)[0].id;
        s->deleteMessage(id);
        QCOMPARE(s->threadSize(key), 1);
        QCOMPARE(s->store().thread(key)[0].text, QStringLiteral("b"));
    }

    void historySurvivesRestart()
    {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        QString key;
        {
            auto s = make(dir.path());
            s->simulateIncoming(QStringLiteral("+15550101"), QStringLiteral("kept"));
            key = s->keyFor(QStringLiteral("+15550101"));
            s->setPinned(key, true);
        }
        auto s2 = make(dir.path());
        QCOMPARE(s2->threadSize(key), 1);
        QVERIFY(s2->isPinned(key));
        QCOMPARE(s2->unreadTotal(), 1);
    }

    void replyIdIsTheReplyEvenWhenTheNetworkClockIsAhead()
    {
        auto s = make();
        s->mockBackend()->simulateIncoming(QStringLiteral("+15550100"), QStringLiteral("ahead"), kNow + 3000);
        QVERIFY(s->send(QStringLiteral("+15550100"), QStringLiteral("reply")));
        const QString key = s->keyFor(QStringLiteral("+15550100"));
        const auto th = s->store().thread(key);
        // The incoming message is ordered by arrival (clamped to now): the reply sorts after it.
        QCOMPARE(th.last().text, QStringLiteral("reply"));
        QTRY_COMPARE(s->store().thread(key).last().status, int(SmsMessage::Delivered));
        QCOMPARE(s->store().thread(key).first().status, int(SmsMessage::Received));
    }

    void receivedModemCopyIsDeletedOnceSaved()
    {
        auto s = make();
        s->mockBackend()->simulateIncoming(QStringLiteral("+15550100"), QStringLiteral("hi"), kNow - 1000);
        // The mock reports an empty path: nothing to delete. A modem path is deleted after saving.
        emit s->backend()->received(QStringLiteral("+15550101"), QStringLiteral("x"), kNow - 500, QStringLiteral("/sms/0"));
        QVERIFY(s->mockBackend()->removed.contains(QStringLiteral("/sms/0")));
        // A replay with a path after the "restart" is a duplicate but its copy is freed as well.
        emit s->backend()->received(QStringLiteral("+15550101"), QStringLiteral("x"), kNow - 500, QStringLiteral("/sms/5"));
        QVERIFY(s->mockBackend()->removed.contains(QStringLiteral("/sms/5")));
        QCOMPARE(s->threadSize(s->keyFor(QStringLiteral("+15550101"))), 1);
        // A different message that reuses an old path is a new message.
        emit s->backend()->received(QStringLiteral("+15550102"), QStringLiteral("y"), kNow - 400, QStringLiteral("/sms/0"));
        QCOMPARE(s->threadSize(s->keyFor(QStringLiteral("+15550102"))), 1);
    }

    void corruptHistoryDoesNotWipeOnNextCommit()
    {
        QTemporaryDir dir;
        QFile f(dir.filePath(QStringLiteral("messages.json")));
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write("{not json");
        f.close();
        QTest::ignoreMessage(QtWarningMsg, QRegularExpression(QStringLiteral("history unreadable")));
        auto s = make(dir.path());
        QVERIFY(!s->historyProblem().isEmpty());
        QVERIFY(!QDir(dir.path()).entryList({ QStringLiteral("messages.json.corrupt-*") }).isEmpty());
    }

    void markUnreadAndRead()
    {
        auto s = make();
        s->simulateIncoming(QStringLiteral("+15550101"), QStringLiteral("x"));
        const QString key = s->keyFor(QStringLiteral("+15550101"));
        s->markRead(key);
        QCOMPARE(s->unreadTotal(), 0);
        s->markUnread(key);
        QCOMPARE(s->unreadTotal(), 1);
    }

    void contactsFromDirectoryResolveNames()
    {
        QTemporaryDir dir;
        QFile f(dir.filePath(QStringLiteral("a.vcf")));
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write("BEGIN:VCARD\nVERSION:4.0\nFN:Zed Zimmer\nTEL:+15550142\nEND:VCARD\n");
        f.close();
        auto s = std::make_unique<MessagesService>();
        s->setMock(true);
        s->setSeedMock(false);
        s->setContactsDir(dir.path());
        s->componentComplete();
        QCOMPARE(s->displayName(QStringLiteral("+19998887777")), QStringLiteral("+1 (999) 888-7777"));   // unknown: formatted number
        QCOMPARE(s->displayName(QStringLiteral("+15550142")), QStringLiteral("Zed Zimmer"));
        QCOMPARE(s->suggest(QStringLiteral("zim")).size(), 1);
    }

    void formatsTimes()
    {
        QLocale::setDefault(QLocale(QLocale::English, QLocale::UnitedKingdom));
        const qint64 now = QDateTime(QDate(2026, 3, 18), QTime(15, 0)).toMSecsSinceEpoch();
        auto at = [](int d, int h) { return QDateTime(QDate(2026, 3, d), QTime(h, 5)).toMSecsSinceEpoch(); };
        QCOMPARE(MessageFormat::listTime(at(18, 9), now), QStringLiteral("09:05"));
        QCOMPARE(MessageFormat::listTime(at(17, 23), now), QStringLiteral("Yesterday"));
        QCOMPARE(MessageFormat::headerTime(at(18, 9), now), QStringLiteral("Today 09:05"));
        QCOMPARE(MessageFormat::headerTime(at(17, 23), now), QStringLiteral("Yesterday 23:05"));
        QVERIFY(MessageFormat::listTime(at(2, 8), now).contains(QStringLiteral("Mar")));
    }
};

QTEST_GUILESS_MAIN(TstMessagesService)
#include "tst_messagesservice.moc"
