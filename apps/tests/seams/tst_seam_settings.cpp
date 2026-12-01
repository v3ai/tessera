// SPDX-License-Identifier: GPL-3.0-or-later
// Seam: search results for settings -> the Settings app on the right panel.
//
//   search row (uri tessera-settings:<panel>)
//     -> SettingsLinks (the shell) -> AppModel: the installed .desktop file that claims
//        x-scheme-handler/tessera-settings, started with its Exec line and the URL in %u
//     -> Settings: a running instance receives the link over D-Bus (second-instance hand-off)
//        and emits panelRequested(<panel>) for its RootPage to open.
//
// Run against the .desktop files the build installs (build/share/applications), the real
// tessera-app-settings executable and a private D-Bus session. No mock mode.
#include <QDBusConnection>
#include <QFile>
#include <QJSEngine>
#include <QProcess>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QtTest>

#include "appmodel.h"
#include "deeplink.h"
#include "desktopentry.h"
#include "searchengine.h"
#include "settingslinks.h"

namespace {
const QString kApps = QStringLiteral(TESSERA_APPS_DESKTOP_DIR);
const QString kSettingsId = QStringLiteral("org.tessera.Settings");
const QString kMime = QStringLiteral("x-scheme-handler/tessera-settings");
} // namespace

class TstSeamSettings : public QObject
{
    Q_OBJECT
    QProcess m_daemon;

    // Settings' own panel catalogue (qml/Catalog.js), evaluated as plain JavaScript.
    QJSEngine m_js;
    bool catalogHas(const QString &panel)
    {
        return m_js.evaluate(QStringLiteral("find(%1) !== null").arg(QStringLiteral("'") + panel + QStringLiteral("'"))).toBool();
    }

private Q_SLOTS:
    void initTestCase()
    {
        m_daemon.start(QStringLiteral("dbus-daemon"),
                       {QStringLiteral("--session"), QStringLiteral("--nofork"), QStringLiteral("--print-address=1"),
                        QStringLiteral("--address=unix:tmpdir=/tmp")});
        if (!m_daemon.waitForStarted() || !m_daemon.waitForReadyRead(5000))
            QSKIP("dbus-daemon not available");
        const QByteArray addr = m_daemon.readLine().trimmed();
        QVERIFY(addr.startsWith("unix:"));
        qputenv("DBUS_SESSION_BUS_ADDRESS", addr);

        QFile f(QStringLiteral(TESSERA_SOURCE_DIR "/apps/settings/qml/Catalog.js"));
        QVERIFY(f.open(QIODevice::ReadOnly));
        QString src = QString::fromUtf8(f.readAll());
        src.remove(QStringLiteral(".pragma library"));
        const QJSValue r = m_js.evaluate(src);
        QVERIFY2(!r.isError(), qPrintable(r.toString()));

        AppModel::instance()->setApplicationDirs({kApps});
        QVERIFY(!AppModel::instance()->mock());
    }
    void cleanupTestCase()
    {
        m_daemon.terminate();
        m_daemon.waitForFinished(3000);
    }

    // ------------------------------------------------------------ the three vocabularies agree

    void shellPanelsAllExistInSettings()
    {
        const QStringList panels = SettingsLinks::instance()->panels();
        QVERIFY(panels.size() >= 10);
        for (const QString &p : panels) {
            QVERIFY2(catalogHas(p), qPrintable("the shell links to '" + p + "', Settings has no such panel"));
            QCOMPARE(DeepLink::panelOf(SettingsLinks::instance()->url(p)), p);   // same URL grammar both ways
        }
    }

    void everySearchRowIsAPanel()
    {
        SearchEngine *search = SearchEngine::instance();
        search->refresh();
        const QVariantList rows = search->quickSettings(100);
        QVERIFY2(!rows.isEmpty(), "settings rows are hidden although Settings is installed");
        for (const QVariant &v : rows) {
            const QString uri = v.toMap().value("uri").toString();
            const QString panel = SettingsLinks::instance()->panelOf(uri);
            QVERIFY2(!panel.isEmpty(), qPrintable("not a shell panel link: " + uri));
            QVERIFY2(catalogHas(panel), qPrintable("Settings cannot open " + uri));
        }
    }

    void searchingFindsSettingsRowsForTypedWords()
    {
        SearchEngine *search = SearchEngine::instance();
        const QVariantMap r = search->search(QStringLiteral("bluetooth"));
        bool found = r.value("topHit").toMap().value("uri").toString() == QLatin1String("tessera-settings:bluetooth");
        for (const QVariant &sec : r.value("sections").toList())
            for (const QVariant &row : sec.toMap().value("items").toList())
                found = found || row.toMap().value("uri").toString() == QLatin1String("tessera-settings:bluetooth");
        QVERIFY(found);
    }

    // ------------------------------------------------------------ the installed .desktop file

    void settingsClaimsTheSchemeAndTakesTheUrl()
    {
        AppModel *apps = AppModel::instance();
        QCOMPARE(apps->handlerFor(kMime), kSettingsId);
        const DesktopEntry e = DesktopEntry::parse(kApps + QLatin1Char('/') + kSettingsId + QStringLiteral(".desktop"), kSettingsId);
        QVERIFY(e.valid);
        QVERIFY(e.mimeTypes.contains(kMime));
        const QStringList argv = e.commandLine({QStringLiteral("tessera-settings:wifi")});
        QVERIFY2(argv.size() == 2 && argv.last() == QLatin1String("tessera-settings:wifi"), qPrintable(argv.join(' ')));
        QVERIFY(QFileInfo(argv.first()).isExecutable());
        // Without a URL (launched from the home screen) the %u simply disappears.
        QCOMPARE(e.commandLine().size(), 1);
        // The installed copy (what a package ships) claims it as well.
        QVERIFY(QFile::exists(QStringLiteral(TESSERA_BIN_DIR "/tessera-app-settings")));
    }

    // ------------------------------------------------------------ search tap -> Settings panel

    void tapOnASearchRowReachesTheRunningSettingsApp()
    {
        // The shell starts apps with QT_QPA_PLATFORM=wayland; there is no compositor here, so the
        // test installs a copy of the .desktop file whose Exec only adds `env QT_QPA_PLATFORM=offscreen`.
        QTemporaryDir apps;
        QVERIFY(apps.isValid());
        QFile in(kApps + QLatin1Char('/') + kSettingsId + QStringLiteral(".desktop"));
        QVERIFY(in.open(QIODevice::ReadOnly));
        QByteArray text = in.readAll();
        QVERIFY(text.contains("\nExec="));
        text.replace("\nExec=", "\nExec=env QT_QPA_PLATFORM=offscreen ");
        QFile out(apps.path() + QLatin1Char('/') + kSettingsId + QStringLiteral(".desktop"));
        QVERIFY(out.open(QIODevice::WriteOnly));
        out.write(text);
        out.close();
        AppModel::instance()->setApplicationDirs({apps.path()});
        QCOMPARE(AppModel::instance()->handlerFor(kMime), kSettingsId);

        // This process plays the running Settings app: it owns org.tessera.Settings.
        DeepLink running;
        QSignalSpy panels(&running, &DeepLink::panelRequested);

        // The search row, activated like the overlay does. The shell starts a *second* Settings
        // process with the URL (Exec ... %u); it hands the link to the first one over the bus and exits.
        SearchEngine *search = SearchEngine::instance();
        search->refresh();
        QVariantMap row;
        for (const QVariant &v : search->quickSettings(100))
            if (v.toMap().value("id").toString() == QLatin1String("display"))
                row = v.toMap();
        QVERIFY(!row.isEmpty());
        QVERIFY(search->activate(row));
        QCOMPARE(search->property("lastAction").toString(), QStringLiteral("setting:tessera-settings:display"));
        QTRY_COMPARE_WITH_TIMEOUT(panels.size(), 1, 20000);
        QCOMPARE(panels.first().first().toString(), QStringLiteral("display"));
        AppModel::instance()->setApplicationDirs({kApps});
    }

    void secondInstanceForwardsEveryLinkForm()
    {
        DeepLink running;
        QSignalSpy panels(&running, &DeepLink::panelRequested);
        const QStringList links = {QStringLiteral("tessera-settings://wifi"), QStringLiteral("tessera-settings:bluetooth"),
                                   QStringLiteral("tessera-settings://about/extra?x=1")};
        const QStringList want = {QStringLiteral("wifi"), QStringLiteral("bluetooth"), QStringLiteral("about")};
        QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
        env.insert(QStringLiteral("QT_QPA_PLATFORM"), QStringLiteral("offscreen"));
        for (int i = 0; i < links.size(); ++i) {
            QProcess second;
            second.setProcessEnvironment(env);
            QSignalSpy finished(&second, &QProcess::finished);
            second.start(QStringLiteral(TESSERA_BIN_DIR "/tessera-app-settings"), {links.at(i)});
            // The event loop must keep running: the "running instance" is this process.
            QTRY_COMPARE_WITH_TIMEOUT(finished.size(), 1, 20000);   // it exits by itself, no second window
            QCOMPARE(second.exitStatus(), QProcess::NormalExit);
            QCOMPARE(second.exitCode(), 0);
            QTRY_COMPARE_WITH_TIMEOUT(panels.size(), i + 1, 5000);
            QCOMPARE(panels.last().first().toString(), want.at(i));
        }
    }
};

QTEST_MAIN(TstSeamSettings)
#include "tst_seam_settings.moc"
