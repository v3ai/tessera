// SPDX-License-Identifier: GPL-3.0-or-later
#include <QFile>
#include <QImage>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

#include "appmodel.h"
#include "appwindowmodel.h"
#include "desktopentry.h"
#include "imageprovider.h"
#include "session.h"

class TestAppModel : public QObject
{
    Q_OBJECT

    QString fixture(const QString &rel) { return QFINDTESTDATA(QStringLiteral("fixtures/") + rel); }

private Q_SLOTS:
    void parsesLocalizedEntry()
    {
        const QString path = fixture(QStringLiteral("applications/org.example.Notes.desktop"));
        QVERIFY(!path.isEmpty());
        DesktopEntry e = DesktopEntry::parse(path, QStringLiteral("org.example.Notes"), QStringLiteral("de_DE"));
        QVERIFY(e.valid);
        QCOMPARE(e.name, QStringLiteral("Notizen"));
        e = DesktopEntry::parse(path, QStringLiteral("org.example.Notes"), QStringLiteral("de_CH"));
        QCOMPARE(e.name, QStringLiteral("Notize"));
        e = DesktopEntry::parse(path, QStringLiteral("org.example.Notes"), QStringLiteral("fr_FR"));
        QCOMPARE(e.name, QStringLiteral("Notes"));
        QCOMPARE(e.genericName, QStringLiteral("Note Taker"));
        QCOMPARE(e.icon, QStringLiteral("accessories-text-editor"));
        QCOMPARE(e.categories, (QStringList{QStringLiteral("Office"), QStringLiteral("Utility")}));
        QCOMPARE(e.keywords, (QStringList{QStringLiteral("memo"), QStringLiteral("text"), QStringLiteral("jot;down")}));
        QCOMPARE(e.startupWmClass, QStringLiteral("ExampleNotes"));
        // [Desktop Action] groups must not leak into the main entry
        QCOMPARE(e.commandLine(), (QStringList{QStringLiteral("example-notes"), QStringLiteral("--new-window")}));
        QVERIFY(e.shouldShow({QStringLiteral("Tessera")}));
    }

    // homescreen CORE-2: [Desktop Action x] groups named in Actions=, in that order.
    void parsesDesktopActions()
    {
        const QString path = fixture(QStringLiteral("actions/org.example.Mail.desktop"));
        QVERIFY(!path.isEmpty());
        DesktopEntry e = DesktopEntry::parse(path, QStringLiteral("org.example.Mail"), QStringLiteral("de_DE"));
        QVERIFY(e.valid);
        QCOMPARE(e.name, QStringLiteral("Example Mail"));  // action keys do not leak into the entry
        QCOMPARE(e.actions.size(), 2);                       // "missing" has no group, "unlisted" is not listed
        QCOMPARE(e.actions.at(0).id, QStringLiteral("compose"));
        QCOMPARE(e.actions.at(0).name, QStringLiteral("Neue Nachricht"));
        QCOMPARE(e.actions.at(0).icon, QStringLiteral("mail-message-new"));
        QCOMPARE(e.actions.at(1).id, QStringLiteral("inbox"));
        QCOMPARE(e.actionCommandLine(QStringLiteral("compose")),
                 (QStringList{QStringLiteral("example-mail"), QStringLiteral("--compose"), QStringLiteral("to me")}));
        QCOMPARE(e.actionCommandLine(QStringLiteral("inbox")),
                 (QStringList{QStringLiteral("example-mail"), QStringLiteral("--inbox")}));
        QVERIFY(e.actionCommandLine(QStringLiteral("unlisted")).isEmpty());
        QCOMPARE(e.commandLine(), QStringList{QStringLiteral("example-mail")});
        // A file without Actions= has none, even with action groups.
        QVERIFY(DesktopEntry::parse(fixture(QStringLiteral("applications/org.example.Notes.desktop")),
                                    QStringLiteral("n")).actions.isEmpty());
    }

    void mockAppsHaveActions()
    {
        AppModel *m = AppModel::instance();
        AppWindowModel *w = AppWindowModel::instance();
        w->closeAll();
        for (int i = 0; i < m->count(); ++i) {
            const QVariantList acts = m->get(i).value(QStringLiteral("actions")).toList();
            QVERIFY2(acts.size() >= 1 && acts.size() <= 3, qPrintable(m->get(i).value(QStringLiteral("appId")).toString()));
            for (const QVariant &a : acts) {
                QVERIFY(!a.toMap().value(QStringLiteral("name")).toString().isEmpty());
                QVERIFY(!a.toMap().value(QStringLiteral("icon")).toString().isEmpty());
            }
        }
        const QVariantList mail = m->actions(QStringLiteral("org.tessera.mock.mail"));
        QCOMPARE(mail.first().toMap().value(QStringLiteral("name")).toString(), QStringLiteral("New Message"));
        QSignalSpy action(m, &AppModel::actionLaunched);
        QSignalSpy failed(m, &AppModel::launchFailed);
        QVERIFY(m->launchAction(QStringLiteral("org.tessera.mock.camera"), QStringLiteral("selfie")));
        QCOMPARE(action.count(), 1);
        QCOMPARE(action.first().at(1).toString(), QStringLiteral("selfie"));
        QCOMPARE(w->activeAppId(), QStringLiteral("org.tessera.mock.camera"));
        QVERIFY(!m->launchAction(QStringLiteral("org.tessera.mock.camera"), QStringLiteral("nope")));
        QVERIFY(!m->launchAction(QStringLiteral("does.not.exist"), QStringLiteral("selfie")));
        QCOMPARE(failed.count(), 2);
        QCOMPARE(action.count(), 1);
        w->closeAll();
    }

    void execQuoting()
    {
        const DesktopEntry e = DesktopEntry::parse(fixture(QStringLiteral("applications/sub/calc.desktop")), QStringLiteral("sub-calc"));
        QCOMPARE(e.commandLine(), (QStringList{QStringLiteral("/opt/my apps/abacus"), QStringLiteral("--mode"), QStringLiteral("a b")}));
    }

    void filtering()
    {
        const DesktopEntry hidden = DesktopEntry::parse(fixture(QStringLiteral("applications/hidden.desktop")), QStringLiteral("hidden"));
        QVERIFY(!hidden.shouldShow({QStringLiteral("Tessera")}));
        const DesktopEntry other = DesktopEntry::parse(fixture(QStringLiteral("applications/other-desktop-only.desktop")), QStringLiteral("o"));
        QVERIFY(!other.shouldShow({QStringLiteral("Tessera")}));
        QVERIFY(other.shouldShow({QStringLiteral("SomeOtherDesktop")}));
    }

    void mockListInMockMode()
    {
        QVERIFY(Session::instance()->mock());
        AppModel *m = AppModel::instance();
        QVERIFY(m->mock());
        QVERIFY(m->count() >= 20);
        const QVariantMap phone = m->app(QStringLiteral("org.tessera.mock.phone"));
        QCOMPARE(phone.value(QStringLiteral("name")).toString(), QStringLiteral("Phone"));
        QVERIFY(phone.value(QStringLiteral("iconSource")).toString().startsWith(QLatin1String("image://tessera/appicon/")));
    }

    void mockLaunchOpensWindow()
    {
        AppModel *m = AppModel::instance();
        AppWindowModel *w = AppWindowModel::instance();
        w->closeAll();
        QSignalSpy launched(m, &AppModel::launched);
        QVERIFY(m->launch(QStringLiteral("org.tessera.mock.notes")));
        QCOMPARE(launched.count(), 1);
        QCOMPARE(w->count(), 1);
        QCOMPARE(w->activeAppId(), QStringLiteral("org.tessera.mock.notes"));
        // launching again re-activates instead of opening a second window
        w->minimizeAll();
        QVERIFY(m->launch(QStringLiteral("org.tessera.mock.notes")));
        QCOMPARE(w->count(), 1);
        QCOMPARE(w->activeAppId(), QStringLiteral("org.tessera.mock.notes"));
        QVERIFY(!m->launch(QStringLiteral("does.not.exist")));
        w->closeAll();
    }

    void scansDirectoriesWithPrecedence()
    {
        AppModel *m = AppModel::instance();
        QSignalSpy reset(m, &QAbstractItemModel::modelReset);
        m->setApplicationDirs({fixture(QStringLiteral("applications")), fixture(QStringLiteral("applications2"))});
        QCOMPARE(reset.count(), 1);
        QVERIFY(!m->mock());
        QStringList ids;
        for (int i = 0; i < m->count(); ++i)
            ids << m->get(i).value(QStringLiteral("appId")).toString();
        // hidden + other-desktop filtered; subdir id uses '-'; first dir wins for duplicates; sorted by name
        QCOMPARE(ids, (QStringList{QStringLiteral("sub-calc"), QStringLiteral("org.example.Notes"), QStringLiteral("zeta")}));
        QCOMPARE(m->get(1).value(QStringLiteral("desktopFile")).toString(), fixture(QStringLiteral("applications/org.example.Notes.desktop")));

        const QVariantList hits = m->search(QStringLiteral("web"));
        QCOMPARE(hits.size(), 1);
        QCOMPARE(hits.first().toMap().value(QStringLiteral("appId")).toString(), QStringLiteral("zeta"));
        QCOMPARE(m->search(QStringLiteral("ab")).first().toMap().value(QStringLiteral("appId")).toString(), QStringLiteral("sub-calc"));

        QCOMPARE(m->resolveAppId(0, QStringLiteral("ExampleNotes")), QStringLiteral("org.example.Notes"));
        QCOMPARE(m->resolveAppId(0, QStringLiteral("Notes")), QStringLiteral("org.example.Notes"));
        QCOMPARE(m->resolveAppId(0, QStringLiteral("unknown.app")), QStringLiteral("unknown.app"));
    }

    void childEnvironmentPointsAtOurSocket()
    {
        Session::instance()->setSocketName(QStringLiteral("tessera-test-7"));
        qputenv("QT_SCALE_FACTOR", "2.75");
        const QStringList env = AppModel::childEnvironment();
        QVERIFY(env.contains(QStringLiteral("WAYLAND_DISPLAY=tessera-test-7")));
        QVERIFY(env.contains(QStringLiteral("QT_QPA_PLATFORM=wayland")));
        QVERIFY(env.contains(QStringLiteral("TESSERA_SHELL_CALL_UI=1")));
        for (const QString &kv : env)
            QVERIFY2(!kv.startsWith(QLatin1String("QT_SCALE_FACTOR=")), "compositor scale must not leak into apps");
        qunsetenv("QT_SCALE_FACTOR");
    }

    // Packaging request: nothing of the compositor's eglfs session reaches apps.
    void childEnvironmentDropsCompositorVariables()
    {
        qputenv("QT_QPA_EGLFS_KMS_ATOMIC", "1");
        qputenv("QT_QPA_EGLFS_INTEGRATION", "eglfs_kms");
        qputenv("TESSERA_SESSION", "1");
        qputenv("TESSERA_SOCKET", "wayland-9");
        const QStringList env = AppModel::childEnvironment();
        for (const QString &kv : env) {
            QVERIFY2(!kv.startsWith(QLatin1String("QT_QPA_EGLFS_")), qPrintable(kv));
            QVERIFY2(!kv.startsWith(QLatin1String("TESSERA_SESSION=")), qPrintable(kv));
            QVERIFY2(!kv.startsWith(QLatin1String("TESSERA_SOCKET=")), qPrintable(kv));
        }
        for (const char *k : {"QT_QPA_EGLFS_KMS_ATOMIC", "QT_QPA_EGLFS_INTEGRATION", "TESSERA_SESSION", "TESSERA_SOCKET"})
            qunsetenv(k);
    }

    // Shell and packaging requests: DISPLAY only for the session's own X display.
    void childEnvironmentDisplay()
    {
        QTemporaryDir runtime;
        QVERIFY(runtime.isValid());
        const QByteArray oldRuntime = qgetenv("XDG_RUNTIME_DIR");
        qputenv("XDG_RUNTIME_DIR", QFile::encodeName(runtime.path()));
        qputenv("DISPLAY", ":42"); // the host's (nested run): never handed on
        auto display = [] {
            const QStringList env = AppModel::childEnvironment();
            for (const QString &kv : env)
                if (kv.startsWith(QLatin1String("DISPLAY=")))
                    return kv.mid(8);
            return QString();
        };
        QCOMPARE(display(), QString());
        QFile f(runtime.path() + QStringLiteral("/tessera-xwayland-display"));
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write(":3\n");
        f.close();
        QCOMPARE(display(), QStringLiteral(":3"));
        qputenv("TESSERA_X11_DISPLAY", ":1"); // the shell's own satellite wins
        QCOMPARE(display(), QStringLiteral(":1"));
        qunsetenv("TESSERA_X11_DISPLAY");
        qunsetenv("DISPLAY");
        qputenv("XDG_RUNTIME_DIR", oldRuntime);
    }

    void appIconRendering()
    {
        // Generated (mock) tile: opaque centre, transparent corner (continuous-corner mask).
        const QImage img = TesseraImageProvider::renderAppIcon(QString(), QColor(QStringLiteral("#34C26A")),
                                                               QStringLiteral("call-start-symbolic"), QStringLiteral("Phone"), 120);
        QCOMPARE(img.size(), QSize(120, 120));
        QCOMPARE(qAlpha(img.pixel(1, 1)), 0);
        QCOMPARE(qAlpha(img.pixel(60, 8)), 255);
        // Unknown icon: letter tile, still a valid image.
        const QImage letter = TesseraImageProvider::renderAppIcon(QStringLiteral("no-such-icon-xyz"), QColor(), QString(),
                                                                  QStringLiteral("Zeta"), 64);
        QCOMPARE(qAlpha(letter.pixel(32, 32)), 255);
        // URL round trip through the provider.
        const QString url = TesseraImageProvider::appIconUrl(QStringLiteral("a.b"), QString(), QStringLiteral("#112233"),
                                                             QString(), QStringLiteral("Text Editor"));
        TesseraImageProvider provider;
        QSize size;
        const QImage viaProvider = provider.requestImage(url.mid(int(qstrlen("image://tessera/"))), &size, QSize(48, 48));
        QCOMPARE(size, QSize(48, 48));
        const QColor c(viaProvider.pixel(24, 4)); // tint #112233: dark and blue-ish
        QVERIFY2(c.lightness() < 90 && c.blue() > c.red(), qPrintable(c.name()));
    }
};

QTEST_MAIN(TestAppModel)
#include "tst_appmodel.moc"
