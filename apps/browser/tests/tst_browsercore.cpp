// SPDX-License-Identifier: GPL-3.0-or-later
#include "browserenv.h"
#include "browserstore.h"
#include "readerextractor.h"
#include "urlutil.h"

#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QImage>
#include <QLocalSocket>
#include <QProcess>
#include <QQuickItem>
#include <QQuickView>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QUrl>
#include <QTest>

#include <unistd.h>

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

    void historyOnePerDayAndPruning()
    {
        BrowserStore s;
        const qint64 day = 24 * 3600 * 1000LL;
        const qint64 now = QDateTime(QDate(2026, 3, 14), QTime(12, 0)).toMSecsSinceEpoch();
        QCOMPARE(s.historyLimit(), 5000);
        // the same page on two days: two entries; twice on one day (fragment ignored): one
        s.setNow(now - day);
        s.recordVisit("https://a.example/page", "A");
        s.setNow(now);
        s.recordVisit("https://a.example/page", "A");
        s.recordVisit("https://a.example/page#part-2", "A again");
        QCOMPARE(s.historyCount(), 2);
        QCOMPARE(s.historyEntries().first().toMap().value("visits").toInt(), 2);
        QCOMPARE(s.historyEntries().first().toMap().value("title").toString(), QString("A again"));
        QVERIFY(!s.historyEntries().first().toMap().value("timeText").toString().isEmpty());
        // suggestions show the page once
        QCOMPARE(s.suggest("a.example").size(), 1);
        // 90 days: a visit 91 days old goes at the next visit
        s.setNow(now - 91 * day);
        s.recordVisit("https://old.example/", "Old");
        s.setNow(now - 89 * day);
        s.recordVisit("https://kept.example/", "Kept");
        QCOMPARE(s.historyCount(), 4);
        s.setNow(now);
        s.recordVisit("https://b.example/", "B");
        QCOMPARE(s.historyCount(), 4);
        QCOMPARE(s.historyEntries("old.example").size(), 0);
        QCOMPARE(s.historyEntries("kept.example").size(), 1);
        // removing one day's entry keeps the other
        const qint64 yesterday = s.historyEntries("a.example").last().toMap().value("time").toLongLong();
        s.removeHistory("https://a.example/page", yesterday);
        QCOMPARE(s.historyEntries("a.example").size(), 1);
    }

    void historyClearRanges()
    {
        BrowserStore s;
        const qint64 h = 3600 * 1000LL;
        const qint64 now = QDateTime(QDate(2026, 3, 14), QTime(12, 0)).toMSecsSinceEpoch();
        const struct { const char *url; qint64 ago; } visits[] = {
            { "https://week.example/", 72 * h }, { "https://yesterday.example/", 20 * h },
            { "https://morning.example/", 5 * h }, { "https://recent.example/", h / 2 },
        };
        for (const auto &v : visits) {
            s.setNow(now - v.ago);
            s.recordVisit(QString::fromLatin1(v.url), "");
        }
        s.setNow(now);
        QCOMPARE(s.historyCount(), 4);
        QCOMPARE(s.clearRecentHistory("hour"), 1);
        QCOMPARE(s.clearRecentHistory("today"), 1);
        QCOMPARE(s.historyEntries("yesterday").size(), 1);
        QCOMPARE(s.clearRecentHistory("yesterday"), 1);
        QCOMPARE(s.historyCount(), 1);
        QCOMPARE(s.clearRecentHistory("nonsense"), 0);
        QCOMPARE(s.clearRecentHistory("all"), 1);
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

    void tabsPersistWithoutPrivateOnes()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath("browser.json");
        {
            BrowserStore s;
            s.setStoragePath(path);
            QVariantMap a { { "url", "https://kiln.example/" }, { "title", "Kiln" } };
            QVariantMap p { { "url", "https://secret.example/" }, { "title", "Secret" }, { "private", true } };
            QVariantMap start { { "url", "" }, { "title", "" } };
            s.setTabs({ a, p, start }, 7);                  // index clamped to the kept tabs
        }
        BrowserStore t;
        t.setStoragePath(path);
        const QVariantList tabs = t.savedTabs();
        QCOMPARE(tabs.size(), 2);
        QCOMPARE(tabs.at(0).toMap().value("url").toString(), QString("https://kiln.example/"));
        QCOMPARE(tabs.at(0).toMap().value("title").toString(), QString("Kiln"));
        QCOMPARE(tabs.at(1).toMap().value("url").toString(), QString());
        QCOMPARE(t.savedCurrentTab(), 1);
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

    // A build chroot without a writable /dev/shm (an aarch64 package build under emulation): Chromium must keep
    // its shared memory elsewhere or it aborts at start.
    void chromiumAvoidsAnUnwritableShm()
    {
        QTemporaryDir d;
        QVERIFY(d.isValid());
        QCOMPARE(BrowserEnv::environmentChromiumSwitches(d.path()), QStringList());
        QCOMPARE(BrowserEnv::environmentChromiumSwitches(d.filePath("missing")),
                 QStringList({"--disable-dev-shm-usage"}));
        QVERIFY(QFile::setPermissions(d.path(), QFile::ReadOwner | QFile::ExeOwner));
        if (::access(QFile::encodeName(d.path()).constData(), W_OK) == 0)
            QSKIP("running as root: permissions are not enforced");
        QCOMPARE(BrowserEnv::environmentChromiumSwitches(d.path()), QStringList({"--disable-dev-shm-usage"}));
        QVERIFY(QFile::setPermissions(d.path(), QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        const QString flags = BrowserEnv::mergedChromiumFlags(
            "--no-sandbox", BrowserEnv::mobileChromiumSwitches() + QStringList{"--disable-dev-shm-usage"});
        QVERIFY(flags.split(' ').contains("--disable-dev-shm-usage"));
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

    // ---------------------------------------------------------------- reader

    static QString fixture(const char *name)
    {
        QFile f(QFINDTESTDATA(QString("fixtures/") + name));
        if (!f.open(QIODevice::ReadOnly))
            return QString();
        return QString::fromUtf8(f.readAll());
    }

    void readerExtractsAnArticle()
    {
        const QString html = fixture("article.html");
        QVERIFY(!html.isEmpty());
        const QVariantMap r = ReaderExtractor::extract(html, "https://kiln.example/issues/41");
        QVERIFY(r.value("readable").toBool());
        QCOMPARE(r.value("title").toString(), QString("Why stone walls lean"));
        QCOMPARE(r.value("byline").toString(), QString("Mara Ellison"));
        QCOMPARE(r.value("siteName").toString(), QString("Kiln Weekly"));
        QCOMPARE(r.value("published").toString(), QString("2026-03-02T08:00:00Z"));
        QCOMPARE(r.value("leadImage").toString(), QString("https://kiln.example/img/wall.jpg"));
        QVERIFY(r.value("paragraphs").toInt() >= 4);
        QVERIFY(r.value("minutes").toInt() >= 1);
        QVERIFY(r.value("excerpt").toString().startsWith("Every dry stone wall leans"));

        const QString clean = r.value("html").toString();
        QVERIFY(clean.contains("<h2>Reading the batter</h2>"));
        QVERIFY(clean.contains("<em>friction</em>"));
        QVERIFY(clean.contains("<blockquote>"));
        QVERIFY(clean.contains("href=\"https://kiln.example/issues/38\""));                    // resolved
        QVERIFY(clean.contains("src=\"https://kiln.example/issues/images/batter.png\""));
        QVERIFY(clean.contains("alt=\"Cross section of a wall\""));
        QVERIFY(!clean.contains("<h1>"));                       // the title is shown separately
        QVERIFY(!clean.contains("script", Qt::CaseInsensitive));
        QVERIFY(!clean.contains("javascript:"));
        QVERIFY(!clean.contains("Share this"));                 // penalised container
        QVERIFY(!clean.contains("Subscribe"));                  // sidebar
        QVERIFY(!clean.contains("cold shed"));                  // footer
        QVERIFY(!clean.contains("class="));                     // only href/src/alt survive

        const QVariantList blocks = r.value("blocks").toList();
        QVERIFY(blocks.size() >= 8);
        QCOMPARE(blocks.first().toMap().value("type").toString(), QString("p"));
        QVERIFY(blocks.first().toMap().value("text").toString().startsWith("Every dry stone"));   // byline line dropped
        QStringList types;
        for (const QVariant &b : blocks) {
            types << b.toMap().value("type").toString();
            QVERIFY(!b.toMap().value("text").toString().contains("Share this"));
        }
        QVERIFY(types.contains("h2"));
        QVERIFY(types.contains("quote"));
        QVERIFY(types.contains("img"));
        QVERIFY(types.contains("caption"));
        QCOMPARE(types.count("li"), 2);
        bool sawLink = false;
        for (const QVariant &b : blocks)
            sawLink = sawLink || b.toMap().value("text").toString().contains("<a href=\"https://kiln.example/issues/38\">different hand</a>");
        QVERIFY(sawLink);
    }

    void readerRejectsAListPage()
    {
        const QVariantMap r = ReaderExtractor::extract(fixture("list.html"), "https://kiln.example/issues");
        QVERIFY(!r.value("readable").toBool());
        QVERIFY(r.value("paragraphs").toInt() < ReaderExtractor::MinParagraphs);
    }

    void readerRejectsAnEmptyPage()
    {
        const QVariantMap r = ReaderExtractor::extract(fixture("empty.html"), "https://kiln.example/");
        QVERIFY(!r.value("readable").toBool());
        QCOMPARE(r.value("paragraphs").toInt(), 0);
        QVERIFY(!ReaderExtractor::extract(QString(), QString()).value("readable").toBool());
        // Broken markup never hangs or crashes.
        QVERIFY(!ReaderExtractor::extract("<p>unclosed <b>bold <a href='x", "https://a.example/").value("readable").toBool());
        QVERIFY(!ReaderExtractor::extract("<<<>>> </p></div> &#xZZ; &unknown; <!-- open", "https://a.example/").value("readable").toBool());
    }

    // ---- staying alive: the control socket and the launcher
    void controlMessages()
    {
        bool show = false;
        QCOMPARE(BrowserEnv::parseControl("show\n", &show), QStringList());
        QVERIFY(show);
        QCOMPARE(BrowserEnv::parseControl("ping\n", &show), QStringList());
        QVERIFY(!show);                                     // a second --background start
        QCOMPARE(BrowserEnv::parseControl("open https://orchard.example/a\nopen harbor.example\n", &show),
                 (QStringList{"https://orchard.example/a", "https://harbor.example"}));
        QVERIFY(show);
        // Other apps' schemes and options are not pages, but the window still comes.
        QCOMPARE(BrowserEnv::parseControl("open tel:+15550100\nopen --version\n", &show), QStringList());
        QVERIFY(show);
        QCOMPARE(BrowserEnv::parseControl(QByteArray(), &show), QStringList());
        QVERIFY(show);
    }

    void controlSocketPathFollowsTheEnvironment()
    {
        const QByteArray run = qgetenv("XDG_RUNTIME_DIR");
        qunsetenv("TESSERA_BROWSER_SOCKET");
        qputenv("XDG_RUNTIME_DIR", "/run/user/4242");
        QCOMPARE(BrowserEnv::controlSocketPath(), QStringLiteral("/run/user/4242/tessera-browser.sock"));
        qputenv("TESSERA_BROWSER_SOCKET", "/tmp/elsewhere.sock");
        QCOMPARE(BrowserEnv::controlSocketPath(), QStringLiteral("/tmp/elsewhere.sock"));
        qunsetenv("TESSERA_BROWSER_SOCKET");
        qputenv("XDG_RUNTIME_DIR", run);
    }

    void engineAnswersTheControlSocket()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath("b.sock");
        qputenv("TESSERA_MOCK", "1");
        {
            BrowserEnv plain;                               // mock runs take no socket by themselves
            QVERIFY(!plain.keepAlive());
        }
        qputenv("TESSERA_BROWSER_SOCKET", QFile::encodeName(path));
        BrowserEnv env;
        QVERIFY(env.keepAlive());
        QVERIFY(!env.startHidden());
        QSignalSpy opened(&env, &BrowserEnv::openRequested);
        QSignalSpy activated(&env, &BrowserEnv::activateRequested);
        QSignalSpy closed(&env, &BrowserEnv::closeRequested);
        auto say = [&](const QByteArray &message) {
            QLocalSocket s;
            s.connectToServer(path);
            if (!s.waitForConnected(2000))
                return QByteArray("no connection");
            s.write(message);
            s.flush();
            QByteArray answer;
            QElapsedTimer t;
            t.start();
            while (!answer.contains('\n') && t.elapsed() < 5000) {
                QCoreApplication::processEvents(QEventLoop::AllEvents, 20);
                answer += s.readAll();
            }
            return answer;
        };
        QCOMPARE(say("open https://orchard.example/a\n"), QByteArray("ok\n"));
        QTRY_COMPARE(opened.size(), 1);
        QCOMPARE(opened.first().first().toString(), QStringLiteral("https://orchard.example/a"));
        QCOMPARE(activated.size(), 1);
        QCOMPARE(say("show\n"), QByteArray("ok\n"));
        QTRY_COMPARE(activated.size(), 2);
        QCOMPARE(say("ping\n"), QByteArray("ok\n"));
        QCOMPARE(say("close\n"), QByteArray("ok\n"));
        QTRY_COMPARE(closed.size(), 1);
        QCOMPARE(activated.size(), 2);
        QCOMPARE(opened.size(), 1);

        // A second engine leaves the living one its socket.
        BrowserEnv second;
        QVERIFY(!second.keepAlive());
        QCOMPARE(say("show\n"), QByteArray("ok\n"));
        QTRY_COMPARE(activated.size(), 3);
        qunsetenv("TESSERA_BROWSER_SOCKET");
        QGuiApplication::setQuitOnLastWindowClosed(true);
    }

    void staleSocketIsTakenOver()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath("b.sock");
        {
            QFile f(path);                                  // what a killed engine leaves behind
            QVERIFY(f.open(QIODevice::WriteOnly));
        }
        qputenv("TESSERA_MOCK", "1");
        qputenv("TESSERA_BROWSER_SOCKET", QFile::encodeName(path));
        BrowserEnv env;
        QVERIFY(env.keepAlive());
        qunsetenv("TESSERA_BROWSER_SOCKET");
        QGuiApplication::setQuitOnLastWindowClosed(true);
    }

#ifdef BROWSER_LAUNCHER
    // The launcher: `engine` stands in for tessera-app-browser-engine and prints its arguments.
private:
    struct Launch {
        int exit = -1;
        QByteArray out;
    };
    // The stand-in engine: prints its arguments. Not /bin/echo: the launcher passes its own argv[0]
    // on, and a BusyBox /bin/echo (where /bin is BusyBox) picks its applet by argv[0], so
    // it answered "applet not found" with exit 127.
    static QString fakeEngine()
    {
        static QTemporaryDir dir;
        const QString path = dir.filePath(QStringLiteral("engine"));
        if (!QFileInfo::exists(path)) {
            QFile f(path);
            if (f.open(QIODevice::WriteOnly)) {
                f.write("#!/bin/sh\nprintf '%s\\n' \"$*\"\n");
                f.close();
                f.setPermissions(f.permissions() | QFileDevice::ExeOwner);
            }
        }
        return path;
    }
    static Launch launch(const QString &socket, const QStringList &args, const QStringList &extraEnv = {})
    {
        QProcess p;
        QProcessEnvironment e = QProcessEnvironment::systemEnvironment();
        e.remove(QStringLiteral("TESSERA_MOCK"));
        e.remove(QStringLiteral("TESSERA_APP_SHOT"));
        e.remove(QStringLiteral("TESSERA_BROWSER_KEEPALIVE"));
        e.insert(QStringLiteral("TESSERA_BROWSER_SOCKET"), socket);
        e.insert(QStringLiteral("TESSERA_BROWSER_ENGINE"), fakeEngine());
        for (const QString &kv : extraEnv)
            e.insert(kv.section(QLatin1Char('='), 0, 0), kv.section(QLatin1Char('='), 1));
        p.setProcessEnvironment(e);
        p.start(QStringLiteral(BROWSER_LAUNCHER), args);
        Launch l;
        QElapsedTimer t;
        t.start();
        // The engine's side of the socket lives in this thread: keep its event loop going.
        while (p.state() != QProcess::NotRunning && t.elapsed() < 20000)
            QCoreApplication::processEvents(QEventLoop::AllEvents, 20);
        if (p.state() != QProcess::NotRunning) {
            p.kill();
            p.waitForFinished();
            return l;
        }
        l.exit = p.exitStatus() == QProcess::NormalExit ? p.exitCode() : -2;
        l.out = p.readAllStandardOutput().trimmed();
        return l;
    }

private slots:
    void launcherBecomesTheEngineWhenNoneRuns()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath("b.sock");
        Launch l = launch(path, {"https://orchard.example/a"});
        QCOMPARE(l.exit, 0);
        QCOMPARE(l.out, QByteArray("https://orchard.example/a"));       // exec'd with the same arguments
        l = launch(path, {"--background"});
        QCOMPARE(l.out, QByteArray("--background"));
        l = launch(path, {});
        QCOMPARE(l.exit, 0);
        QCOMPARE(l.out, QByteArray());
        // Closing or ending an engine that is not there starts nothing.
        l = launch(path, {"--quit"});
        QCOMPARE(l.exit, 0);
        QCOMPARE(l.out, QByteArray());
    }

    void launcherWakesTheLivingEngine()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath("b.sock");
        qputenv("TESSERA_MOCK", "1");
        qputenv("TESSERA_BROWSER_SOCKET", QFile::encodeName(path));
        BrowserEnv env;
        qunsetenv("TESSERA_BROWSER_SOCKET");
        QVERIFY(env.keepAlive());
        QSignalSpy opened(&env, &BrowserEnv::openRequested);
        QSignalSpy activated(&env, &BrowserEnv::activateRequested);
        QSignalSpy closed(&env, &BrowserEnv::closeRequested);

        Launch l = launch(path, {});
        QCOMPARE(l.exit, 0);
        QCOMPARE(l.out, QByteArray());                      // no second engine
        QTRY_COMPARE(activated.size(), 1);
        QCOMPARE(opened.size(), 0);

        l = launch(path, {"https://orchard.example/a", "harbor.example"});
        QCOMPARE(l.out, QByteArray());
        QTRY_COMPARE(opened.size(), 2);
        QCOMPARE(opened.at(1).first().toString(), QStringLiteral("https://harbor.example"));
        QCOMPARE(activated.size(), 2);

        // A local file is sent with its full path (the engine has another working directory).
        QFile page(dir.filePath("page.html"));
        QVERIFY(page.open(QIODevice::WriteOnly));
        page.write("<p>hello</p>");
        page.close();
        {
            QProcess p;
            QProcessEnvironment e = QProcessEnvironment::systemEnvironment();
            e.remove(QStringLiteral("TESSERA_MOCK"));
            e.remove(QStringLiteral("TESSERA_APP_SHOT"));
            e.insert(QStringLiteral("TESSERA_BROWSER_SOCKET"), path);
            e.insert(QStringLiteral("TESSERA_BROWSER_ENGINE"), fakeEngine());
            p.setProcessEnvironment(e);
            p.setWorkingDirectory(dir.path());
            p.start(QStringLiteral(BROWSER_LAUNCHER), {"page.html"});
            QElapsedTimer t;
            t.start();
            while (p.state() != QProcess::NotRunning && t.elapsed() < 20000)
                QCoreApplication::processEvents(QEventLoop::AllEvents, 20);
            QCOMPARE(p.exitCode(), 0);
        }
        QTRY_COMPARE(opened.size(), 3);
        QCOMPARE(opened.at(2).first().toString(), QUrl::fromLocalFile(QFileInfo(page).canonicalFilePath()).toString());

        // A second --background start neither opens nor shows anything.
        l = launch(path, {"--background"});
        QCOMPARE(l.exit, 0);
        QCOMPARE(l.out, QByteArray());
        QCOMPARE(activated.size(), 3);

        l = launch(path, {"--close"});
        QCOMPARE(l.exit, 0);
        QTRY_COMPARE(closed.size(), 1);
        QCOMPARE(activated.size(), 3);

        // Mock runs, screenshots and TESSERA_BROWSER_KEEPALIVE=0 are always their own process.
        l = launch(path, {"https://orchard.example/b"}, {"TESSERA_MOCK=1"});
        QCOMPARE(l.out, QByteArray("https://orchard.example/b"));
        l = launch(path, {"x.example"}, {"TESSERA_BROWSER_KEEPALIVE=0"});
        QCOMPARE(l.out, QByteArray("x.example"));
        l = launch(path, {"y.example"}, {"TESSERA_APP_SHOT=/tmp/none.png"});
        QCOMPARE(l.out, QByteArray("y.example"));
        // ... and there is nothing to keep warm for them.
        l = launch(path, {"--background"}, {"TESSERA_MOCK=1"});
        QCOMPARE(l.exit, 0);
        QCOMPARE(l.out, QByteArray());
        QCOMPARE(opened.size(), 3);
        QGuiApplication::setQuitOnLastWindowClosed(true);
    }
#endif

    // ---- memory while there is no window
    void backgroundPolicy()
    {
        using B = BrowserEnv;
        const qint64 limit = 700 * 1024;
        QCOMPARE(B::backgroundStep(3000 * 1024, limit, 5, 600), B::Keep);
        QCOMPARE(B::backgroundStep(3000 * 1024, limit, 600, 600), B::DropPages);     // long unused: only the engine stays
        QCOMPARE(B::backgroundStep(3000 * 1024, limit, 99999, 0), B::Keep);          // 0 = keep the page for ever
        QCOMPARE(B::backgroundStep(600 * 1024, limit, 5, 600), B::Quit);             // memory is short: the engine goes
        QCOMPARE(B::backgroundStep(600 * 1024, limit, 9999, 600), B::Quit);
        QCOMPARE(B::backgroundStep(600 * 1024, 0, 5, 600), B::Keep);                 // no limit
        QCOMPARE(B::backgroundStep(-1, limit, 5, 600), B::Keep);                     // unreadable /proc/meminfo

        qunsetenv("TESSERA_APP_LOWMEM_KB");
        QCOMPARE(B::lowMemoryLimitKb(8000000), qint64(960000));                      // 12 %
        QCOMPARE(B::lowMemoryLimitKb(1000000), qint64(256 * 1024));                  // at least 256 MB
        QCOMPARE(B::lowMemoryLimitKb(0), qint64(0));
        qputenv("TESSERA_APP_LOWMEM_KB", "123456");                                  // the shell's variable
        QCOMPARE(B::lowMemoryLimitKb(8000000), qint64(123456));
        qputenv("TESSERA_APP_LOWMEM_KB", "0");
        QCOMPARE(B::lowMemoryLimitKb(8000000), qint64(0));
        qunsetenv("TESSERA_APP_LOWMEM_KB");
        qunsetenv("TESSERA_BROWSER_PAGE_KEEP_S");
        QCOMPARE(B::pageKeepSeconds(), qint64(600));
        qputenv("TESSERA_BROWSER_PAGE_KEEP_S", "0");
        QCOMPARE(B::pageKeepSeconds(), qint64(0));
        qunsetenv("TESSERA_BROWSER_PAGE_KEEP_S");
    }

    // ---- last page picture
    void pagePictureIsSavedAndForgotten()
    {
        qputenv("TESSERA_MOCK", "1");
        BrowserEnv env;
        QQuickWindow::setGraphicsApi(QSGRendererInterface::Software);
        QQuickView view;
        view.setColor(Qt::white);
        view.resize(200, 300);
        auto *page = new QQuickItem(view.contentItem());
        page->setPosition(QPointF(0, 40));
        page->setSize(QSizeF(200, 220));
        QSignalSpy changed(&env, &BrowserEnv::snapshotChanged);

        QVERIFY(!env.saveSnapshot(page, "https://orchard.example/a"));      // not on screen: no picture
        QCOMPARE(env.snapshotUrl(), QString());
        view.show();
        QVERIFY(QTest::qWaitForWindowExposed(&view));
        QVERIFY(env.saveSnapshot(page, "https://orchard.example/a"));
        QCOMPARE(changed.size(), 1);
        QCOMPARE(env.snapshotUrl(), QStringLiteral("https://orchard.example/a"));
        const QString file = QUrl(env.snapshotSource()).toLocalFile();
        QVERIFY(file.startsWith(env.snapshotDir()));
        const QImage img(file);
        QVERIFY(!img.isNull());
        // Only the page item, at the window's pixel density.
        QCOMPARE(img.size(), QSize(200, 220) * view.devicePixelRatio());

        // An empty address (start page, private tab) forgets the picture.
        QVERIFY(!env.saveSnapshot(page, QString()));
        QCOMPARE(env.snapshotUrl(), QString());
        QCOMPARE(env.snapshotSource(), QString());
        QVERIFY(!QFile::exists(file));
        QDir(env.snapshotDir()).removeRecursively();
    }

    void pagePictureComesBackAtTheNextStart()
    {
        // Not mock: the picture lives in the cache dir and is read when the engine starts.
        QTemporaryDir dir;
        const QByteArray cache = qgetenv("XDG_CACHE_HOME"), data = qgetenv("XDG_DATA_HOME"), config = qgetenv("XDG_CONFIG_HOME"),
                         bus = qgetenv("DBUS_SESSION_BUS_ADDRESS"), home = qgetenv("HOME");
        qunsetenv("TESSERA_MOCK");
        qputenv("TESSERA_BROWSER_KEEPALIVE", "0");
        qputenv("DBUS_SESSION_BUS_ADDRESS", "unix:path=/nonexistent/tessera-test-bus");
        qputenv("HOME", QFile::encodeName(dir.path()));
        qputenv("XDG_CACHE_HOME", QFile::encodeName(dir.filePath("cache")));
        qputenv("XDG_DATA_HOME", QFile::encodeName(dir.filePath("data")));
        qputenv("XDG_CONFIG_HOME", QFile::encodeName(dir.filePath("config")));
        {
            BrowserEnv env;
            QVERIFY(!env.mock());
            QVERIFY(!env.keepAlive());
            QCOMPARE(env.snapshotUrl(), QString());
            QVERIFY(env.snapshotDir().startsWith(dir.path()));
            QQuickView view;
            view.resize(120, 160);
            view.show();
            QVERIFY(QTest::qWaitForWindowExposed(&view));
            QVERIFY(env.saveSnapshot(view.contentItem(), "https://kiln.example/"));
        }
        {
            BrowserEnv next;
            QCOMPARE(next.snapshotUrl(), QStringLiteral("https://kiln.example/"));
            QVERIFY(QFile::exists(QUrl(next.snapshotSource()).toLocalFile()));
            next.clearSnapshot();
        }
        {
            BrowserEnv after;
            QCOMPARE(after.snapshotUrl(), QString());
        }
        qputenv("XDG_CACHE_HOME", cache);
        qputenv("XDG_DATA_HOME", data);
        qputenv("XDG_CONFIG_HOME", config);
        qputenv("DBUS_SESSION_BUS_ADDRESS", bus);
        qputenv("HOME", home);
        qunsetenv("TESSERA_BROWSER_KEEPALIVE");
        qputenv("TESSERA_MOCK", "1");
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
