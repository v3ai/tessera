// SPDX-License-Identifier: GPL-3.0-or-later
// tessera-appimage: header inspection, desktop entry rewriting, and the command line end to end
// (install, list, run, reinstall, remove) on AppImages made here: a 64-byte ELF header with the
// AppImage magic followed by a squashfs from mksquashfs.
#include "appimagestore.h"

#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QTest>

namespace {

bool write(const QString &path, const QByteArray &content, bool exec = false)
{
    QDir().mkpath(QFileInfo(path).absolutePath());
    QFile f(path);
    if (!f.open(QIODevice::WriteOnly) || f.write(content) != content.size())
        return false;
    f.close();
    if (exec)
        f.setPermissions(f.permissions() | QFile::ExeOwner | QFile::ExeGroup | QFile::ExeOther);
    return true;
}

QByteArray read(const QString &path)
{
    QFile f(path);
    return f.open(QIODevice::ReadOnly) ? f.readAll() : QByteArray();
}

// An ELF64 little-endian header for `machine` with the AppImage type-2 magic; its section
// header table is empty and placed at 64, so the payload starts at byte 64.
QByteArray elfHeader(quint16 machine, char type = 2)
{
    QByteArray h(64, '\0');
    h[0] = 0x7f; h[1] = 'E'; h[2] = 'L'; h[3] = 'F';
    h[4] = 2;    // 64-bit
    h[5] = 1;    // little endian
    h[6] = 1;    // version
    h[8] = 'A'; h[9] = 'I'; h[10] = type;
    h[16] = 2;   // ET_EXEC
    h[18] = char(machine & 0xff); h[19] = char(machine >> 8);
    h[0x28] = 64; // e_shoff
    h[0x3a] = 64; // e_shentsize
    return h;
}

struct Spec {
    QString desktopName = QStringLiteral("org.example.Tune.desktop");
    QByteArray desktop = "[Desktop Entry]\nType=Application\nName=Tune\nName[de]=Melodie\nComment=Plays music\n"
                         "Exec=tune %u\nTryExec=tune\nIcon=org.example.Tune\nCategories=Audio;\n"
                         "X-AppImage-Version=1.2.3\nActions=Shuffle;\n\n"
                         "[Desktop Action Shuffle]\nName=Shuffle All\nExec=tune --shuffle\n";
    QByteArray appRun = "#!/bin/sh\n";
    bool readOnlyDirs = false;
};

} // namespace

class TestAppImage : public QObject
{
    Q_OBJECT

    QTemporaryDir m_tmp;
    QString m_home;
    int m_n = 0;

    // Makes an AppImage for `machine` (183 = aarch64, 62 = x86_64) from `spec`.
    QString makeAppImage(const Spec &spec, quint16 machine = 183)
    {
        const QString dir = m_tmp.filePath(QStringLiteral("src%1").arg(++m_n));
        const QString appDir = dir + QStringLiteral("/AppDir");
        if (!write(appDir + QStringLiteral("/AppRun"), spec.appRun, true)
            || !write(appDir + QLatin1Char('/') + spec.desktopName, spec.desktop)
            || !write(appDir + QStringLiteral("/usr/share/icons/hicolor/64x64/apps/org.example.Tune.png"), "small")
            || !write(appDir + QStringLiteral("/usr/share/icons/hicolor/256x256/apps/org.example.Tune.png"), "large")
            || !write(appDir + QStringLiteral("/usr/bin/tune"), "#!/bin/sh\n", true))
            return QString();
        QFile::link(QStringLiteral("usr/share/icons/hicolor/256x256/apps/org.example.Tune.png"),
                    appDir + QStringLiteral("/.DirIcon"));
        if (spec.readOnlyDirs)
            QFile::setPermissions(appDir + QStringLiteral("/usr/bin"), QFile::ReadOwner | QFile::ExeOwner);
        const QString sqfs = dir + QStringLiteral("/fs.sqfs");
        QProcess mk;
        mk.setProcessChannelMode(QProcess::MergedChannels);
        mk.start(QStringLiteral("mksquashfs"), {appDir, sqfs, QStringLiteral("-noappend"), QStringLiteral("-quiet"),
                                                QStringLiteral("-all-root"), QStringLiteral("-no-progress")});
        if (!mk.waitForFinished(60000) || mk.exitCode() != 0) {
            qWarning() << mk.readAll();
            return QString();
        }
        if (spec.readOnlyDirs)
            QFile::setPermissions(appDir + QStringLiteral("/usr/bin"), QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
        const QString image = dir + QStringLiteral("/Tune-") + QString::number(machine) + QStringLiteral(".AppImage");
        if (!write(image, elfHeader(machine) + read(sqfs), true))
            return QString();
        return image;
    }

    struct Run {
        int code = -1;
        QByteArray out;
        QByteArray err;
    };
    Run tool(const QStringList &args, const QStringList &env = {})
    {
        QProcess p;
        QProcessEnvironment e = QProcessEnvironment::systemEnvironment();
        e.insert(QStringLiteral("XDG_DATA_HOME"), m_home);
        e.insert(QStringLiteral("TESSERA_APPIMAGE_HOST_ARCH"), QStringLiteral("aarch64"));
        e.insert(QStringLiteral("TESSERA_APPIMAGE_RUNTIME"), m_tmp.filePath(QStringLiteral("no-runtime")));
        e.insert(QStringLiteral("TESSERA_APPIMAGE_TOOL_PATH"), QStringLiteral("/usr/bin/tessera-appimage"));
        e.insert(QStringLiteral("TESSERA_APPIMAGE_SYSTEM_ROOT"), m_home + QStringLiteral("/../system-") + QFileInfo(m_home).fileName()
                                                                    + QStringLiteral("/usr/lib/tessera/appimages"));
        for (const QString &kv : env)
            e.insert(kv.section(QLatin1Char('='), 0, 0), kv.section(QLatin1Char('='), 1));
        p.setProcessEnvironment(e);
        p.start(QStringLiteral(TESSERA_APPIMAGE_TOOL), args);
        Run r;
        if (!p.waitForFinished(60000))
            return r;
        r.code = p.exitCode();
        r.out = p.readAllStandardOutput();
        r.err = p.readAllStandardError();
        return r;
    }

private Q_SLOTS:
    void initTestCase()
    {
        QVERIFY(m_tmp.isValid());
        if (QStandardPaths::findExecutable(QStringLiteral("mksquashfs")).isEmpty()
            || QStandardPaths::findExecutable(QStringLiteral("unsquashfs")).isEmpty())
            QSKIP("squashfs-tools (mksquashfs, unsquashfs) are not installed");
    }

    void init()
    {
        m_home = m_tmp.filePath(QStringLiteral("home%1").arg(++m_n));
        QDir().mkpath(m_home);
    }

    void inspectsTheHeader()
    {
        const QString arm = makeAppImage({}, 183);
        const QString pc = makeAppImage({}, 62);
        QVERIFY(!arm.isEmpty() && !pc.isEmpty());
        AppImageStore::Inspection in = AppImageStore::inspect(arm);
        QCOMPARE(in.error, AppImageStore::Ok);
        QCOMPARE(in.arch, QStringLiteral("aarch64"));
        QCOMPARE(in.type, 2);
        QCOMPARE(in.offset, qint64(64));
        QCOMPARE(AppImageStore::inspect(pc).arch, QStringLiteral("x86_64"));

        const QString text = m_tmp.filePath(QStringLiteral("notes.txt"));
        QVERIFY(write(text, QByteArray(200, 'x')));
        QCOMPARE(AppImageStore::inspect(text).error, AppImageStore::NotAppImage);
        const QString type1 = m_tmp.filePath(QStringLiteral("old.AppImage"));
        QVERIFY(write(type1, elfHeader(183, 1) + QByteArray(64, 'x')));
        in = AppImageStore::inspect(type1);
        QCOMPARE(in.error, AppImageStore::NotAppImage);
        QVERIFY(in.message.contains(u"type 1"));
        const QString damaged = m_tmp.filePath(QStringLiteral("damaged.AppImage"));
        QVERIFY(write(damaged, elfHeader(183) + QByteArray("nope-not-squashfs")));
        QVERIFY(AppImageStore::inspect(damaged).message.contains(u"damaged"));
        QCOMPARE(AppImageStore::inspect(m_tmp.filePath(QStringLiteral("missing"))).error, AppImageStore::Failed);
    }

    void rewritesTheDesktopEntry()
    {
        const QByteArray in = Spec().desktop;
        const QByteArray out = AppImageStore::rewriteDesktopEntry(in, QStringLiteral("org.example.Tune"),
                                                                  QStringLiteral("/usr/bin/tessera-appimage"),
                                                                  QStringLiteral("/data/icon.png"));
        QVERIFY2(out.contains("Exec=/usr/bin/tessera-appimage run org.example.Tune %u\n"), out.constData());
        QVERIFY(out.contains("Exec=/usr/bin/tessera-appimage run org.example.Tune --shuffle\n"));
        QVERIFY(!out.contains("TryExec"));
        QVERIFY(out.contains("Icon=/data/icon.png\n"));
        QVERIFY(out.contains("Name[de]=Melodie\n"));
        QVERIFY(out.contains("StartupWMClass=org.example.Tune\n"));
        QVERIFY(out.contains("X-Tessera-AppImage=org.example.Tune\n"));
        // The two keys we add belong to [Desktop Entry], before the action group.
        QVERIFY(out.indexOf("X-Tessera-AppImage") < out.indexOf("[Desktop Action Shuffle]"));
        QCOMPARE(AppImageStore::desktopValue(out, QStringLiteral("Name")), QStringLiteral("Tune"));
        // A quoted program with spaces, a tool path with spaces, an existing WM class.
        const QByteArray quoted = AppImageStore::rewriteDesktopEntry(
            "[Desktop Entry]\nExec=\"/opt/My App/run\" --x\nStartupWMClass=tune-main\n", QStringLiteral("tune"),
            QStringLiteral("/home/me/my tools/tessera-appimage"), QString());
        QVERIFY2(quoted.contains("Exec=\"/home/me/my tools/tessera-appimage\" run tune --x\n"), quoted.constData());
        QCOMPARE(quoted.count("StartupWMClass="), 1);

        QCOMPARE(AppImageStore::sanitizeId(QStringLiteral("../evil/../id")), QStringLiteral("evil.id"));
        QCOMPARE(AppImageStore::sanitizeId(QStringLiteral("My Cool App")), QStringLiteral("My-Cool-App"));
        QCOMPARE(AppImageStore::sanitizeId(QStringLiteral(".hidden")), QStringLiteral("hidden"));
    }

    void installsListsRunsAndRemoves()
    {
        Spec spec;
        const QString log = m_tmp.filePath(QStringLiteral("apprun.log"));
        spec.appRun = "#!/bin/sh\necho \"args=$*\" > '" + log.toUtf8() + "'\necho \"appdir=$APPDIR\" >> '"
                      + log.toUtf8() + "'\necho \"appimage=${APPIMAGE:-unset}\" >> '" + log.toUtf8() + "'\n";
        spec.readOnlyDirs = true;
        const QString image = makeAppImage(spec);
        QVERIFY(!image.isEmpty());

        Run r = tool({QStringLiteral("install"), image, QStringLiteral("--json")});
        QVERIFY2(r.code == 0, r.err.constData());
        const QJsonObject m = QJsonDocument::fromJson(r.out).object();
        QCOMPARE(m.value(QStringLiteral("id")).toString(), QStringLiteral("org.example.Tune"));
        QCOMPARE(m.value(QStringLiteral("name")).toString(), QStringLiteral("Tune"));
        QCOMPARE(m.value(QStringLiteral("version")).toString(), QStringLiteral("1.2.3"));
        QCOMPARE(m.value(QStringLiteral("arch")).toString(), QStringLiteral("aarch64"));
        QCOMPARE(m.value(QStringLiteral("desktopId")).toString(), QStringLiteral("org.example.Tune"));

        const QString root = m_home + QStringLiteral("/tessera/appimages/org.example.Tune");
        QVERIFY(QFileInfo(root + QStringLiteral("/app/AppRun")).isExecutable());
        QCOMPARE(read(root + QStringLiteral("/icon.png")), QByteArray("large"));     // the largest theme size
        const QByteArray desktop = read(m_home + QStringLiteral("/applications/org.example.Tune.desktop"));
        QVERIFY2(desktop.contains("Exec=/usr/bin/tessera-appimage run org.example.Tune %u\n"), desktop.constData());
        QVERIFY(desktop.contains("Icon=" + root.toUtf8() + "/icon.png\n"));
        QVERIFY(desktop.contains("X-Tessera-AppImage=org.example.Tune\n"));
        QVERIFY(QDir(m_home + QStringLiteral("/tessera/appimages")).entryList({QStringLiteral(".staging-*")},
                                                                              QDir::Dirs | QDir::Hidden).isEmpty());

        r = tool({QStringLiteral("list"), QStringLiteral("--json")});
        QCOMPARE(r.code, 0);
        const QJsonArray all = QJsonDocument::fromJson(r.out).array();
        QCOMPARE(all.size(), 1);
        QCOMPARE(all.at(0).toObject().value(QStringLiteral("id")).toString(), QStringLiteral("org.example.Tune"));

        // Host mode (no runtime): AppRun itself, with APPDIR and without APPIMAGE.
        r = tool({QStringLiteral("run"), QStringLiteral("--dry-run"), QStringLiteral("org.example.Tune"), QStringLiteral("x")});
        QCOMPARE(r.code, 0);
        QCOMPARE(r.out, "host\n" + root.toUtf8() + "/app/AppRun\nx\n");
        r = tool({QStringLiteral("run"), QStringLiteral("org.example.Tune"), QStringLiteral("--play"), QStringLiteral("a b")},
                 {QStringLiteral("APPIMAGE=/somewhere/else.AppImage")});
        QVERIFY2(r.code == 0, r.err.constData());
        QCOMPARE(read(log), "args=--play a b\nappdir=" + root.toUtf8() + "/app\nappimage=unset\n");

        // Sandbox mode once a runtime is there: bwrap over the runtime's /usr and /etc.
        const QString rt = m_tmp.filePath(QStringLiteral("runtime"));
        QVERIFY(QDir().mkpath(rt + QStringLiteral("/usr/lib")) && QDir().mkpath(rt + QStringLiteral("/usr/local/share/fonts")));
        QVERIFY(write(rt + QStringLiteral("/etc/resolv.conf"), ""));
        r = tool({QStringLiteral("run"), QStringLiteral("--dry-run"), QStringLiteral("org.example.Tune")},
                 {QStringLiteral("TESSERA_APPIMAGE_RUNTIME=") + rt});
        QCOMPARE(r.code, 0);
        const QStringList c = QString::fromUtf8(r.out).trimmed().split(QLatin1Char('\n'));
        QCOMPARE(c.value(0), QStringLiteral("sandbox"));
        QCOMPARE(c.value(1), QStringLiteral("bwrap"));
        QVERIFY(c.join(QLatin1Char(' ')).contains(QStringLiteral("--ro-bind ") + rt + QStringLiteral("/usr /usr")));
        QVERIFY(c.join(QLatin1Char(' ')).contains(QStringLiteral("--ro-bind-try /etc/resolv.conf /etc/resolv.conf")));
        QVERIFY(!c.join(QLatin1Char(' ')).contains(QStringLiteral("/etc/hosts")));   // no placeholder in the runtime
        QVERIFY(c.join(QLatin1Char(' ')).contains(QStringLiteral("--ro-bind-try /usr/share/fonts /usr/local/share/fonts")));
        QVERIFY(!c.contains(QStringLiteral("--unshare-pid")));
        QCOMPARE(c.last(), root + QStringLiteral("/app/AppRun"));

        // Installing again replaces it in place.
        r = tool({QStringLiteral("install"), image});
        QVERIFY2(r.code == 0, r.err.constData());
        QCOMPARE(r.out, QByteArray("Installed Tune (org.example.Tune)\n"));
        QCOMPARE(QDir(m_home + QStringLiteral("/tessera/appimages")).entryList(QDir::Dirs | QDir::NoDotAndDotDot | QDir::Hidden),
                 QStringList{QStringLiteral("org.example.Tune")});

        // Remove: files and launcher entry go, even with read-only directories inside.
        r = tool({QStringLiteral("remove"), QStringLiteral("org.example.Tune")});
        QVERIFY2(r.code == 0, r.err.constData());
        QVERIFY(!QFileInfo::exists(root));
        QVERIFY(!QFileInfo::exists(m_home + QStringLiteral("/applications/org.example.Tune.desktop")));
        QCOMPARE(tool({QStringLiteral("remove"), QStringLiteral("org.example.Tune")}).code, int(AppImageStore::NotInstalled));
        QCOMPARE(tool({QStringLiteral("remove"), QStringLiteral("../x")}).code, int(AppImageStore::Usage));
        QCOMPARE(tool({QStringLiteral("run"), QStringLiteral("org.example.Tune")}).code, int(AppImageStore::NotInstalled));
    }

    void refusesOtherArchitecturesAndOtherFiles()
    {
        const QString pc = makeAppImage({}, 62);
        Run r = tool({QStringLiteral("install"), pc});
        QCOMPARE(r.code, int(AppImageStore::WrongArch));
        QVERIFY2(r.err.contains("built for x86-64 PCs") && r.err.contains("ARM64"), r.err.constData());
        QVERIFY(!QFileInfo::exists(m_home + QStringLiteral("/applications")));
        r = tool({QStringLiteral("info"), pc, QStringLiteral("--json")});
        QCOMPARE(r.code, int(AppImageStore::WrongArch));
        const QJsonObject info = QJsonDocument::fromJson(r.out).object();
        QVERIFY(info.value(QStringLiteral("appImage")).toBool());
        QVERIFY(!info.value(QStringLiteral("compatible")).toBool());
        QCOMPARE(info.value(QStringLiteral("arch")).toString(), QStringLiteral("x86_64"));
        QCOMPARE(tool({QStringLiteral("info"), makeAppImage({}, 183)}).code, 0);

        const QString text = m_tmp.filePath(QStringLiteral("readme.AppImage"));
        QVERIFY(write(text, "hello"));
        r = tool({QStringLiteral("install"), text});
        QCOMPARE(r.code, int(AppImageStore::NotAppImage));
        QCOMPARE(r.err, QByteArray("This file is not an AppImage.\n"));

        Spec noEntry;
        noEntry.desktopName = QStringLiteral("readme.txt");
        r = tool({QStringLiteral("install"), makeAppImage(noEntry)});
        QCOMPARE(r.code, int(AppImageStore::Failed));
        QVERIFY(r.err.contains("no launcher entry"));
        QVERIFY(QDir(m_home + QStringLiteral("/tessera/appimages")).entryList(QDir::Dirs | QDir::NoDotAndDotDot).isEmpty());
        QCOMPARE(tool({QStringLiteral("frobnicate")}).code, int(AppImageStore::Usage));
    }

    // A package preinstalls it (`install --system --destdir`): files under the destination with
    // the final paths inside them, a plain launcher entry, found by run, not removable or listed.
    void preinstallsIntoTheSystemRoot()
    {
        Spec spec;
        const QString log = m_tmp.filePath(QStringLiteral("sysrun.log"));
        spec.appRun = "#!/bin/sh\necho \"appdir=$APPDIR\" > '" + log.toUtf8() + "'\n";
        const QString image = makeAppImage(spec);
        const QString pkg = m_tmp.filePath(QStringLiteral("pkg%1").arg(m_n));
        Run r = tool({QStringLiteral("install"), QStringLiteral("--system"), QStringLiteral("--destdir"), pkg,
                      QStringLiteral("--name"), QStringLiteral("Music"), image, QStringLiteral("--json")},
                     {QStringLiteral("TESSERA_APPIMAGE_SYSTEM_ROOT=/usr/lib/tessera/appimages")});
        QVERIFY2(r.code == 0, r.err.constData());
        const QJsonObject m = QJsonDocument::fromJson(r.out).object();
        QCOMPARE(m.value(QStringLiteral("name")).toString(), QStringLiteral("Music"));
        QVERIFY(m.value(QStringLiteral("system")).toBool());
        const QString sys = QStringLiteral("/usr/lib/tessera/appimages/org.example.Tune");
        QVERIFY(QFileInfo(pkg + sys + QStringLiteral("/app/AppRun")).isExecutable());
        QCOMPARE(m.value(QStringLiteral("icon")).toString(), sys + QStringLiteral("/icon.png"));
        const QByteArray desktop = read(pkg + QStringLiteral("/usr/share/applications/org.example.Tune.desktop"));
        QVERIFY2(desktop.contains("Exec=/usr/bin/tessera-appimage run org.example.Tune %u\n"), desktop.constData());
        QVERIFY(desktop.contains("\nName=Music\n") && !desktop.contains("Name[de]") && !desktop.contains("Name=Tune\n"));
        QVERIFY(desktop.contains("Name=Shuffle All\n"));                      // actions keep their names
        QVERIFY(desktop.contains("Icon=" + sys.toUtf8() + "/icon.png\n"));
        QVERIFY(!desktop.contains("X-Tessera-AppImage"));                       // a built-in app to the shell
        QVERIFY(!QFileInfo::exists(m_home + QStringLiteral("/applications")));

        // On the phone: the package's files are at the system root.
        const QString root = pkg + QStringLiteral("/usr/lib/tessera/appimages");
        const QString env = QStringLiteral("TESSERA_APPIMAGE_SYSTEM_ROOT=") + root;
        r = tool({QStringLiteral("run"), QStringLiteral("org.example.Tune")}, {env});
        QVERIFY2(r.code == 0, r.err.constData());
        QCOMPARE(read(log), "appdir=" + root.toUtf8() + "/org.example.Tune/app\n");
        QCOMPARE(QJsonDocument::fromJson(tool({QStringLiteral("list"), QStringLiteral("--json")}, {env}).out).array().size(), 0);
        r = tool({QStringLiteral("remove"), QStringLiteral("org.example.Tune")}, {env});
        QCOMPARE(r.code, int(AppImageStore::Failed));
        QCOMPARE(r.err, QByteArray("Music came with the phone and cannot be deleted.\n"));
        QVERIFY(QFileInfo::exists(root + QStringLiteral("/org.example.Tune/app/AppRun")));

        // In the sandbox the runtime's /usr covers the system root: the AppDir is mounted elsewhere.
        const QString rt = m_tmp.filePath(QStringLiteral("sysruntime"));
        QVERIFY(QDir().mkpath(rt + QStringLiteral("/usr/lib")) && QDir().mkpath(rt + QStringLiteral("/etc")));
        r = tool({QStringLiteral("run"), QStringLiteral("--dry-run"), QStringLiteral("org.example.Tune")},
                 {env, QStringLiteral("TESSERA_APPIMAGE_RUNTIME=") + rt});
        QCOMPARE(r.code, 0);
        const QString c = QString::fromUtf8(r.out).trimmed().split(QLatin1Char('\n')).join(QLatin1Char(' '));
        QVERIFY2(c.contains(QStringLiteral("--ro-bind ") + root + QStringLiteral("/org.example.Tune/app /run/tessera-appimage/org.example.Tune")),
                 qPrintable(c));
        QVERIFY(c.endsWith(QStringLiteral(" /run/tessera-appimage/org.example.Tune/AppRun")));

        // The user's own AppImage of the same id comes first, and only that one is removable.
        r = tool({QStringLiteral("install"), image}, {env});
        QVERIFY2(r.code == 0, r.err.constData());
        r = tool({QStringLiteral("run"), QStringLiteral("--dry-run"), QStringLiteral("org.example.Tune")}, {env});
        QVERIFY(r.out.contains(m_home.toUtf8() + "/tessera/appimages/org.example.Tune/app/AppRun"));
        QCOMPARE(tool({QStringLiteral("remove"), QStringLiteral("org.example.Tune")}, {env}).code, 0);
        QVERIFY(tool({QStringLiteral("run"), QStringLiteral("--dry-run"), QStringLiteral("org.example.Tune")}, {env})
                    .out.contains(root.toUtf8()));

        // --name and --destdir only go with --system.
        QCOMPARE(tool({QStringLiteral("install"), QStringLiteral("--name"), QStringLiteral("X"), image}).code, int(AppImageStore::Usage));
    }

    void keepsClearOfOtherEntries()
    {
        // A packaged app already uses the desktop id: the AppImage gets its own.
        QVERIFY(write(m_home + QStringLiteral("/applications/org.example.Tune.desktop"),
                      "[Desktop Entry]\nType=Application\nName=Tune (packaged)\nExec=tune\n"));
        Run r = tool({QStringLiteral("install"), makeAppImage({}), QStringLiteral("--json")});
        QVERIFY2(r.code == 0, r.err.constData());
        QCOMPARE(QJsonDocument::fromJson(r.out).object().value(QStringLiteral("desktopId")).toString(),
                 QStringLiteral("appimage.org.example.Tune"));
        QVERIFY(read(m_home + QStringLiteral("/applications/appimage.org.example.Tune.desktop")).contains("X-Tessera-AppImage="));
        QVERIFY(tool({QStringLiteral("remove"), QStringLiteral("org.example.Tune")}).code == 0);
        // The packaged entry is left alone.
        QVERIFY(read(m_home + QStringLiteral("/applications/org.example.Tune.desktop")).contains("Tune (packaged)"));
        QVERIFY(!QFileInfo::exists(m_home + QStringLiteral("/applications/appimage.org.example.Tune.desktop")));
    }
};

QTEST_GUILESS_MAIN(TestAppImage)
#include "tst_appimage.moc"
