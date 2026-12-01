// SPDX-License-Identifier: GPL-3.0-or-later
// Full org.freedesktop.Notifications round trip on a private dbus-daemon:
// Notify (replaces_id, actions, hints), GetCapabilities, GetServerInformation,
// ActionInvoked + ActivationToken, CloseNotification and every
// NotificationClosed reason, DND gating, persistence and the group model.
#include "notificationstore.h"

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusReply>
#include <QDir>
#include <QFileInfo>
#include <QImage>
#include <QProcess>
#include <QRegularExpression>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QtTest>

namespace {
const QString kService = QStringLiteral("org.freedesktop.Notifications");
const QString kPath = QStringLiteral("/org/freedesktop/Notifications");
const QString kIface = QStringLiteral("org.freedesktop.Notifications");

// Collects the signals a client sees on the bus.
class Recorder : public QObject
{
    Q_OBJECT
public:
    struct Closed { uint id; uint reason; };
    QList<Closed> closed;
    QList<QPair<uint, QString>> actions;
    QList<QPair<uint, QString>> tokens;
public Q_SLOTS:
    void onClosed(uint id, uint reason) { closed.append({id, reason}); Q_EMIT changed(); }
    void onAction(uint id, const QString &key) { actions.append({id, key}); Q_EMIT changed(); }
    void onToken(uint id, const QString &token) { tokens.append({id, token}); Q_EMIT changed(); }
Q_SIGNALS:
    void changed();
};
} // namespace

class TstNotificationsDBus : public QObject
{
    Q_OBJECT

private:
    QProcess m_daemon;
    QString m_address;
    QDBusConnection m_server{QString()};
    QDBusConnection m_client{QString()};
    NotificationStore *m_store = nullptr;
    Recorder *m_rec = nullptr;
    bool m_haveBus = false;

    QDBusMessage call(const QString &method, const QVariantList &args)
    {
        QDBusMessage m = QDBusMessage::createMethodCall(kService, kPath, kIface, method);
        m.setArguments(args);
        // The server lives in this very thread: spin the event loop while waiting.
        return m_client.call(m, QDBus::BlockWithGui, 5000);
    }
    uint notify(const QString &app, uint replaces, const QString &summary, const QString &body = {},
                const QStringList &actions = {}, const QVariantMap &hints = {}, int timeout = -1,
                const QString &icon = {})
    {
        const QDBusMessage r = call(QStringLiteral("Notify"),
                                    {app, replaces, icon, summary, body, actions, hints, timeout});
        if (r.type() != QDBusMessage::ReplyMessage || r.arguments().isEmpty()) {
            qWarning() << "Notify failed" << r.errorName() << r.errorMessage();
            return 0;
        }
        return r.arguments().at(0).toUInt();
    }

private Q_SLOTS:
    void initTestCase()
    {
        m_daemon.setProgram(QStringLiteral("dbus-daemon"));
        m_daemon.setArguments({QStringLiteral("--session"), QStringLiteral("--nofork"), QStringLiteral("--print-address=1")});
        m_daemon.start();
        if (!m_daemon.waitForStarted(3000) || !m_daemon.waitForReadyRead(3000))
            QSKIP("dbus-daemon is not available");
        m_address = QString::fromUtf8(m_daemon.readLine()).trimmed();
        if (m_address.isEmpty())
            QSKIP("dbus-daemon printed no address");

        m_server = QDBusConnection::connectToBus(m_address, QStringLiteral("tessera-notif-server"));
        m_client = QDBusConnection::connectToBus(m_address, QStringLiteral("tessera-notif-client"));
        QVERIFY(m_server.isConnected());
        QVERIFY(m_client.isConnected());
        m_haveBus = true;

        m_store = new NotificationStore(nullptr);
        QVERIFY(m_store->registerOnBus(m_server));
        QCOMPARE(m_store->backend(), QStringLiteral("dbus"));

        m_rec = new Recorder;
        QVERIFY(m_client.connect(kService, kPath, kIface, QStringLiteral("NotificationClosed"), m_rec,
                                 SLOT(onClosed(uint, uint))));
        QVERIFY(m_client.connect(kService, kPath, kIface, QStringLiteral("ActionInvoked"), m_rec,
                                 SLOT(onAction(uint, QString))));
        QVERIFY(m_client.connect(kService, kPath, kIface, QStringLiteral("ActivationToken"), m_rec,
                                 SLOT(onToken(uint, QString))));
    }

    void cleanupTestCase()
    {
        delete m_rec;
        delete m_store;
        m_store = nullptr;
        if (m_haveBus) {
            QDBusConnection::disconnectFromBus(QStringLiteral("tessera-notif-server"));
            QDBusConnection::disconnectFromBus(QStringLiteral("tessera-notif-client"));
        }
        m_daemon.terminate();
        m_daemon.waitForFinished(2000);
    }

    void init()
    {
        m_store->setDoNotDisturb(false);
        m_store->clear();
        QTRY_VERIFY(m_store->count() == 0);
        // A round trip flushes the close signals of the previous test (D-Bus keeps order).
        call(QStringLiteral("GetCapabilities"), {});
        QTest::qWait(20);
        m_rec->closed.clear();
        m_rec->actions.clear();
        m_rec->tokens.clear();
    }

    void serverInformationAndCapabilities()
    {
        const QDBusMessage info = call(QStringLiteral("GetServerInformation"), {});
        QCOMPARE(info.type(), QDBusMessage::ReplyMessage);
        QCOMPARE(info.arguments().size(), 4);
        QCOMPARE(info.arguments().at(0).toString(), QStringLiteral("Tessera"));
        QCOMPARE(info.arguments().at(3).toString(), QStringLiteral("1.3"));

        const QDBusMessage caps = call(QStringLiteral("GetCapabilities"), {});
        QCOMPARE(caps.type(), QDBusMessage::ReplyMessage);
        const QStringList list = caps.arguments().at(0).toStringList();
        QVERIFY(list.contains(QStringLiteral("actions")));
        QVERIFY(list.contains(QStringLiteral("body")));
        QVERIFY(list.contains(QStringLiteral("persistence")));
    }

    void notifyStoresEverythingTheClientSent()
    {
        QSignalSpy posted(m_store, &NotificationStore::posted);
        QSignalSpy banner(m_store, &NotificationStore::banner);
        const QVariantMap hints{{QStringLiteral("urgency"), QVariant::fromValue<uchar>(1)},
                                {QStringLiteral("desktop-entry"), QStringLiteral("org.example.Chat.desktop")},
                                {QStringLiteral("category"), QStringLiteral("im.received")},
                                {QStringLiteral("suppress-sound"), true}};
        const uint id = notify(QStringLiteral("Chat"), 0, QStringLiteral("Alex"),
                               QStringLiteral("<b>Lunch</b> &amp; coffee?"),
                               {QStringLiteral("default"), QStringLiteral("Open"), QStringLiteral("reply"),
                                QStringLiteral("Reply")},
                               hints, -1, QStringLiteral("mail-unread"));
        QVERIFY(id > 0);
        QCOMPARE(posted.count(), 1);
        QCOMPARE(banner.count(), 1);
        QCOMPARE(m_store->count(), 1);

        const QVariantMap n = m_store->get(int(id));
        QCOMPARE(n.value("appName").toString(), QStringLiteral("Chat"));
        QCOMPARE(n.value("appId").toString(), QStringLiteral("org.example.Chat"));
        QCOMPARE(n.value("summary").toString(), QStringLiteral("Alex"));
        QCOMPARE(n.value("body").toString(), QStringLiteral("Lunch & coffee?")); // markup stripped
        QCOMPARE(n.value("iconName").toString(), QStringLiteral("mail-unread"));
        QCOMPARE(n.value("category").toString(), QStringLiteral("im.received"));
        QCOMPARE(n.value("urgency").toInt(), 1);
        QVERIFY(n.value("silent").toBool());
        const QVariantList actions = n.value("actions").toList();
        QCOMPARE(actions.size(), 2);
        QCOMPARE(actions.at(1).toMap().value("key").toString(), QStringLiteral("reply"));
        QCOMPARE(actions.at(1).toMap().value("label").toString(), QStringLiteral("Reply"));
    }

    void replacesIdUpdatesInPlace()
    {
        const uint a = notify(QStringLiteral("Player"), 0, QStringLiteral("Track 1"));
        const uint other = notify(QStringLiteral("Mail"), 0, QStringLiteral("Hello"));
        QSignalSpy updated(m_store, &NotificationStore::updated);
        QSignalSpy posted(m_store, &NotificationStore::posted);
        QSignalSpy banner(m_store, &NotificationStore::banner);

        const uint b = notify(QStringLiteral("Player"), a, QStringLiteral("Track 2"));
        QCOMPARE(b, a);
        QCOMPARE(m_store->count(), 2);
        QCOMPARE(updated.count(), 1);
        QCOMPARE(posted.count(), 0);
        QCOMPARE(m_store->get(int(a)).value("summary").toString(), QStringLiteral("Track 2"));
        // The updated one moves to the top of the list.
        QCOMPARE(m_store->model()->get(0).value("id").toUInt(), a);
        QCOMPARE(m_store->model()->get(1).value("id").toUInt(), other);
        QCOMPARE(banner.count(), 1); // the text changed, so it is news

        // Same text again: no second banner.
        notify(QStringLiteral("Player"), a, QStringLiteral("Track 2"));
        QCOMPARE(banner.count(), 1);

        // replaces_id of a notification that is gone starts a new one.
        const uint c = notify(QStringLiteral("Player"), 9999, QStringLiteral("Fresh"));
        QVERIFY(c != 9999 || m_store->count() == 3);
        QCOMPARE(m_store->count(), 3);
    }

    void actionInvokedSendsTokenActionAndClosesWithDismissed()
    {
        const uint id = notify(QStringLiteral("Chat"), 0, QStringLiteral("Alex"), QStringLiteral("Hi"),
                               {QStringLiteral("reply"), QStringLiteral("Reply")});
        m_store->invokeAction(int(id), QStringLiteral("reply"));
        QTRY_COMPARE(m_rec->closed.size(), 1);
        QCOMPARE(m_rec->tokens.size(), 1);
        QCOMPARE(m_rec->tokens.first().first, id);
        QVERIFY(!m_rec->tokens.first().second.isEmpty());
        QCOMPARE(m_rec->actions.size(), 1);
        QCOMPARE(m_rec->actions.first().first, id);
        QCOMPARE(m_rec->actions.first().second, QStringLiteral("reply"));
        QCOMPARE(m_rec->closed.first().id, id);
        QCOMPARE(m_rec->closed.first().reason, 2u); // dismissed by the user
        QCOMPARE(m_store->count(), 0);
    }

    void residentNotificationSurvivesAnAction()
    {
        const uint id = notify(QStringLiteral("Player"), 0, QStringLiteral("Playing"), {},
                               {QStringLiteral("pause"), QStringLiteral("Pause")},
                               {{QStringLiteral("resident"), true}});
        m_store->invokeAction(int(id), QStringLiteral("pause"));
        QTRY_COMPARE(m_rec->actions.size(), 1);
        QCOMPARE(m_rec->closed.size(), 0);
        QCOMPARE(m_store->count(), 1);
    }

    void tapOnNotificationRunsTheDefaultAction()
    {
        const uint id = notify(QStringLiteral("Chat"), 0, QStringLiteral("Alex"), {},
                               {QStringLiteral("default"), QStringLiteral("Open")});
        m_store->activate(int(id));
        QTRY_COMPARE(m_rec->actions.size(), 1);
        QCOMPARE(m_rec->actions.first().second, QStringLiteral("default"));
        QTRY_COMPARE(m_rec->closed.size(), 1);
        QCOMPARE(m_rec->closed.first().reason, 2u);
    }

    void closeNotificationReportsReason3()
    {
        const uint id = notify(QStringLiteral("Chat"), 0, QStringLiteral("Alex"));
        const QDBusMessage r = call(QStringLiteral("CloseNotification"), {id});
        QCOMPARE(r.type(), QDBusMessage::ReplyMessage);
        QTRY_COMPARE(m_rec->closed.size(), 1);
        QCOMPARE(m_rec->closed.first().id, id);
        QCOMPARE(m_rec->closed.first().reason, 3u);
        QCOMPARE(m_store->count(), 0);
        // Closing something that does not exist is an error reply and emits nothing.
        QCOMPARE(call(QStringLiteral("CloseNotification"), {uint(424242)}).type(), QDBusMessage::ErrorMessage);
        QTest::qWait(50);
        QCOMPARE(m_rec->closed.size(), 1);
    }

    void userDismissReportsReason2()
    {
        const uint id = notify(QStringLiteral("Chat"), 0, QStringLiteral("Alex"));
        m_store->dismiss(int(id));
        QTRY_COMPARE(m_rec->closed.size(), 1);
        QCOMPARE(m_rec->closed.first().reason, 2u);
    }

    void expireTimeoutReportsReason1()
    {
        const uint id = notify(QStringLiteral("Timer"), 0, QStringLiteral("Done"), {}, {}, {}, 60);
        QTRY_COMPARE_WITH_TIMEOUT(m_rec->closed.size(), 1, 3000);
        QCOMPARE(m_rec->closed.first().id, id);
        QCOMPARE(m_rec->closed.first().reason, 1u);
        QCOMPARE(m_store->count(), 0);
    }

    void criticalNeverExpires()
    {
        const uint id = notify(QStringLiteral("Battery"), 0, QStringLiteral("Critically low"), {}, {},
                               {{QStringLiteral("urgency"), QVariant::fromValue<uchar>(2)}}, 60);
        QTest::qWait(250);
        QCOMPARE(m_rec->closed.size(), 0);
        QCOMPARE(m_store->get(int(id)).value("urgency").toInt(), 2);
    }

    void transientIsBannerOnly()
    {
        QSignalSpy banner(m_store, &NotificationStore::banner);
        const uint id = notify(QStringLiteral("Volume"), 0, QStringLiteral("Volume"), {}, {},
                               {{QStringLiteral("transient"), true}});
        QCOMPARE(banner.count(), 1);
        QVERIFY(m_store->get(int(id)).value("transient").toBool());
        QCOMPARE(m_store->groups()->count(), 0); // not listed in the center / lock screen
    }

    void historyOverflowReportsReason4()
    {
        const uint first = notify(QStringLiteral("Spam"), 0, QStringLiteral("0"));
        for (int i = 1; i <= 200; ++i)
            m_store->notify(QStringLiteral("Spam"), QString::number(i));
        QCOMPARE(m_store->count(), 200);
        QTRY_VERIFY(!m_rec->closed.isEmpty());
        QCOMPARE(m_rec->closed.first().id, first);
        QCOMPARE(m_rec->closed.first().reason, 4u); // undefined: evicted by the history limit
    }

    void doNotDisturbSuppressesBannersButNotCritical()
    {
        QSignalSpy banner(m_store, &NotificationStore::banner);
        QSignalSpy posted(m_store, &NotificationStore::posted);
        m_store->setDoNotDisturb(true);

        notify(QStringLiteral("Chat"), 0, QStringLiteral("Quiet one"));
        QCOMPARE(posted.count(), 1); // still arrives in the list
        QCOMPARE(banner.count(), 0);
        QCOMPARE(m_store->count(), 1);

        notify(QStringLiteral("Battery"), 0, QStringLiteral("Dying"), {}, {},
               {{QStringLiteral("urgency"), QVariant::fromValue<uchar>(2)}});
        QCOMPARE(banner.count(), 1); // critical always passes

        m_store->setDoNotDisturb(false);
        notify(QStringLiteral("Chat"), 0, QStringLiteral("Loud one"));
        QCOMPARE(banner.count(), 2);
    }

    void mutedAppsAndLowUrgencyDoNotBanner()
    {
        QSignalSpy banner(m_store, &NotificationStore::banner);
        m_store->setMuted(QStringLiteral("org.example.Noisy"), true);
        notify(QStringLiteral("Noisy"), 0, QStringLiteral("x"), {}, {},
               {{QStringLiteral("desktop-entry"), QStringLiteral("org.example.Noisy")}});
        QCOMPARE(banner.count(), 0);
        notify(QStringLiteral("Low"), 0, QStringLiteral("y"), {}, {},
               {{QStringLiteral("urgency"), QVariant::fromValue<uchar>(0)}});
        QCOMPARE(banner.count(), 0);
        QCOMPARE(m_store->count(), 2);
        m_store->setMuted(QStringLiteral("org.example.Noisy"), false);
    }

    void badgesAndGroups()
    {
        QSignalSpy badges(m_store, &NotificationStore::badgesChanged);
        const QVariantMap chat{{QStringLiteral("desktop-entry"), QStringLiteral("org.example.Chat")}};
        const QVariantMap mail{{QStringLiteral("desktop-entry"), QStringLiteral("org.example.Mail")}};
        const uint c1 = notify(QStringLiteral("Chat"), 0, QStringLiteral("one"), {}, {}, chat);
        notify(QStringLiteral("Chat"), 0, QStringLiteral("two"), {}, {}, chat);
        notify(QStringLiteral("Mail"), 0, QStringLiteral("three"), {}, {}, mail);
        notify(QStringLiteral("Chat"), 0, QStringLiteral("four"), {}, {}, chat);

        QCOMPARE(m_store->badgeCount(QStringLiteral("org.example.Chat")), 3);
        QCOMPARE(m_store->badgeCount(QStringLiteral("org.example.Mail")), 1);
        QCOMPARE(m_store->badgeCount(QStringLiteral("org.example.None")), 0);
        QCOMPARE(m_store->totalBadge(), 4);
        QVERIFY(badges.count() >= 1);

        // Newest group first; Chat's latest ("four") is newer than Mail's.
        NotificationGroupModel *groups = m_store->groups();
        QCOMPARE(groups->count(), 2);
        QCOMPARE(groups->get(0).value("key").toString(), QStringLiteral("org.example.Chat"));
        QCOMPARE(groups->get(0).value("count").toInt(), 3);
        QCOMPARE(groups->get(0).value("latestSummary").toString(), QStringLiteral("four"));
        QCOMPARE(groups->get(1).value("key").toString(), QStringLiteral("org.example.Mail"));

        // A new Mail moves its group to the top.
        notify(QStringLiteral("Mail"), 0, QStringLiteral("five"), {}, {}, mail);
        QCOMPARE(groups->get(0).value("key").toString(), QStringLiteral("org.example.Mail"));
        QCOMPARE(groups->get(0).value("count").toInt(), 2);

        m_store->dismiss(int(c1));
        QCOMPARE(m_store->badgeCount(QStringLiteral("org.example.Chat")), 2);
        m_store->clearGroup(QStringLiteral("org.example.Chat"));
        QCOMPARE(groups->count(), 1);
        QCOMPARE(m_store->badgeCount(QStringLiteral("org.example.Chat")), 0);
        m_store->clear();
        QCOMPARE(groups->count(), 0);
        QCOMPARE(m_store->totalBadge(), 0);
    }

    void persistenceKeepsHistoryAcrossRestarts()
    {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const QString path = dir.filePath(QStringLiteral("state/notifications.json"));
        uint keep = 0;
        {
            NotificationStore a(nullptr);
            a.setStoragePath(path);
            keep = uint(a.post({{QStringLiteral("appName"), QStringLiteral("Chat")},
                                {QStringLiteral("appId"), QStringLiteral("org.example.Chat")},
                                {QStringLiteral("summary"), QStringLiteral("Persist me")},
                                {QStringLiteral("actions"), QVariantList{QVariantMap{{"key", "default"}, {"label", "Open"}}}},
                                {QStringLiteral("urgency"), 2}}));
            a.post({{QStringLiteral("appName"), QStringLiteral("Volume")},
                    {QStringLiteral("summary"), QStringLiteral("Transient")},
                    {QStringLiteral("transient"), true}});
            a.setMuted(QStringLiteral("org.example.Muted"), true);
            QCOMPARE(a.count(), 2);
            a.saveNow();
        }
        QVERIFY(QFile::exists(path));

        NotificationStore b(nullptr);
        b.setStoragePath(path);
        QCOMPARE(b.count(), 1); // the transient one was not kept
        const QVariantMap n = b.get(int(keep));
        QCOMPARE(n.value("summary").toString(), QStringLiteral("Persist me"));
        QCOMPARE(n.value("urgency").toInt(), 2);
        QCOMPARE(n.value("actions").toList().size(), 1);
        QVERIFY(n.value("time").toDateTime().isValid());
        QVERIFY(b.isMuted(QStringLiteral("org.example.Muted")));
        QCOMPARE(b.badgeCount(QStringLiteral("org.example.Chat")), 1);
        // New ids continue after the stored ones.
        const int next = b.notify(QStringLiteral("x"), QStringLiteral("y"));
        QVERIFY(uint(next) > keep);
    }

    void unreadableStateFileIsIgnored()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath(QStringLiteral("notifications.json"));
        QFile f(path);
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write("{ not json");
        f.close();
        NotificationStore s(nullptr);
        QTest::ignoreMessage(QtWarningMsg, QRegularExpression(QStringLiteral("ignoring unreadable")));
        s.setStoragePath(path);
        QCOMPARE(s.count(), 0);
        s.notify(QStringLiteral("a"), QStringLiteral("b"));
        QCOMPARE(s.count(), 1);
    }

    void plainTextBodiesAreNotMangled()
    {
        const uint id = notify(QStringLiteral("Chat"), 0, QStringLiteral("a<b"),
                               QStringLiteral("I <3 you, x > y & z &amp; q"));
        QCOMPARE(m_store->get(int(id)).value(QStringLiteral("summary")).toString(), QStringLiteral("a<b"));
        QCOMPARE(m_store->get(int(id)).value(QStringLiteral("body")).toString(),
                 QStringLiteral("I <3 you, x > y & z &amp; q"));
        // The markup subset that old clients still send is stripped (and only that).
        const uint id2 = notify(QStringLiteral("Chat"), 0, QStringLiteral("Hi"),
                                QStringLiteral("<b>Bold</b> &amp; <a href=\"x\">link</a>"));
        QCOMPARE(m_store->get(int(id2)).value(QStringLiteral("body")).toString(), QStringLiteral("Bold & link"));
    }

    void imageDataHintBecomesAPictureFile()
    {
        QByteArray px(2 * 8, '\0'); // 2x2 RGBA, rowstride 8
        for (int i = 0; i < px.size(); i += 4) {
            px[i] = char(0xff);
            px[i + 3] = char(0xff);
        }
        QDBusArgument arg;
        arg.beginStructure();
        arg << 2 << 2 << 8 << true << 8 << 4 << px;
        arg.endStructure();
        const uint id = notify(QStringLiteral("Chat"), 0, QStringLiteral("Alex"), QStringLiteral("hi"), {},
                               {{QStringLiteral("image-data"), QVariant::fromValue(arg)}});
        QVERIFY(id > 0);
        const QString path = m_store->get(int(id)).value(QStringLiteral("imagePath")).toString();
        QVERIFY(!path.isEmpty());
        QVERIFY(QFileInfo::exists(path));
        const QImage img(path);
        QCOMPARE(img.size(), QSize(2, 2));
        QCOMPARE(img.pixelColor(0, 0), QColor(255, 0, 0));
        // The picture is not the app icon.
        QVERIFY(m_store->get(int(id)).value(QStringLiteral("iconName")).toString().isEmpty());
        // Broken data is ignored instead of crashing the daemon.
        QDBusArgument bad;
        bad.beginStructure();
        bad << 2 << 2 << 8 << true << 8 << 4 << QByteArray(3, 'x');
        bad.endStructure();
        const uint id2 = notify(QStringLiteral("Chat"), 0, QStringLiteral("Bad"), {}, {},
                                {{QStringLiteral("icon_data"), QVariant::fromValue(bad)}});
        QVERIFY(id2 > 0);
        QVERIFY(m_store->get(int(id2)).value(QStringLiteral("imagePath")).toString().isEmpty());
        // The file goes away with the notification.
        m_store->dismiss(int(id));
        QVERIFY(!QFileInfo::exists(path));
    }

    void wrongSignatureImageDataDoesNotAbort()
    {
        // Used to abort() the whole process inside libdbus.
        for (const char *key : {"image-data", "image_data", "icon_data"}) {
            QDBusArgument bad;
            bad.beginStructure();
            bad << 1 << 2;
            bad.endStructure();
            const uint id = notify(QStringLiteral("Evil"), 0, QStringLiteral("x"), {}, {},
                                   {{QLatin1String(key), QVariant::fromValue(bad)}});
            QVERIFY(id > 0);
            QVERIFY(m_store->get(int(id)).value(QStringLiteral("imagePath")).toString().isEmpty());
            QDBusArgument strs;
            strs.beginStructure();
            strs << QStringLiteral("x") << QStringLiteral("y");
            strs.endStructure();
            QVERIFY(notify(QStringLiteral("Evil"), 0, QStringLiteral("y"), {}, {},
                           {{QLatin1String(key), QVariant::fromValue(strs)}}) > 0);
        }
    }

    void oversizedFieldsAreClamped()
    {
        QStringList acts;
        for (int i = 0; i < 30000; ++i)
            acts << QString::number(i) << QStringLiteral("L");
        const uint id = notify(QString(1000, 'a'), 0, QString(100000, 's'), QString(5000000, 'b'), acts);
        QVERIFY(id > 0);
        const QVariantMap n = m_store->get(int(id));
        QVERIFY(n.value("actions").toList().size() <= 8);
        QVERIFY(n.value("summary").toString().size() <= 256);
        QVERIFY(n.value("body").toString().size() <= 4096);
        QVERIFY(n.value("appName").toString().size() <= 64);
        // Direct post() and long labels are clamped too.
        const int id2 = m_store->post({{"summary", "s"},
                                       {"actions", QVariantList{QVariantMap{{"key", QString(500, 'k')}, {"label", QString(500, 'l')}}}}});
        const QVariantMap a = m_store->get(id2).value("actions").toList().at(0).toMap();
        QVERIFY(a.value("key").toString().size() <= 64);
        QVERIFY(a.value("label").toString().size() <= 64);
    }

    void stateFileIsOwnerOnly()
    {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const QString path = dir.filePath(QStringLiteral("state/notifications.json"));
        NotificationStore a(nullptr);
        a.setStoragePath(path);
        a.notify(QStringLiteral("Bank"), QStringLiteral("Code 482913"));
        a.saveNow();
        QVERIFY(QFile::exists(path));
        const auto perms = QFile::permissions(path);
        QVERIFY(perms & QFileDevice::WriteOwner);
        QVERIFY(!(perms & (QFileDevice::ReadGroup | QFileDevice::WriteGroup | QFileDevice::ExeGroup
                           | QFileDevice::ReadOther | QFileDevice::WriteOther | QFileDevice::ExeOther)));
        QCOMPARE(QFileInfo(path).dir().exists(), true);
        QVERIFY(!(QFile::permissions(QFileInfo(path).absolutePath()) & (QFileDevice::ReadGroup | QFileDevice::ReadOther | QFileDevice::ExeGroup | QFileDevice::ExeOther)));
    }

    void fileUrisBecomePaths()
    {
        const uint id = notify(QStringLiteral("Chat"), 0, QStringLiteral("Alex"), {}, {},
                               {{QStringLiteral("image-path"), QStringLiteral("file:///usr/share/pixmaps/a%20b.png")}},
                               -1, QStringLiteral("file:///usr/share/pixmaps/icon.png"));
        const QVariantMap n = m_store->get(int(id));
        QCOMPARE(n.value(QStringLiteral("imagePath")).toString(), QStringLiteral("/usr/share/pixmaps/a b.png"));
        QCOMPARE(n.value(QStringLiteral("iconName")).toString(), QStringLiteral("/usr/share/pixmaps/icon.png"));
    }

    void mutedAppsNotifies()
    {
        QSignalSpy spy(m_store, &NotificationStore::mutedChanged);
        m_store->setMuted(QStringLiteral("org.example.Chat"), true);
        QCOMPARE(spy.count(), 1);
        QVERIFY(m_store->mutedApps().contains(QStringLiteral("org.example.Chat")));
        m_store->setMuted(QStringLiteral("org.example.Chat"), true); // no change, no signal
        QCOMPARE(spy.count(), 1);
        m_store->setMuted(QStringLiteral("org.example.Chat"), false);
        QCOMPARE(spy.count(), 2);
        QVERIFY(m_store->mutedApps().isEmpty());
    }

    // Tessera hints: interruption level, thread groups, hidden-preview text, destructive / auth actions.
    void tesseraHintsAreParsed()
    {
        QSignalSpy banners(m_store, &NotificationStore::banner);
        const uint passive = notify(QStringLiteral("Chat"), 0, QStringLiteral("quiet"), {}, {},
                                    {{QStringLiteral("x-tessera-interruption"), QStringLiteral("passive")}});
        QCOMPARE(m_store->get(int(passive)).value("level").toString(), QStringLiteral("passive"));
        QCOMPARE(banners.count(), 0);

        const uint low = notify(QStringLiteral("Chat"), 0, QStringLiteral("low"), {}, {},
                                {{QStringLiteral("urgency"), QVariant::fromValue(uchar(0))}});
        QCOMPARE(m_store->get(int(low)).value("level").toString(), QStringLiteral("passive"));

        m_store->setDoNotDisturb(true);
        const uint ts = notify(QStringLiteral("Calendar"), 0, QStringLiteral("Leave now"), {}, {},
                               {{QStringLiteral("x-tessera-interruption"), QStringLiteral("time-sensitive")}});
        QCOMPARE(m_store->get(int(ts)).value("level").toString(), QStringLiteral("time-sensitive"));
        QCOMPARE(banners.count(), 1); // passes Do Not Disturb
        const uint quiet = notify(QStringLiteral("Calendar"), 0, QStringLiteral("Later"));
        QCOMPARE(banners.count(), 1);
        QVERIFY(m_store->get(int(quiet)).value("silenced").toBool());
        QCOMPARE(m_store->silencedCount(), 1);
        m_store->setDoNotDisturb(false);

        const QVariantMap hints{
            {QStringLiteral("desktop-entry"), QStringLiteral("org.example.Chat")},
            {QStringLiteral("x-tessera-thread"), QStringLiteral("alex")},
            {QStringLiteral("x-tessera-hidden-body"), QStringLiteral("New message")},
            {QStringLiteral("x-tessera-action-destructive"), QStringList{QStringLiteral("delete")}},
            {QStringLiteral("x-tessera-action-auth"), QStringLiteral("reply,delete")},
        };
        const uint id = notify(QStringLiteral("Chat"), 0, QStringLiteral("Alex"), QStringLiteral("Hi"),
                               {QStringLiteral("reply"), QStringLiteral("Reply"), QStringLiteral("delete"),
                                QStringLiteral("Delete"), QStringLiteral("seen"), QStringLiteral("Mark read")},
                               hints);
        const QVariantMap n = m_store->get(int(id));
        QCOMPARE(n.value("thread").toString(), QStringLiteral("alex"));
        QCOMPARE(n.value("group").toString(), QStringLiteral("org.example.Chat/alex"));
        QCOMPARE(n.value("appKey").toString(), QStringLiteral("org.example.Chat"));
        QCOMPARE(n.value("hiddenBody").toString(), QStringLiteral("New message"));
        const QVariantList acts = n.value("actions").toList();
        QCOMPARE(acts.size(), 3);
        QCOMPARE(acts.at(0).toMap().value("auth").toBool(), true);
        QCOMPARE(acts.at(0).toMap().value("destructive").toBool(), false);
        QCOMPARE(acts.at(1).toMap().value("destructive").toBool(), true);
        QCOMPARE(acts.at(1).toMap().value("auth").toBool(), true);
        QCOMPARE(acts.at(2).toMap().value("auth").toBool(), false);
    }

    // Timed mutes end by themselves (store clock), survive a restart, and a mute that already
    // ended is not loaded back.
    void timedMuteExpires()
    {
        const QDateTime start = QDateTime::fromString(QStringLiteral("2026-06-01T10:30:00"), Qt::ISODate);
        m_store->setNowOverride(start);
        const QString app = QStringLiteral("org.example.Noisy");
        QSignalSpy spy(m_store, &NotificationStore::mutedChanged);
        m_store->setMuted(app, double(start.addSecs(3600).toMSecsSinceEpoch()));
        QVERIFY(m_store->isMuted(app));
        QCOMPARE(qint64(m_store->mutedUntil(app)), start.addSecs(3600).toMSecsSinceEpoch());
        QSignalSpy banners(m_store, &NotificationStore::banner);
        m_store->post({{QStringLiteral("appName"), QStringLiteral("Noisy")}, {QStringLiteral("appId"), app},
                       {QStringLiteral("summary"), QStringLiteral("x")}});
        QCOMPARE(banners.count(), 0);

        m_store->setNowOverride(start.addSecs(1800));
        QVERIFY(m_store->isMuted(app));
        const int before = spy.count();
        m_store->setNowOverride(start.addSecs(3601));
        QVERIFY(!m_store->isMuted(app));
        QVERIFY(!m_store->mutedApps().contains(app));
        QCOMPARE(spy.count(), before + 1);
        m_store->post({{QStringLiteral("appName"), QStringLiteral("Noisy")}, {QStringLiteral("appId"), app},
                       {QStringLiteral("summary"), QStringLiteral("y")}});
        QCOMPARE(banners.count(), 1);

        // persistence: a timed mute and one until unmuted
        QTemporaryDir dir;
        const QString path = dir.filePath(QStringLiteral("n.json"));
        {
            NotificationStore a(nullptr);
            a.setNowOverride(start);
            a.setStoragePath(path);
            a.setMuted(app, double(start.addSecs(600).toMSecsSinceEpoch()));
            a.setMuted(QStringLiteral("org.example.Forever"), true);
            a.saveNow();
        }
        {
            NotificationStore b(nullptr);
            b.setNowOverride(start.addSecs(60));
            b.setStoragePath(path);
            QVERIFY(b.isMuted(app));
            QCOMPARE(b.mutedUntil(QStringLiteral("org.example.Forever")), 0.0);
        }
        {
            NotificationStore c(nullptr);
            c.setNowOverride(start.addSecs(900));
            c.setStoragePath(path);
            QVERIFY(!c.isMuted(app));
            QVERIFY(c.isMuted(QStringLiteral("org.example.Forever")));
        }
        m_store->setNowOverride(QDateTime());
    }

    // Seen state: markAllSeen moves everything to history; a replaced notification with new text is news.
    void seenAndHistory()
    {
        const uint a = notify(QStringLiteral("Chat"), 0, QStringLiteral("one"));
        notify(QStringLiteral("Mail"), 0, QStringLiteral("two"));
        QCOMPARE(m_store->recentCount(), 2);
        QCOMPARE(m_store->recent()->count(), 2);
        m_store->markAllSeen();
        QCOMPARE(m_store->recentCount(), 0);
        QCOMPARE(m_store->historyCount(), 2);
        QCOMPARE(m_store->history()->count(), 2);
        QCOMPARE(m_store->sections()->count(), 2);
        notify(QStringLiteral("Chat"), a, QStringLiteral("one"));          // same text: stays seen
        QCOMPARE(m_store->recentCount(), 0);
        notify(QStringLiteral("Chat"), a, QStringLiteral("one, edited")); // news
        QCOMPARE(m_store->recentCount(), 1);
        QCOMPARE(m_store->sections()->get(0).value("history").toBool(), false);
        QCOMPARE(m_store->sections()->get(1).value("history").toBool(), true);
    }

    // Keep these two last: they move the bus name around.
    void secondDaemonWaitsInQueueAndTakesOverWhenTheNameIsFree()
    {
        // Another daemon (here: m_store) already owns the name.
        QDBusConnection third = QDBusConnection::connectToBus(m_address, QStringLiteral("tessera-notif-other"));
        QVERIFY(third.isConnected());
        NotificationStore other(nullptr);
        QTest::ignoreMessage(QtWarningMsg, QRegularExpression(QStringLiteral("owned by another daemon")));
        QVERIFY(!other.registerOnBus(third));
        QCOMPARE(other.backend(), QStringLiteral("local"));
        // Still usable in-process.
        QVERIFY(other.notify(QStringLiteral("a"), QStringLiteral("b")) > 0);
        QCOMPARE(other.count(), 1);

        // The owner leaves: the queued store gets the name and the backend follows.
        QSignalSpy backend(&other, &NotificationStore::backendChanged);
        QVERIFY(m_server.unregisterService(kService));
        QTRY_COMPARE(other.backend(), QStringLiteral("dbus"));
        QVERIFY(backend.count() >= 1);
        QTRY_COMPARE(m_store->backend(), QStringLiteral("local"));
    }
};

QTEST_MAIN(TstNotificationsDBus)
#include "tst_notifications_dbus.moc"
