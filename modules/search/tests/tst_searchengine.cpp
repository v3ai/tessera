// SPDX-License-Identifier: GPL-3.0-or-later
// Calculator (safe parser), unit conversion and the federated SearchEngine.
#include <cmath>
#include <QDateTime>
#include <QFile>
#include <QTemporaryDir>
#include <QTest>

#include "appmodel.h"
#include "calculator.h"
#include "searchengine.h"

class TestSearchEngine : public QObject
{
    Q_OBJECT

    static QVariantMap topHit(const QVariantMap &r) { return r.value(QStringLiteral("topHit")).toMap(); }
    static QVariantMap section(const QVariantMap &r, const QString &id)
    {
        for (const QVariant &v : r.value(QStringLiteral("sections")).toList())
            if (v.toMap().value(QStringLiteral("id")) == id)
                return v.toMap();
        return {};
    }

private Q_SLOTS:
    void init()
    {
        SearchEngine::instance()->resetLaunchCounts();
        AppModel::instance()->clearUsage();
    }

    // ------------------------------------------------------------ calculator
    void calcArithmetic_data()
    {
        QTest::addColumn<QString>("expr");
        QTest::addColumn<QString>("out");
        QTest::newRow("prec") << "2+3*4" << "14";
        QTest::newRow("parens") << "(2+3)*4" << "20";
        QTest::newRow("pow right assoc") << "2^3^2" << "512";
        QTest::newRow("neg") << "-3+5" << "2";
        QTest::newRow("unary chain") << "--4+1" << "5";
        QTest::newRow("percent") << "50%*3" << "1.5";
        QTest::newRow("decimal") << "0.1+0.2" << "0.3";
        QTest::newRow("float") << "10/4" << "2.5";
        QTest::newRow("sqrt") << "sqrt(144)+1" << "13";
        QTest::newRow("const") << "2*pi" << "6.283185307";
        QTest::newRow("times sign") << QString::fromUtf8("6×7") << "42";
        QTest::newRow("spaces") << "  1 + 1  " << "2";
    }
    void calcArithmetic()
    {
        QFETCH(QString, expr);
        QFETCH(QString, out);
        const auto r = Calculator::evaluate(expr);
        QVERIFY2(r.ok, qPrintable(expr));
        QCOMPARE(r.text, out);
    }
    void calcRejects_data()
    {
        QTest::addColumn<QString>("expr");
        QTest::newRow("bare number") << "42";
        QTest::newRow("empty") << "";
        QTest::newRow("word") << "safari";
        QTest::newRow("div zero") << "1/0";
        QTest::newRow("unbalanced") << "(1+2";
        QTest::newRow("trailing op") << "1+";
        QTest::newRow("unknown fn") << "system(1)";
        QTest::newRow("script") << "console.log(1)+1";
        QTest::newRow("js eval") << "eval('2+2')";
        QTest::newRow("assign") << "a=1+2";
        QTest::newRow("overflow") << "9^9^9^9";
        QTest::newRow("sqrt neg") << "sqrt(-1)";
    }
    void calcRejects()
    {
        QFETCH(QString, expr);
        QVERIFY2(!Calculator::evaluate(expr).ok, qPrintable(expr));
    }
    void calcBoundedDepth()
    {
        // Deep nesting must fail cleanly, not overflow the stack.
        const QString deep = QString(70, QLatin1Char('(')) + QStringLiteral("1") + QString(70, QLatin1Char(')'));
        QVERIFY(!Calculator::evaluate(deep).ok);
        const QString longChain = QStringLiteral("1") + QStringLiteral("+1").repeated(400);
        QVERIFY(!Calculator::evaluate(longChain).ok); // over the length cap
        const QString minuses = QString(100, QLatin1Char('-')) + QStringLiteral("1");
        QVERIFY(!Calculator::evaluate(minuses).ok);
        const QString huge = QString(5000, QLatin1Char('(')) + QStringLiteral("1") + QString(5000, QLatin1Char(')'));
        QVERIFY(!Calculator::evaluate(huge).ok);
        // within the cap and depth it still works
        QVERIFY(Calculator::evaluate(QString(20, QLatin1Char('(')) + QStringLiteral("1+1") + QString(20, QLatin1Char(')'))).ok);
    }
    void convertUnits_data()
    {
        QTest::addColumn<QString>("expr");
        QTest::addColumn<QString>("out");
        QTest::newRow("km mi") << "5 km in mi" << "3.106855961 mi";
        QTest::newRow("no space") << "10kg to lb" << "22.04622622 lb";
        QTest::newRow("c f") << "100 c to f" << "212 f";
        QTest::newRow("f c") << "32f to c" << "0 c";
        QTest::newRow("l ml") << "2 l as ml" << "2000 ml";
    }
    void convertUnits()
    {
        QFETCH(QString, expr);
        QFETCH(QString, out);
        const auto r = Calculator::convert(expr);
        QVERIFY2(r.ok, qPrintable(expr));
        QCOMPARE(r.text, out);
    }
    void convertRejectsMixedDimensions()
    {
        QVERIFY(!Calculator::convert(QStringLiteral("5 km to kg")).ok);
        QVERIFY(!Calculator::convert(QStringLiteral("5 foo to bar")).ok);
    }

    // ------------------------------------------------------------ engine
    void emptyQueryHasNothing()
    {
        const auto r = SearchEngine::instance()->search(QString());
        QVERIFY(r.value(QStringLiteral("sections")).toList().isEmpty());
        QVERIFY(topHit(r).isEmpty());
    }
    void appPrefixIsTopHit()
    {
        const auto r = SearchEngine::instance()->search(QStringLiteral("cale"));
        QCOMPARE(topHit(r).value(QStringLiteral("appId")).toString(), QStringLiteral("org.tessera.mock.calendar"));
        // not duplicated in the Applications section
        for (const QVariant &v : section(r, QStringLiteral("apps")).value(QStringLiteral("items")).toList())
            QVERIFY(v.toMap().value(QStringLiteral("appId")) != QStringLiteral("org.tessera.mock.calendar"));
    }
    void launchCountsReorderApps()
    {
        auto *e = SearchEngine::instance();
        // "ca" matches Camera, Calculator, Calendar by prefix; launch Calendar a few times.
        auto before = e->search(QStringLiteral("ca"));
        const QString firstBefore = topHit(before).value(QStringLiteral("appId")).toString();
        QVERIFY(firstBefore != QStringLiteral("org.tessera.mock.calendar"));
        QVariantMap row;
        row[QStringLiteral("kind")] = QStringLiteral("app");
        row[QStringLiteral("appId")] = QStringLiteral("org.tessera.mock.calendar");
        for (int i = 0; i < 3; ++i)
            QVERIFY(e->activate(row));
        QCOMPARE(e->launchCount(QStringLiteral("org.tessera.mock.calendar")), 3);
        const auto after = e->search(QStringLiteral("ca"));
        QCOMPARE(topHit(after).value(QStringLiteral("appId")).toString(), QStringLiteral("org.tessera.mock.calendar"));
        // A launched app never outranks a clearly better text match for something else.
        const auto other = e->search(QStringLiteral("cam"));
        QCOMPARE(topHit(other).value(QStringLiteral("appId")).toString(), QStringLiteral("org.tessera.mock.camera"));
        AppWindowModelCleanup();
    }
    void suggestionsFavourLaunched()
    {
        auto *e = SearchEngine::instance();
        QVariantMap row;
        row[QStringLiteral("kind")] = QStringLiteral("app");
        row[QStringLiteral("appId")] = QStringLiteral("org.tessera.mock.weather");
        QVERIFY(e->activate(row));
        const auto s = e->suggestions(4);
        QCOMPARE(s.size(), 4);
        QCOMPARE(s.first().toMap().value(QStringLiteral("appId")).toString(), QStringLiteral("org.tessera.mock.weather"));
        AppWindowModelCleanup();
    }
    // ---- zero-query suggestions and section caps (overlays spec 9.4 / 9.5, SR-2)
    void suggestionScoreDecaysWithAge()
    {
        auto *e = SearchEngine::instance();
        const qint64 now = QDateTime::fromString(QStringLiteral("2026-06-10T12:00:00"), Qt::ISODate).toMSecsSinceEpoch();
        const qint64 day = 24LL * 3600 * 1000;
        const QString a = QStringLiteral("org.tessera.mock.notes");
        e->noteLaunchAt(a, now);                       // 1.0
        QCOMPARE(e->suggestionScore(a, now), 1.0);
        e->noteLaunchAt(a, now - 3 * day);             // + 0.5
        QVERIFY(qAbs(e->suggestionScore(a, now) - 1.5) < 1e-9);
        e->noteLaunchAt(a, now - 20 * day);            // older than 14 days: ignored
        QVERIFY(qAbs(e->suggestionScore(a, now) - 1.5) < 1e-9);
    }
    void suggestionScoreTimeOfDayBonus()
    {
        auto *e = SearchEngine::instance();
        const qint64 now = QDateTime::fromString(QStringLiteral("2026-06-10T08:00:00"), Qt::ISODate).toMSecsSinceEpoch();
        const qint64 day = 24LL * 3600 * 1000;
        const QString a = QStringLiteral("org.tessera.mock.weather");
        // launched around 8:00 on three earlier days
        e->noteLaunchAt(a, now - 1 * day + 20 * 60 * 1000);
        e->noteLaunchAt(a, now - 2 * day - 30 * 60 * 1000);
        e->noteLaunchAt(a, now - 4 * day);
        const double base = std::pow(0.5, (1 * day - 20 * 60 * 1000) / double(day) / 3.0)
                          + std::pow(0.5, (2 * day + 30 * 60 * 1000) / double(day) / 3.0)
                          + std::pow(0.5, 4.0 / 3.0);
        QVERIFY(qAbs(e->suggestionScore(a, now) - (base + 1)) < 1e-6);
        // two days only: no bonus
        const QString b = QStringLiteral("org.tessera.mock.maps");
        e->noteLaunchAt(b, now - 1 * day);
        e->noteLaunchAt(b, now - 2 * day);
        QVERIFY(qAbs(e->suggestionScore(b, now) - (std::pow(0.5, 1 / 3.0) + std::pow(0.5, 2 / 3.0))) < 1e-6);
    }
    void suggestionsAreEightRankedThenDock()
    {
        auto *e = SearchEngine::instance();
        const qint64 now = QDateTime::currentMSecsSinceEpoch();
        e->noteLaunchAt(QStringLiteral("org.tessera.mock.weather"), now - 3600 * 1000);
        e->noteLaunchAt(QStringLiteral("org.tessera.mock.maps"), now - 5LL * 24 * 3600 * 1000);
        const auto s = e->suggestions(8);
        QCOMPARE(s.size(), 8);
        QCOMPARE(s.at(0).toMap().value(QStringLiteral("appId")).toString(), QStringLiteral("org.tessera.mock.weather"));
        QCOMPARE(s.at(1).toMap().value(QStringLiteral("appId")).toString(), QStringLiteral("org.tessera.mock.maps"));
        // then the dock-like default order: phone first
        QCOMPARE(s.at(2).toMap().value(QStringLiteral("appId")).toString(), QStringLiteral("org.tessera.mock.phone"));
    }
    void sectionCaps()
    {
        QCOMPARE(SearchEngine::sectionLimit(QStringLiteral("apps")), 4);
        QCOMPARE(SearchEngine::sectionLimit(QStringLiteral("settings")), 3);
        QCOMPARE(SearchEngine::sectionLimit(QStringLiteral("contacts")), 3);
        QCOMPARE(SearchEngine::sectionLimit(QStringLiteral("calc")), 1);
        QCOMPARE(SearchEngine::sectionLimit(QStringLiteral("web")), 1);
        // sections carry their cap; the full item list stays for "Show More"
        const auto r = SearchEngine::instance()->search(QStringLiteral("o"));
        const auto apps = section(r, QStringLiteral("apps"));
        QCOMPARE(apps.value(QStringLiteral("limit")).toInt(), 4);
        QVERIFY(apps.value(QStringLiteral("items")).toList().size() > 4);
        QCOMPARE(section(r, QStringLiteral("web")).value(QStringLiteral("limit")).toInt(), 1);
    }
    void settingsDeepLink()
    {
        auto *e = SearchEngine::instance();
        const auto r = e->search(QStringLiteral("bluet"));
        const auto hit = topHit(r);
        QCOMPARE(hit.value(QStringLiteral("kind")).toString(), QStringLiteral("setting"));
        QCOMPARE(hit.value(QStringLiteral("uri")).toString(), QStringLiteral("tessera-settings:bluetooth"));
        QVERIFY(e->activate(hit));
        QCOMPARE(e->lastAction(), QStringLiteral("setting:tessera-settings:bluetooth"));
        // keyword match
        const auto kw = e->search(QStringLiteral("headphones"));
        QCOMPARE(section(kw, QStringLiteral("settings")).value(QStringLiteral("items")).toList().size() +
                     (topHit(kw).value(QStringLiteral("kind")) == QStringLiteral("setting") ? 1 : 0), 1);
    }
    void contactsProvider()
    {
        auto *e = SearchEngine::instance();
        QCOMPARE(e->contactsBackend(), QStringLiteral("mock"));
        e->setContacts({QVariantMap{{"name", "Zed Zimmer"}, {"number", "+49 30 1234"}}});
        auto r = e->search(QStringLiteral("zed"));
        QCOMPARE(topHit(r).value(QStringLiteral("kind")).toString(), QStringLiteral("contact"));
        QCOMPARE(topHit(r).value(QStringLiteral("subtitle")).toString(), QStringLiteral("+49 30 1234"));
        // by number
        r = e->search(QStringLiteral("30 1234"));
        QCOMPARE(section(r, QStringLiteral("contacts")).value(QStringLiteral("items")).toList().size()
                     + (topHit(r).value(QStringLiteral("kind")) == QStringLiteral("contact") ? 1 : 0), 1);
        e->setContacts({});
        r = e->search(QStringLiteral("zed"));
        QVERIFY(topHit(r).value(QStringLiteral("kind")).toString() != QStringLiteral("contact"));
    }
    void calcIsTopHitAndCopies()
    {
        auto *e = SearchEngine::instance();
        const auto r = e->search(QStringLiteral("12*12"));
        const auto hit = topHit(r);
        QCOMPARE(hit.value(QStringLiteral("kind")).toString(), QStringLiteral("calc"));
        QCOMPARE(hit.value(QStringLiteral("result")).toString(), QStringLiteral("144"));
        QVERIFY(e->activate(hit));
        QCOMPARE(e->lastAction(), QStringLiteral("calc:144"));
    }
    void webRowAlwaysLast()
    {
        auto *e = SearchEngine::instance();
        const auto r = e->search(QStringLiteral("zzqx nothing matches"));
        QVERIFY(topHit(r).isEmpty());
        const auto sections = r.value(QStringLiteral("sections")).toList();
        QCOMPARE(sections.size(), 1);
        const auto web = sections.last().toMap().value(QStringLiteral("items")).toList().first().toMap();
        QCOMPARE(web.value(QStringLiteral("kind")).toString(), QStringLiteral("web"));
        QCOMPARE(web.value(QStringLiteral("url")).toString(),
                 QStringLiteral("https://duckduckgo.com/?q=zzqx%20nothing%20matches"));
        QVERIFY(e->activate(web));
        QVERIFY(e->lastAction().startsWith(QStringLiteral("web:https://")));
    }
    void recentsAreDeduplicatedAndCapped()
    {
        auto *e = SearchEngine::instance();
        e->clearRecents();
        e->noteQuery(QStringLiteral("notes"));
        e->noteQuery(QStringLiteral("Mail"));
        e->noteQuery(QStringLiteral("NOTES"));
        QCOMPARE(e->recents(), (QStringList{QStringLiteral("NOTES"), QStringLiteral("Mail")}));
        for (int i = 0; i < 10; ++i)
            e->noteQuery(QStringLiteral("q%1").arg(i));
        QCOMPARE(e->recents().size(), 5);   // spec 9.4: up to 5
        e->clearRecents();
        QVERIFY(e->recents().isEmpty());
    }
    void settingsHiddenWithoutHandler()
    {
        auto *e = SearchEngine::instance();
        QVERIFY(!e->quickSettings(3).isEmpty());
        e->setSettingsAvailable(false);
        QVERIFY(e->quickSettings(3).isEmpty());
        QVERIFY(topHit(e->search(QStringLiteral("bluetooth"))).value(QStringLiteral("kind")).toString() != QStringLiteral("setting"));
        e->setSettingsAvailable(true);
        QCOMPARE(topHit(e->search(QStringLiteral("bluetooth"))).value(QStringLiteral("kind")).toString(),
                 QStringLiteral("setting"));
    }
    void activateUnknownKindFails()
    {
        QVERIFY(!SearchEngine::instance()->activate({{"kind", "bogus"}}));
        QVERIFY(!SearchEngine::instance()->activate({{"kind", "app"}}));
    }
    // Web and tel links start the scheme handler as a Wayland client of ours, not
    // with the compositor's own environment (eglfs, 2.75 scale, in-process OSK).
    void externalOpenUsesChildEnvironment()
    {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const QString out = dir.filePath(QStringLiteral("seen"));
        const QString fake = dir.filePath(QStringLiteral("xdg-open"));
        {
            QFile f(fake);
            QVERIFY(f.open(QIODevice::WriteOnly));
            f.write(QStringLiteral("#!/bin/sh\n{ echo \"ARG=$1\"; env; } > \"%1.tmp\" && mv \"%1.tmp\" \"%1\"\n")
                        .arg(out).toUtf8());
            f.close();
            QVERIFY(f.setPermissions(f.permissions() | QFileDevice::ExeOwner));
        }
        const QList<QByteArray> keys = {"TESSERA_XDG_OPEN", "QT_QPA_PLATFORM", "QT_SCALE_FACTOR",
                                        "QT_IM_MODULE", "QT_QPA_EGLFS_INTEGRATION"};
        QHash<QByteArray, QByteArray> saved;
        for (const QByteArray &k : keys)
            if (qEnvironmentVariableIsSet(k.constData()))
                saved.insert(k, qgetenv(k.constData()));
        qputenv("TESSERA_XDG_OPEN", fake.toUtf8());
        qputenv("QT_QPA_PLATFORM", "eglfs");
        qputenv("QT_SCALE_FACTOR", "2.75");
        qputenv("QT_IM_MODULE", "qtvirtualkeyboard");
        qputenv("QT_QPA_EGLFS_INTEGRATION", "eglfs_kms");

        const bool started = SearchEngine::openExternal(QUrl(QStringLiteral("https://example.org/a?b=c")));

        for (const QByteArray &k : keys) {
            if (saved.contains(k))
                qputenv(k.constData(), saved.value(k));
            else
                qunsetenv(k.constData());
        }
        QVERIFY(started);
        QTRY_VERIFY_WITH_TIMEOUT(QFile::exists(out), 5000);
        QFile f(out);
        QVERIFY(f.open(QIODevice::ReadOnly));
        const QStringList lines = QString::fromUtf8(f.readAll()).split(QLatin1Char('\n'));
        QVERIFY(lines.contains(QStringLiteral("ARG=https://example.org/a?b=c")));
        QVERIFY(lines.contains(QStringLiteral("QT_QPA_PLATFORM=wayland")));
        for (const QString &line : lines) {
            QVERIFY2(!line.startsWith(QLatin1String("QT_SCALE_FACTOR=")), qPrintable(line));
            QVERIFY2(!line.startsWith(QLatin1String("QT_IM_MODULE=")), qPrintable(line));
            QVERIFY2(!line.startsWith(QLatin1String("QT_QPA_EGLFS_INTEGRATION=")), qPrintable(line));
        }
        QVERIFY(!SearchEngine::openExternal(QUrl()));
    }

private:
    static void AppWindowModelCleanup();
};

#include "appwindowmodel.h"
void TestSearchEngine::AppWindowModelCleanup() { AppWindowModel::instance()->closeAll(); }

QTEST_MAIN(TestSearchEngine)
#include "tst_searchengine.moc"
