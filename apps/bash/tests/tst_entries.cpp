// SPDX-License-Identifier: GPL-3.0-or-later
// The Bash entry and the hidden foot launchers, through the shell's AppModel.
//
// On the phone foot installs foot.desktop, footclient.desktop and foot-server.desktop in
// /usr/share/applications. Bash ships NoDisplay copies with the same desktop ids in
// /usr/share/tessera/xdg-override/applications, and tessera-session puts that data dir first in
// XDG_DATA_DIRS: the earlier dir wins for a desktop id, so the launcher lists Bash and no foot.
#include <QDir>
#include <QFile>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QTest>

#include "appmodel.h"
#include "desktopentry.h"

namespace {
const QString kBash = QStringLiteral("org.tessera.Bash");
const QStringList kFootIds = {QStringLiteral("foot"), QStringLiteral("footclient"), QStringLiteral("foot-server")};

bool writeFile(const QString &path, const QByteArray &data)
{
    QDir().mkpath(QFileInfo(path).path());
    QFile f(path);
    return f.open(QIODevice::WriteOnly | QIODevice::Truncate) && f.write(data) == data.size();
}
} // namespace

class TestBashEntries : public QObject
{
    Q_OBJECT
    QTemporaryDir m_tmp;
    QString m_system;   // stands in for /usr/share: foot's launchers + the Bash entry
    QString m_override; // stands in for /usr/share/tessera/xdg-override (the source dir)

    void useDataDirs(const QStringList &dataDirs)
    {
        qputenv("XDG_DATA_HOME", QFile::encodeName(m_tmp.filePath(QStringLiteral("home"))));
        qputenv("XDG_DATA_DIRS", QFile::encodeName(dataDirs.join(QLatin1Char(':'))));
        AppModel::instance()->setApplicationDirs(QStandardPaths::standardLocations(QStandardPaths::ApplicationsLocation));
    }

private Q_SLOTS:
    void initTestCase()
    {
        QVERIFY(m_tmp.isValid());
        m_system = m_tmp.filePath(QStringLiteral("system"));
        m_override = QStringLiteral(BASH_SOURCE_DIR "/xdg-override");
        // foot's own launchers as packaged upstream (visible, terminal category).
        const QByteArray foot = "[Desktop Entry]\nType=Application\nName=Foot\nExec=foot\nIcon=foot\n"
                                "Terminal=false\nCategories=System;TerminalEmulator;\n";
        QVERIFY(writeFile(m_system + QStringLiteral("/applications/foot.desktop"), foot));
        QVERIFY(writeFile(m_system + QStringLiteral("/applications/footclient.desktop"),
                          QByteArray(foot).replace("Exec=foot", "Exec=footclient").replace("Name=Foot", "Name=Foot Client")));
        QVERIFY(writeFile(m_system + QStringLiteral("/applications/foot-server.desktop"),
                          QByteArray(foot).replace("Exec=foot", "Exec=foot --server").replace("Name=Foot", "Name=Foot Server")));
        QVERIFY(QFile::copy(QStringLiteral(BASH_BUILD_DESKTOP), m_system + QStringLiteral("/applications/org.tessera.Bash.desktop")));
    }

    void cleanupTestCase()
    {
        qunsetenv("XDG_DATA_DIRS");
        qunsetenv("XDG_DATA_HOME");
    }

    // Every override is a NoDisplay entry for one of foot's desktop ids, and nothing else is there.
    void overridesHideFootOnly()
    {
        const QStringList files = QDir(m_override + QStringLiteral("/applications")).entryList({QStringLiteral("*")}, QDir::Files);
        QStringList ids;
        for (const QString &file : files) {
            QVERIFY2(file.endsWith(QLatin1String(".desktop")), qPrintable(file));
            const QString id = file.chopped(int(qstrlen(".desktop")));
            const DesktopEntry e = DesktopEntry::parse(m_override + QStringLiteral("/applications/") + file, id);
            QVERIFY2(e.valid, qPrintable(file));
            QVERIFY2(e.noDisplay, qPrintable(file + ": NoDisplay=true expected"));
            QVERIFY2(!e.hidden, qPrintable(file + ": Hidden would mark foot uninstalled for every desktop tool"));
            QVERIFY2(!e.commandLine().isEmpty(), qPrintable(file + ": keep foot's Exec for tools that still open it"));
            ids << id;
        }
        ids.sort();
        QStringList want = kFootIds;
        want.sort();
        QCOMPARE(ids, want);
    }

    // Without the override dir all three foot launchers show (the fixture is what the phone has).
    void footVisibleWithoutOverride()
    {
        useDataDirs({m_system});
        AppModel *m = AppModel::instance();
        QVERIFY(!m->mock());
        for (const QString &id : kFootIds)
            QVERIFY2(m->indexOf(id) >= 0, qPrintable(id));
        QVERIFY(m->indexOf(kBash) >= 0);
    }

    // The session's XDG_DATA_DIRS (override first): Bash only.
    void overrideFirstHidesFoot()
    {
        useDataDirs({m_override, m_system});
        AppModel *m = AppModel::instance();
        for (const QString &id : kFootIds)
            QVERIFY2(m->indexOf(id) < 0, qPrintable(id + " still listed"));
        QVERIFY(m->indexOf(kBash) >= 0);
        QCOMPARE(m->count(), 1);
        // foot's window (app_id org.tessera.Bash, set by tessera-app-bash) maps back to Bash.
        QCOMPARE(m->resolveAppId(0, kBash), kBash);
        // And search finds it by what people type.
        const QVariantList hits = m->search(QStringLiteral("terminal"));
        QVERIFY(!hits.isEmpty());
        QCOMPARE(hits.first().toMap().value(QStringLiteral("appId")).toString(), kBash);
    }

    // Order matters: the override placed after /usr/share hides nothing.
    void overrideLastHidesNothing()
    {
        useDataDirs({m_system, m_override});
        for (const QString &id : kFootIds)
            QVERIFY2(AppModel::instance()->indexOf(id) >= 0, qPrintable(id));
    }

    // The installed entry: PATH lookup, icon by name, terminal category, app_id == desktop id.
    void installedEntry()
    {
        const DesktopEntry e = DesktopEntry::parse(QStringLiteral(BASH_INSTALL_DESKTOP), kBash);
        QVERIFY(e.valid);
        QCOMPARE(e.name, QStringLiteral("Bash"));
        QCOMPARE(e.commandLine(), QStringList{QStringLiteral("tessera-app-bash")});
        QCOMPARE(e.icon, kBash);
        QCOMPARE(e.startupWmClass, kBash);
        QVERIFY(e.categories.contains(QStringLiteral("TerminalEmulator")));
        QVERIFY(!e.noDisplay);
        QVERIFY(!e.terminal);
    }
};

QTEST_MAIN(TestBashEntries)
#include "tst_entries.moc"
