// SPDX-License-Identifier: GPL-3.0-or-later
// IconPackService against a small HTTP server: what was typed, which picture goes to which app, the
// download, the folder it leaves, a newer version, and everything that can go wrong.
#include "iconpackservice.h"
#include "prefsstore.h"

#include <QBuffer>
#include <QDir>
#include <QFile>
#include <QImage>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSignalSpy>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTemporaryDir>
#include <QtTest>

namespace {

QByteArray png(const QColor &c, int side = 48)
{
    QImage img(side, side, QImage::Format_ARGB32);
    img.fill(c);
    QByteArray out;
    QBuffer buf(&out);
    buf.open(QIODevice::WriteOnly);
    img.save(&buf, "PNG");
    return out;
}

const QByteArray kAppfilter = R"(<?xml version="1.0"?><resources>
 <!-- a comment -->
 <item component="ComponentInfo{com.android.dialer/com.android.dialer.Main}" drawable="new_phone" />
 <item component="ComponentInfo{com.android.dialer/com.android.dialer.Other}" drawable="old_phone" />
 <item component="ComponentInfo{com.android.contacts/com.android.contacts.People}" drawable="new_phone" />
 <item component="ComponentInfo{com.android.settings/com.android.settings.Settings}" drawable="gear" />
 <item component="ComponentInfo{com.android.calendar/com.android.calendar.Main}" drawable="cal" />
 <item component="ComponentInfo{com.android.mms/com.android.mms.Main}" drawable="vector_only" />
 <item component=":BROWSER" drawable="gear" />
</resources>)";

class Server : public QTcpServer
{
    Q_OBJECT
public:
    QHash<QString, QByteArray> files; // path -> body; "" = never answered
    int status = 200;
    QStringList asked;

    Server()
    {
        connect(this, &QTcpServer::newConnection, this, [this] {
            QTcpSocket *s = nextPendingConnection();
            connect(s, &QTcpSocket::readyRead, this, [this, s] {
                const QByteArray head = s->peek(65536);
                if (!head.contains("\r\n\r\n"))
                    return;
                s->readAll();
                const QString path = QUrl::fromPercentEncoding(head.split(' ').value(1)).section(QLatin1Char('?'), 0, 0);
                asked << path;
                const bool known = files.contains(path);
                const QByteArray body = files.value(path);
                if (known && body.isEmpty())
                    return;
                const int code = status != 200 ? status : known ? 200 : 404;
                s->write("HTTP/1.1 " + QByteArray::number(code) + " X\r\nContent-Length: " + QByteArray::number(body.size())
                         + "\r\nConnection: close\r\n\r\n" + body);
                s->disconnectFromHost();
            });
        });
    }
    QUrl url() const { return QUrl(QStringLiteral("http://127.0.0.1:%1").arg(serverPort())); }
    void project(const QString &name, const QHash<QString, QByteArray> &content)
    {
        files.clear();
        QJsonArray tree{QJsonObject{{"path", "res"}, {"type", "tree"}}};
        for (auto it = content.cbegin(); it != content.cend(); ++it) {
            tree << QJsonObject{{"path", it.key()}, {"type", "blob"}};
            files.insert("/" + name + "/HEAD/" + it.key(), it.value());
        }
        files.insert("/repos/" + name + "/git/trees/HEAD", QJsonDocument(QJsonObject{{"tree", tree}}).toJson());
    }
};

} // namespace

class TstIconPacks : public QObject
{
    Q_OBJECT

    QTemporaryDir m_tmp;
    Server m_server;

    bool add(IconPackService &s, const QString &source)
    {
        QSignalSpy done(&s, &IconPackService::finished);
        s.install(source);
        return (done.count() || done.wait(5000)) && done.first().first().toBool();
    }
    static QHash<QString, QByteArray> android()
    {
        return {{"app/src/main/res/xml/appfilter.xml", kAppfilter},
                {"app/src/main/res/drawable-mdpi/new_phone.png", png(Qt::black)},
                {"app/src/main/res/drawable-xxxhdpi/new_phone.png", png(Qt::green)},
                {"app/src/main/res/drawable-xxxhdpi/old_phone.png", png(Qt::red)},
                {"app/src/main/res/drawable-nodpi/gear.png", png(Qt::gray, 1024)},
                {"app/src/main/res/drawable-nodpi/cal.png", png(Qt::white)},
                {"app/src/main/res/drawable/vector_only.xml", "<vector/>"}};
    }

private Q_SLOTS:
    void initTestCase()
    {
        PrefsStore::instance()->setMemoryOnly(true);
        QVERIFY(m_tmp.isValid());
        QVERIFY(m_server.listen(QHostAddress::LocalHost));
    }
    void init()
    {
        PrefsStore::instance()->remove("homescreen.iconPack");
        m_server.status = 200;
        m_server.asked.clear();
        QDir(m_tmp.filePath("packs")).removeRecursively();
    }

    void projectNames_data()
    {
        QTest::addColumn<QString>("typed");
        QTest::addColumn<QString>("project");
        QTest::newRow("short") << " owner/name " << "owner/name";
        QTest::newRow("address") << "https://github.com/Owner/My.Icons" << "Owner/My.Icons";
        QTest::newRow("no scheme") << "github.com/owner/name/" << "owner/name";
        QTest::newRow("clone address") << "https://github.com/owner/name.git" << "owner/name";
        QTest::newRow("page") << "https://github.com/owner/name/tree/main/icons?x=1#top" << "owner/name";
        QTest::newRow("empty") << "" << "";
        QTest::newRow("one word") << "name" << "";
        QTest::newRow("other site") << "https://example.org/owner/name" << "";
        QTest::newRow("dots") << "owner/.." << "";
    }
    void projectNames()
    {
        QFETCH(QString, typed);
        QTEST(IconPackService::projectOf(typed), "project");
    }

    void androidPackPictures()
    {
        const auto p = IconPackService::androidPictures(android().keys(), kAppfilter);
        // The largest picture of the first entry; contacts would repeat the phone's; the calendar shows
        // the date; a vector drawable cannot be drawn.
        QCOMPARE(p.size(), 2);
        QCOMPARE(p.value("org.tessera.Phone"), QString("app/src/main/res/drawable-xxxhdpi/new_phone.png"));
        QCOMPARE(p.value("org.tessera.Settings"), QString("app/src/main/res/drawable-nodpi/gear.png"));
        QVERIFY(IconPackService::androidPictures(android().keys(), "not xml <").isEmpty());
    }

    void addsAnAndroidPack()
    {
        IconPackService s;
        s.setRoot(m_tmp.filePath("packs"));
        s.setServers(m_server.url(), m_server.url());
        m_server.project("owner/Round-Icons", android());
        QVERIFY(add(s, "https://github.com/owner/Round-Icons"));
        QCOMPARE(s.error(), QString());
        QVERIFY(!s.busy());
        QCOMPARE(s.packs().size(), 1);
        const QVariantMap pack = s.packs().first().toMap();
        QCOMPARE(pack.value("name").toString(), QString("Round-Icons"));
        QCOMPARE(pack.value("source").toString(), QString("owner/Round-Icons"));
        QCOMPARE(pack.value("count").toInt(), 2);
        // In use at once; only the two pictures were fetched.
        QCOMPARE(s.current(), pack.value("id").toString());
        QCOMPARE(PrefsStore::instance()->value("homescreen.iconPack").toString(), pack.value("id").toString());
        QCOMPARE(m_server.asked.size(), 4);
        const QString dir = m_tmp.filePath("packs/") + pack.value("id").toString();
        const QImage phone(dir + "/org.tessera.Phone.png");
        QCOMPARE(phone.pixelColor(5, 5), QColor(Qt::green));
        QCOMPARE(QImage(dir + "/org.tessera.Settings.png").size(), QSize(512, 512)); // scaled down
        QCOMPARE(QDir(m_tmp.filePath("packs")).entryList(QDir::AllEntries | QDir::Hidden | QDir::NoDotAndDotDot).size(), 1);

        // The same version again changes nothing; a newer one takes its place.
        QVERIFY(add(s, "owner/Round-Icons"));
        QCOMPARE(s.packs().size(), 1);
        QCOMPARE(s.current(), pack.value("id").toString());
        auto newer = android();
        newer["app/src/main/res/drawable-xxxhdpi/new_phone.png"] = png(Qt::blue);
        m_server.project("owner/Round-Icons", newer);
        QVERIFY(add(s, "owner/Round-Icons"));
        QCOMPARE(s.packs().size(), 1);
        QVERIFY(s.current() != pack.value("id").toString());
        QVERIFY(!QDir(dir).exists());

        // Deleting the pack in use goes back to Vera's icons.
        s.remove("..");
        QCOMPARE(s.packs().size(), 1);
        s.remove(s.current());
        QCOMPARE(s.packs().size(), 0);
        QCOMPARE(s.current(), QString());
        QCOMPARE(s.currentName(), QString("Vera"));
        QVERIFY(QDir(m_tmp.path()).exists());
    }

    void addsAVeraPack()
    {
        IconPackService s;
        s.setRoot(m_tmp.filePath("packs"));
        s.setServers(m_server.url(), m_server.url());
        m_server.project("me/mono", {{"icons/org.tessera.Phone.svg", "<svg xmlns='http://www.w3.org/2000/svg'/>"},
                                     {"icons/org.tessera.Phone-dark.svg", "<svg xmlns='http://www.w3.org/2000/svg'/>"},
                                     {"icons/org.tessera.Calendar.png", png(Qt::white)},
                                     {"README.md", "hello"}});
        QVERIFY(add(s, "me/mono"));
        const QString dir = m_tmp.filePath("packs/") + s.current();
        QCOMPARE(QDir(dir).entryList(QDir::Files, QDir::Name),
                 QStringList({"org.tessera.Calendar.png", "org.tessera.Phone-dark.svg", "org.tessera.Phone.svg", "pack.json"}));
    }

    void whatGoesWrong()
    {
        IconPackService s;
        s.setRoot(m_tmp.filePath("packs"));
        s.setServers(m_server.url(), m_server.url());
        QVERIFY(!add(s, "owner/nothing"));
        QCOMPARE(s.error(), QString("There is no such project on GitHub."));
        m_server.project("owner/app", {{"README.md", "hello"}});
        QVERIFY(!add(s, "owner/app"));
        QCOMPARE(s.error(), QString("This project is not an icon pack."));
        m_server.project("owner/app", {{"appfilter.xml", "<resources><item component='ComponentInfo{a.b/c}' drawable='x'/></resources>"}});
        QVERIFY(!add(s, "owner/app"));
        QCOMPARE(s.error(), QString("This icon pack has no icons for Vera's apps."));
        // A picture that is listed but not there: nothing is left behind.
        m_server.project("owner/app", android());
        m_server.files.remove("/owner/app/HEAD/app/src/main/res/drawable-nodpi/gear.png");
        QVERIFY(!add(s, "owner/app"));
        QCOMPARE(s.error(), QString("The icon pack is incomplete."));
        // Pictures that are not pictures.
        m_server.project("owner/app", {{"appfilter.xml", kAppfilter}, {"res/drawable/gear.png", "not a picture"}});
        QVERIFY(!add(s, "owner/app"));
        QCOMPARE(s.error(), QString("The icons of this pack cannot be read."));
        m_server.status = 403;
        QVERIFY(!add(s, "owner/app"));
        QCOMPARE(s.error(), QString("GitHub is busy. Try again in an hour."));
        QCOMPARE(s.packs().size(), 0);
        QCOMPARE(s.current(), QString());
        QVERIFY(QDir(m_tmp.filePath("packs")).entryList(QDir::AllEntries | QDir::Hidden | QDir::NoDotAndDotDot).isEmpty());

        // A typo says so without asking anyone.
        m_server.asked.clear();
        s.install("my icons");
        QVERIFY(!s.busy());
        QVERIFY(!s.error().isEmpty());
        QVERIFY(m_server.asked.isEmpty());
    }

    void cancelStopsTheDownload()
    {
        IconPackService s;
        s.setRoot(m_tmp.filePath("packs"));
        s.setServers(m_server.url(), m_server.url());
        m_server.project("owner/slow", android());
        m_server.files["/owner/slow/HEAD/app/src/main/res/drawable-nodpi/gear.png"].clear(); // never answers
        s.install("owner/slow");
        QTRY_COMPARE(m_server.asked.size(), 4);
        QVERIFY(s.busy());
        s.cancel();
        QVERIFY(!s.busy());
        QCOMPARE(s.error(), QString());
        QTest::qWait(100);
        QCOMPARE(s.packs().size(), 0);
    }
};

QTEST_GUILESS_MAIN(TstIconPacks)
#include "tst_iconpacks.moc"
