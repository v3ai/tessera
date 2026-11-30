#include <QtTest>

#include "remindernotifier.h"
#include "reminderstore.h"

class TstStore : public QObject
{
    Q_OBJECT

    static QDateTime at(int y, int mo, int d, int h = 9, int mi = 0) { return QDateTime(QDate(y, mo, d), QTime(h, mi)); }
    static QString iso(const QDateTime &t) { return t.toString(QStringLiteral("yyyy-MM-ddTHH:mm:ss")); }

private slots:
    void listsAndDefault()
    {
        ReminderStore s{ReminderStore::Blank{}};
        s.openMemory(false);
        QCOMPARE(s.lists().size(), 1);                  // a default list always exists
        const QString id = s.addList(QStringLiteral(" Garden "), QStringLiteral("green"), QStringLiteral("sun"));
        QCOMPARE(s.list(id).value("name").toString(), QStringLiteral("Garden"));
        s.updateList(id, {{"name", "Yard"}, {"color", "red"}});
        QCOMPARE(s.list(id).value("name").toString(), QStringLiteral("Yard"));
        QCOMPARE(s.list(id).value("icon").toString(), QStringLiteral("sun"));
        s.add(id, "Mow");
        s.removeList(id);                               // takes its reminders along
        QCOMPARE(s.query("all").size(), 0);
        s.removeList(s.defaultListId());                // the last list stays
        QCOMPARE(s.lists().size(), 1);
    }

    void addUpdateCompleteRemove()
    {
        ReminderStore s{ReminderStore::Blank{}};
        s.openMemory(false);
        s.setNow(at(2026, 6, 1));
        QVERIFY(s.add(s.defaultListId(), QStringLiteral("   ")).isEmpty());   // blank titles are refused
        const QString id = s.add(s.defaultListId(), QStringLiteral("Buy milk"));
        QVERIFY(!id.isEmpty());
        QCOMPARE(s.get(id).value("priority").toInt(), 0);
        s.update(id, {{"priority", 9}, {"notes", "oat"}, {"flagged", true}});
        QCOMPARE(s.get(id).value("priority").toInt(), 3);   // clamped
        QCOMPARE(s.get(id).value("notes").toString(), QStringLiteral("oat"));
        s.update(id, {{"title", "  "}});
        QCOMPARE(s.get(id).value("title").toString(), QStringLiteral("Buy milk"));
        QCOMPARE(s.counts().value("flagged").toInt(), 1);
        s.setCompleted(id, true);
        QVERIFY(!s.get(id).value("completedAt").toString().isEmpty());
        QCOMPARE(s.counts().value("all").toInt(), 0);
        QCOMPARE(s.counts().value("completed").toInt(), 1);
        QCOMPARE(s.query("flagged").size(), 0);          // completed ones leave the smart lists
        s.setCompleted(id, false);
        QVERIFY(s.get(id).value("completedAt").toString().isEmpty());
        s.remove(id);
        QVERIFY(s.get(id).isEmpty());
    }

    void subtasks()
    {
        ReminderStore s{ReminderStore::Blank{}};
        s.openMemory(false);
        const QString id = s.add(s.defaultListId(), "Trip", {{"subtasks", QVariantList{
            QVariantMap{{"title", "Tickets"}, {"done", true}}, QVariantMap{{"title", ""}}, QVariantMap{{"title", "Bags"}}}}});
        const QVariantMap r = s.get(id);
        QCOMPARE(r.value("subtasks").toList().size(), 2);   // the empty one is dropped
        QVERIFY(!r.value("subtasks").toList().at(0).toMap().value("id").toString().isEmpty());
        const QVariantMap row = s.query("all").first().toMap();
        QCOMPARE(row.value("subtaskCount").toInt(), 2);
        QCOMPARE(row.value("subtaskDone").toInt(), 1);
    }

    void smartListsAndGroups()
    {
        ReminderStore s{ReminderStore::Blank{}};
        s.openMemory(false);
        s.setNow(at(2026, 6, 10, 10, 0));
        const QString l = s.defaultListId();
        s.add(l, "overdue", {{"due", iso(at(2026, 6, 9))}});
        s.add(l, "today-late", {{"due", iso(at(2026, 6, 10, 18, 0))}, {"hasTime", true}});
        s.add(l, "today-early", {{"due", iso(at(2026, 6, 10, 8, 0))}, {"hasTime", true}});
        s.add(l, "tomorrow", {{"due", iso(at(2026, 6, 11))}});
        s.add(l, "later", {{"due", iso(at(2026, 8, 1))}});
        s.add(l, "undated");

        const QVariantList today = s.query("today");
        QCOMPARE(today.size(), 3);                       // overdue + both of today
        QCOMPARE(today.at(0).toMap().value("title").toString(), QStringLiteral("overdue"));
        QCOMPARE(today.at(0).toMap().value("group").toString(), QStringLiteral("Overdue"));
        QCOMPARE(today.at(1).toMap().value("title").toString(), QStringLiteral("today-early"));
        QVERIFY(today.at(1).toMap().value("overdue").toBool());      // 08:00 has passed at 10:00
        QVERIFY(!today.at(2).toMap().value("overdue").toBool());

        const QVariantList sched = s.query("scheduled");
        QCOMPARE(sched.size(), 5);
        QCOMPARE(sched.last().toMap().value("group").toString(), QStringLiteral("Later"));
        QCOMPARE(sched.at(3).toMap().value("group").toString(), QStringLiteral("Tomorrow"));
        QCOMPARE(s.query("all").size(), 6);

        const QVariantMap c = s.counts();
        QCOMPARE(c.value("today").toInt(), 3);
        QCOMPARE(c.value("scheduled").toInt(), 5);
        QCOMPARE(c.value("all").toInt(), 6);
    }

    void listViewKeepsCompletedLast()
    {
        ReminderStore s{ReminderStore::Blank{}};
        s.openMemory(false);
        const QString l = s.defaultListId();
        const QString a = s.add(l, "a");
        s.add(l, "b");
        s.setCompleted(a, true);
        const QVariantList rows = s.query("list", l);
        QCOMPARE(rows.size(), 2);
        QCOMPARE(rows.at(0).toMap().value("title").toString(), QStringLiteral("b"));
        QCOMPARE(rows.at(1).toMap().value("group").toString(), QStringLiteral("Completed"));
        QCOMPARE(s.clearCompleted(l), 1);
        QCOMPARE(s.query("list", l).size(), 1);
    }

    void search()
    {
        ReminderStore s{ReminderStore::Blank{}};
        s.openMemory(false);
        const QString l = s.defaultListId();
        s.add(l, "Call Anna", {{"notes", "about the BIKE"}});
        s.add(l, "Groceries", {{"subtasks", QVariantList{QVariantMap{{"title", "Oat milk"}}}}});
        QCOMPARE(s.query("search", {}, "bike").size(), 1);
        QCOMPARE(s.query("search", {}, "OAT").size(), 1);
        QCOMPARE(s.query("search", {}, "zzz").size(), 0);
        QCOMPARE(s.query("search", {}, "").size(), 0);
    }

    void dueText()
    {
        ReminderStore s{ReminderStore::Blank{}};
        s.setNow(at(2026, 6, 10));
        QCOMPARE(s.dueText(iso(at(2026, 6, 10)), false), QStringLiteral("Today"));
        QCOMPARE(s.dueText(iso(at(2026, 6, 11)), false), QStringLiteral("Tomorrow"));
        QCOMPARE(s.dueText(iso(at(2026, 6, 9)), false), QStringLiteral("Yesterday"));
        QVERIFY(s.dueText(iso(at(2026, 6, 10, 9, 30)), true).startsWith(QStringLiteral("Today, ")));
        QVERIFY(s.dueText(iso(at(2026, 7, 1)), false).contains(QStringLiteral("Jul")));
        QVERIFY(s.dueText(QString(), false).isEmpty());
    }

    void persistenceRoundTrip()
    {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const QString path = dir.filePath("sub/reminders.json");
        QString id;
        {
            ReminderStore s{ReminderStore::Blank{}};
            s.open(path);
            id = s.add(s.defaultListId(), "Persist me", {{"flagged", true}, {"due", "2026-06-01T09:00:00"}, {"hasTime", true}});
            s.addList("Second", "pink", "star");
        }
        ReminderStore t{ReminderStore::Blank{}};
        t.open(path);
        QCOMPARE(t.lists().size(), 2);
        const QVariantMap r = t.get(id);
        QCOMPARE(r.value("title").toString(), QStringLiteral("Persist me"));
        QVERIFY(r.value("flagged").toBool());
        QVERIFY(r.value("hasTime").toBool());
        QCOMPARE(r.value("due").toString(), QStringLiteral("2026-06-01T09:00:00"));
    }

    void corruptFileIsMovedAside()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath("reminders.json");
        QFile f(path);
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write("{ not json");
        f.close();
        ReminderStore s{ReminderStore::Blank{}};
        s.open(path);
        QCOMPARE(s.lists().size(), 1);
        QVERIFY(QFile::exists(path + ".corrupt"));
        s.add(s.defaultListId(), "fresh");
        QVERIFY(QFile::exists(path));
    }

    void dueNotificationsFireOnce()
    {
        ReminderStore s{ReminderStore::Blank{}};
        s.openMemory(false);
        s.setNow(at(2026, 6, 10, 9, 0));
        const QString l = s.defaultListId();
        s.add(l, "later today", {{"due", iso(at(2026, 6, 10, 12, 0))}, {"hasTime", true}});
        s.add(l, "date only", {{"due", iso(at(2026, 6, 10, 0, 0))}});
        s.add(l, "ancient", {{"due", iso(at(2026, 6, 1, 8, 0))}, {"hasTime", true}});
        s.add(l, "undated");

        ReminderNotifier n;
        n.setStore(&s);
        QStringList seen;
        n.setSink([&](const QString &title, const QString &, const QString &) { seen << title; return true; });
        QCOMPARE(n.check(), 1);                          // date-only is due at 09:00; ancient is skipped silently
        QCOMPARE(seen, QStringList{QStringLiteral("date only")});
        QCOMPARE(n.check(), 0);                          // not announced twice
        s.setNow(at(2026, 6, 10, 12, 1));
        QCOMPARE(n.check(), 1);
        QCOMPARE(seen.last(), QStringLiteral("later today"));
        // completing before it is due means no notification
        const QString id = s.add(l, "done early", {{"due", iso(at(2026, 6, 10, 13, 0))}, {"hasTime", true}});
        s.setCompleted(id, true);
        s.setNow(at(2026, 6, 10, 14, 0));
        QCOMPARE(n.check(), 0);
    }

    void changingDueRearmsNotification()
    {
        ReminderStore s{ReminderStore::Blank{}};
        s.openMemory(false);
        s.setNow(at(2026, 6, 10, 9, 0));
        const QString id = s.add(s.defaultListId(), "x", {{"due", iso(at(2026, 6, 10, 8, 0))}, {"hasTime", true}});
        QCOMPARE(s.takeDue().size(), 1);
        QCOMPARE(s.takeDue().size(), 1);                 // not marked until confirmed
        s.markNotified(id);
        s.update(id, {{"notes", "same due"}, {"due", iso(at(2026, 6, 10, 8, 0))}});
        QCOMPARE(s.takeDue().size(), 0);
        s.update(id, {{"due", iso(at(2026, 6, 10, 8, 30))}});
        QCOMPARE(s.takeDue().size(), 1);
    }

    void failedDeliveryIsRetried()
    {
        ReminderStore s{ReminderStore::Blank{}};
        s.openMemory(false);
        s.setNow(at(2026, 6, 10, 9, 0));
        s.add(s.defaultListId(), "retry me", {{"due", iso(at(2026, 6, 10, 8, 0))}, {"hasTime", true}});
        ReminderNotifier n;
        n.setStore(&s);
        bool up = false;
        n.setSink([&](const QString &, const QString &, const QString &) { return up; });
        QCOMPARE(n.check(), 0);
        up = true;
        QCOMPARE(n.check(), 1);
        QCOMPARE(n.check(), 0);
    }

    void removeCanBeUndone()
    {
        ReminderStore s{ReminderStore::Blank{}};
        s.openMemory(false);
        const QString id = s.add(s.defaultListId(), "oops");
        s.remove(id);
        QVERIFY(s.get(id).isEmpty());
        QVERIFY(s.restoreRemoved());
        QCOMPARE(s.get(id).value("title").toString(), QStringLiteral("oops"));
        QVERIFY(!s.restoreRemoved());
    }

    void mockNotifierRecords()
    {
        ReminderStore s{ReminderStore::Blank{}};
        s.setMock(true);
        s.openMemory(false);
        s.setNow(at(2026, 6, 10, 9, 0));
        s.add(s.defaultListId(), "ping", {{"due", iso(at(2026, 6, 10, 8, 0))}, {"hasTime", true}});
        ReminderNotifier n;
        n.setStore(&s);
        QCOMPARE(n.check(), 1);
        QCOMPARE(n.sent().size(), 1);
        QCOMPARE(n.sent().first().toMap().value("summary").toString(), QStringLiteral("ping"));
    }

    void seedHasEveryKind()
    {
        ReminderStore s{ReminderStore::Blank{}};
        s.setMock(true);
        s.openMemory(true);
        const QVariantMap c = s.counts();
        QVERIFY(c.value("today").toInt() > 0);
        QVERIFY(c.value("scheduled").toInt() > c.value("today").toInt());
        QVERIFY(c.value("flagged").toInt() > 0);
        QVERIFY(c.value("completed").toInt() > 0);
        QVERIFY(s.lists().size() >= 3);
    }
};

QTEST_GUILESS_MAIN(TstStore)
#include "tst_store.moc"
