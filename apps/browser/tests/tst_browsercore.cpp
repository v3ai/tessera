// SPDX-License-Identifier: GPL-3.0-or-later
#include "browserenv.h"
#include "browserstore.h"
#include "urlutil.h"

#include <QFile>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QUrl>
#include <QTest>

class TstBrowserCore : public QObject
{
    Q_OBJECT
private slots:
    void resolve_data()
    {
        QTest::addColumn<QString>("input");
        QTest::addColumn<QString>("expected");
        QTest::newRow("domain") << "example.org" << "https://example.org";
        QTest::newRow("path") << "example.org/a/b?x=1" << "https://example.org/a/b?x=1";
        QTest::newRow("scheme kept") << "http://example.org" << "http://example.org";
        QTest::newRow("trimmed") << "  example.org  " << "https://example.org";
        QTest::newRow("localhost port") << "localhost:8080/x" << "https://localhost:8080/x";
        QTest::newRow("ip") << "192.168.1.1" << "https://192.168.1.1";
        QTest::newRow("search words") << "tide tables" << "https://duckduckgo.com/?q=tide%20tables";
        QTest::newRow("single word is search") << "orchard" << "https://duckduckgo.com/?q=orchard";
        QTest::newRow("empty") << "   " << "";
    }
    void resolve()
    {
        QFETCH(QString, input);
        QFETCH(QString, expected);
        QCOMPARE(UrlUtil::resolve(input), expected);
    }

    void hostAndFlags()
    {
        QCOMPARE(UrlUtil::displayHost("https://www.example.org/a"), QString("example.org"));
        QCOMPARE(UrlUtil::displayHost("tessera://start"), QString());
        QCOMPARE(UrlUtil::displayHost(""), QString());
        QCOMPARE(UrlUtil::shortUrl("https://www.example.org/a/b/"), QString("example.org/a/b"));
        QCOMPARE(UrlUtil::shortUrl("https://example.org/"), QString("example.org"));
        QVERIFY(UrlUtil::isSecure("https://x.y"));
        QVERIFY(!UrlUtil::isSecure("http://x.y"));
        QVERIFY(UrlUtil::isStart(""));
        QCOMPARE(UrlUtil::normalized("https://EXAMPLE.org/#top"), UrlUtil::normalized("https://example.org"));
    }

    void bookmarksAddRemoveToggle()
    {
        BrowserStore s;
        QSignalSpy spy(&s, &BrowserStore::bookmarksChanged);
        QVERIFY(s.addBookmark("https://a.example/", "A"));
        QVERIFY(!s.addBookmark("https://a.example", "A again"));          // same page
        QVERIFY(!s.addBookmark("tessera://start", "Start"));
        QCOMPARE(s.bookmarks().size(), 1);
        QVERIFY(s.isBookmarked("https://A.example"));
        QVERIFY(!s.toggleBookmark("https://a.example/", ""));
        QVERIFY(!s.isBookmarked("https://a.example/"));
        QVERIFY(s.toggleBookmark("https://b.example/x", "B"));
        QCOMPARE(spy.count(), 3);
    }

    void historyDedupAndLimit()
    {
        BrowserStore s;
        s.setNow(1'000'000);
        s.recordVisit("https://a.example/", "A");
        s.recordVisit("https://b.example/", "B");
        s.recordVisit("https://a.example", "A new title");
        QCOMPARE(s.historyCount(), 2);
        const QVariantList h = s.historyEntries();
        QCOMPARE(h.first().toMap().value("title").toString(), QString("A new title"));
        QCOMPARE(h.first().toMap().value("visits").toInt(), 2);
        s.recordVisit("tessera://start", "");
        s.recordVisit("about:blank", "");
        QCOMPARE(s.historyCount(), 2);
        s.setHistoryLimit(2);
        s.recordVisit("https://c.example/", "C");
        QCOMPARE(s.historyCount(), 2);
        QCOMPARE(s.historyEntries().last().toMap().value("title").toString(), QString("A new title"));
        s.removeHistory("https://c.example/");
        QCOMPARE(s.historyCount(), 1);
        s.clearHistory();
        QCOMPARE(s.historyCount(), 0);
    }

    void historySections()
    {
        BrowserStore s;
        const qint64 day = 24 * 3600 * 1000LL;
        const qint64 now = QDateTime(QDate(2026, 3, 14), QTime(12, 0), QTimeZone::utc()).toMSecsSinceEpoch();
        s.setNow(now - 20 * day);
        s.recordVisit("https://old.example/", "Old");
        s.setNow(now - 1 * day);
        s.recordVisit("https://y.example/", "Yesterday page");
        s.setNow(now - 3 * day);
        s.recordVisit("https://w.example/", "Weekday page");
        s.setNow(now);
        s.recordVisit("https://t.example/", "Today page");
        QStringList sections;
        for (const QVariant &v : s.historyEntries())
            sections << v.toMap().value("section").toString();
        QCOMPARE(sections.at(0), QString("Today"));
        QVERIFY(sections.contains("Yesterday"));
        QVERIFY(sections.contains("February 22, 2026"));
        QCOMPARE(s.historyEntries("weekday").size(), 1);
        QCOMPARE(s.historyEntries("nothing-matches").size(), 0);
    }

    void readingList()
    {
        BrowserStore s;
        QVERIFY(s.addToReadingList("https://a.example/post", "Post"));
        QVERIFY(!s.addToReadingList("https://a.example/post", "Post"));
        QVERIFY(!s.readingList().first().toMap().value("read").toBool());
        s.setRead("https://a.example/post", true);
        QVERIFY(s.readingList().first().toMap().value("read").toBool());
        s.removeFromReadingList("https://a.example/post");
        QVERIFY(s.readingList().isEmpty());
    }

    void suggestionsRankBookmarksFirst()
    {
        BrowserStore s;
        s.setNow(10'000);
        s.recordVisit("https://orchard.example/grafting", "Grafting basics");
        s.recordVisit("https://orchard.example/", "Orchard - field notes");
        s.recordVisit("https://harbor.example/", "Harbor tides");
        s.addBookmark("https://orchard.example/", "Orchard - field notes");
        const QVariantList r = s.suggest("orch");
        QCOMPARE(r.size(), 2);
        QCOMPARE(r.at(0).toMap().value("kind").toString(), QString("bookmark"));   // bookmark, not duplicated from history
        QCOMPARE(r.at(1).toMap().value("url").toString(), QString("https://orchard.example/grafting"));
        QCOMPARE(s.suggest("tides").size(), 1);                                     // title match
        QCOMPARE(s.suggest("zzz").size(), 0);
        QCOMPARE(s.suggest("  ").size(), 0);
        QCOMPARE(s.suggest("o", 1).size(), 1);
    }

    void persistenceRoundTrip()
    {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const QString path = dir.filePath("sub/browser.json");
        {
            BrowserStore s;
            s.setStoragePath(path);
            s.addBookmark("https://a.example/", "A");
            s.recordVisit("https://b.example/", "B");
            s.addToReadingList("https://c.example/", "C");
            s.addDownload("f.txt", "/x/f.txt", 12);
        }
        QVERIFY(QFile::exists(path));
        BrowserStore t;
        t.setStoragePath(path);
        QCOMPARE(t.bookmarks().size(), 1);
        QCOMPARE(t.historyCount(), 1);
        QCOMPARE(t.readingList().size(), 1);
        QCOMPARE(t.downloads().size(), 1);
        t.clearDownloads();
        BrowserStore u;
        u.setStoragePath(path);
        QCOMPARE(u.downloads().size(), 0);
        QCOMPARE(u.bookmarks().size(), 1);
    }

    void permissionsAndSettingsPersist()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath("browser.json");
        {
            BrowserStore s;
            s.setStoragePath(path);
            QCOMPARE(s.permission("lumen.example", "location"), QString());
            s.setPermission("Lumen.example", "location", "allow");
            s.setPermission("kiln.example", "camera", "deny");
            s.setPermission("kiln.example", "microphone", "bogus");       // ignored
            s.setSetting("browser.reader.theme", "sepia");
        }
        BrowserStore t;
        t.setStoragePath(path);
        QCOMPARE(t.permission("lumen.example", "location"), QString("allow"));
        QCOMPARE(t.permission("kiln.example", "camera"), QString("deny"));
        QCOMPARE(t.permission("kiln.example", "microphone"), QString());
        QCOMPARE(t.setting("browser.reader.theme").toString(), QString("sepia"));
        QCOMPARE(t.setting("browser.reader.size", 19).toInt(), 19);
        t.setPermission("kiln.example", "camera", "");                    // forget
        QCOMPARE(t.permission("kiln.example", "camera"), QString());
        t.clearPermissions();
        QCOMPARE(t.permission("lumen.example", "location"), QString());
    }

    void corruptFileIsIgnored()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath("browser.json");
        QFile f(path);
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write("{ not json");
        f.close();
        BrowserStore s;
        s.setStoragePath(path);
        QCOMPARE(s.bookmarks().size(), 0);
        QVERIFY(s.addBookmark("https://a.example/", "A"));
    }

    void seededMockIsDeterministic()
    {
        BrowserStore s;
        s.seedMock();
        QVERIFY(s.bookmarks().size() >= 4);
        QCOMPARE(s.historyEntries().first().toMap().value("section").toString(), QString("Today"));
        QVERIFY(!s.readingList().isEmpty());
    }

    void downloadNames()
    {
        QCOMPARE(BrowserEnv::sanitizedFileName("../../etc/passwd"), QString("_.._etc_passwd"));
        QCOMPARE(BrowserEnv::sanitizedFileName(".hidden"), QString("hidden"));
        QCOMPARE(BrowserEnv::sanitizedFileName("  "), QString("download"));
        QTemporaryDir dir;
        const QString d = dir.path();
        const QString first = BrowserEnv::uniquePath(d, "report.pdf");
        QCOMPARE(first, d + "/report.pdf");
        QVERIFY(QFile(first).open(QIODevice::WriteOnly));
        const QString second = BrowserEnv::uniquePath(d, "report.pdf");
        QCOMPARE(second, d + "/report (1).pdf");
        QVERIFY(QFile(second).open(QIODevice::WriteOnly));
        QCOMPARE(BrowserEnv::uniquePath(d, "report.pdf"), d + "/report (2).pdf");
        QCOMPARE(BrowserEnv::uniquePath(d, "noext"), d + "/noext");
    }

    // ---------------------------------------------------------------- web engine setup

    void chromiumFlagsAreAppended()
    {
        const QString flags = BrowserEnv::mergedChromiumFlags(QString());
        QVERIFY(flags.contains("--enable-viewport"));
        QVERIFY(flags.contains("--touch-events=enabled"));
        QVERIFY(flags.contains("--enable-pinch"));
        QVERIFY(flags.contains("--enable-features=OverlayScrollbar"));
    }

    void chromiumFlagsKeepUserValues()
    {
        const QString user = "--touch-events=disabled --enable-features=Foo,Bar --disable-gpu";
        const QString flags = BrowserEnv::mergedChromiumFlags(user);
        const QStringList parts = flags.split(' ');
        QVERIFY(flags.startsWith(user.section(' ', 0, 0)));                  // user's order first
        QVERIFY(parts.contains("--touch-events=disabled"));
        QVERIFY(!parts.contains("--touch-events=enabled"));                   // not clobbered
        QVERIFY(parts.contains("--disable-gpu"));
        QVERIFY(parts.contains("--enable-viewport"));
        QVERIFY(parts.contains("--enable-features=Foo,Bar,OverlayScrollbar"));  // feature lists merged
        QCOMPARE(parts.filter("--enable-features").size(), 1);
        // Idempotent: merging twice changes nothing.
        QCOMPARE(BrowserEnv::mergedChromiumFlags(flags), flags);
    }

    void mobileUserAgent()
    {
        const QString desktop = "Mozilla/5.0 (X11; Linux aarch64) AppleWebKit/537.36 (KHTML, like Gecko) "
                                "QtWebEngine/6.8.2 Chrome/122.0.6261.171 Safari/537.36";
        const QString ua = BrowserEnv::mobileUserAgent(desktop);
        QVERIFY(ua.contains("Mobile"));
        QVERIFY(ua.contains("(Linux aarch64; Mobile)"));
        QVERIFY(!ua.contains("X11"));
        QVERIFY(ua.endsWith(" Mobile Safari/537.36"));
        QVERIFY(ua.contains("Chrome/122.0.6261.171"));
        QCOMPARE(BrowserEnv::mobileUserAgent(ua), ua);                        // already mobile
        QCOMPARE(BrowserEnv::mobileUserAgent(QString()), QString());
    }

    // ---------------------------------------------------------------- URLs from outside

    void urlArguments()
    {
        QTemporaryDir dir;
        const QString file = dir.filePath("page.html");
        QFile f(file);
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.close();
        const QStringList args = { "tessera-app-browser", "--platform", "https://orchard.example",
                                   "kiln.example/issue-41", "tel:+123", "two words", file, "", "HTTP://Harbor.example/x" };
        const QStringList urls = BrowserEnv::urlsFromArguments(args);
        QCOMPARE(urls.size(), 4);
        QCOMPARE(urls.at(0), QString("https://orchard.example"));
        QCOMPARE(urls.at(1), QString("https://kiln.example/issue-41"));
        QCOMPARE(urls.at(2), QUrl::fromLocalFile(file).toString());
        QCOMPARE(urls.at(3), QString("HTTP://Harbor.example/x"));
        QVERIFY(BrowserEnv::urlsFromArguments({ "tessera-app-browser" }).isEmpty());
    }

    void externalSchemes()
    {
        QVERIFY(BrowserEnv::isExternalScheme("tel:+123"));
        QVERIFY(BrowserEnv::isExternalScheme("mailto:a@b.example"));
        QVERIFY(BrowserEnv::isExternalScheme("tessera-settings://wifi"));
        QVERIFY(!BrowserEnv::isExternalScheme("https://a.example"));
        QVERIFY(!BrowserEnv::isExternalScheme("about:blank"));
        QVERIFY(!BrowserEnv::isExternalScheme("example.org:8080/x"));
        QVERIFY(!BrowserEnv::isExternalScheme("localhost:8080"));
        QVERIFY(!BrowserEnv::isExternalScheme("tide tables"));
        QCOMPARE(BrowserEnv::externalAppName("tel:1"), QString("Phone"));
        QCOMPARE(BrowserEnv::externalAppName("tessera-settings://x"), QString("Settings"));
    }

    void requestEmitsResolvedUrl()
    {
        qputenv("TESSERA_MOCK", "1");      // never claim the bus name from a test
        BrowserEnv env;
        QSignalSpy spy(&env, &BrowserEnv::openRequested);
        env.Open("orchard.example");
        env.request("  ");
        QCOMPARE(spy.size(), 1);
        QCOMPARE(spy.at(0).at(0).toString(), QString("https://orchard.example"));
    }

    void mockDownloadLandsInDownloadsDir()
    {
        qputenv("TESSERA_MOCK", "1");
        BrowserEnv env;
        QVERIFY(env.mock());
        const QString p = env.writeMockDownload("sample-tst.txt");
        QVERIFY(!p.isEmpty());
        QVERIFY(p.startsWith(env.downloadsDir()));
        QVERIFY(QFile::exists(p));
        QFile::remove(p);
    }
};

QTEST_MAIN(TstBrowserCore)
#include "tst_browsercore.moc"
