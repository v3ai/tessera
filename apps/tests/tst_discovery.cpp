// SPDX-License-Identifier: GPL-3.0-or-later
// Every app built from apps/<name> leaves a .desktop file in build/share/applications; the
// shell's AppModel must list the visible ones, with a launchable Exec, an icon and categories.
#include <QDir>
#include <QFileInfo>
#include <QTest>

#include "appmodel.h"
#include "desktopentry.h"

class TestAppDiscovery : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void appModelListsBuiltApps()
    {
        const QString dir = QStringLiteral(TESSERA_APPS_DESKTOP_DIR);
        const QStringList files = QDir(dir).entryList({QStringLiteral("*.desktop")}, QDir::Files);
        QVERIFY2(!files.isEmpty(), qPrintable(dir));

        AppModel *m = AppModel::instance();
        m->setApplicationDirs({dir});
        QVERIFY(!m->mock());

        int visible = 0;
        for (const QString &file : files) {
            const QString id = file.chopped(int(qstrlen(".desktop")));
            const DesktopEntry e = DesktopEntry::parse(dir + QLatin1Char('/') + file, id);
            QVERIFY2(e.valid, qPrintable(file));
            QVERIFY2(!e.categories.isEmpty(), qPrintable(file + ": Categories missing"));
            QCOMPARE(e.startupWmClass, id); // the Wayland app_id the app sets
            const QStringList argv = e.commandLine();
            QVERIFY2(!argv.isEmpty() && QFileInfo(argv.first()).isExecutable(), qPrintable(file + ": Exec not executable"));
            QVERIFY2(QFileInfo(e.icon).isFile() && e.icon.endsWith(QLatin1String(".svg")), qPrintable(file + ": icon"));
            if (e.noDisplay) {
                QVERIFY2(m->indexOf(id) < 0, qPrintable(id + " must be hidden"));
                continue;
            }
            ++visible;
            QVERIFY2(m->indexOf(id) >= 0, qPrintable(id + " is not in AppModel"));
            QCOMPARE(m->resolveAppId(0, id), id); // client app_id maps back to the entry
        }
        QCOMPARE(m->count(), visible);
        if (files.contains(QStringLiteral("org.tessera.KitGallery.desktop")))
            QVERIFY(m->indexOf(QStringLiteral("org.tessera.KitGallery")) >= 0);
    }
};

QTEST_MAIN(TestAppDiscovery)
#include "tst_discovery.moc"
