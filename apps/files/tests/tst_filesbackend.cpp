// Unit tests for the file operations, the folder model and the backend bookkeeping. Everything
// runs on a temp dir; the freedesktop trash is redirected into it through XDG_DATA_HOME.
#include <QDir>
#include <QFile>
#include <QImage>
#include <QSignalSpy>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QtTest>

#include "fileops.h"
#include "filesbackend.h"
#include "foldermodel.h"
#include "kitcollation.h"

using namespace filesapp;

static void put(const QString &path, const QByteArray &data = "x")
{
    QDir().mkpath(QFileInfo(path).absolutePath());
    QFile f(path);
    QVERIFY2(f.open(QIODevice::WriteOnly), qPrintable(path));
    f.write(data);
}

class TstFilesBackend : public QObject
{
    Q_OBJECT
private slots:
    void kinds()
    {
        QCOMPARE(kindOf("/a/b.PNG", false), QString("image"));
        QCOMPARE(kindOf("/a/b.pdf", false), QString("pdf"));
        QCOMPARE(kindOf("/a/b.md", false), QString("text"));
        QCOMPARE(kindOf("/a/b.tar.gz", false), QString("archive"));
        QCOMPARE(kindOf("/a/b.unknown", false), QString("other"));
        QCOMPARE(kindOf("/a/b.png", true), QString("folder"));
    }

    void names()
    {
        QString why;
        QVERIFY(!validName("", &why));
        QVERIFY(!why.isEmpty());
        QVERIFY(!validName("a/b"));
        QVERIFY(!validName(".."));
        QVERIFY(validName("report v2.txt"));
        QTemporaryDir d;
        QVERIFY(d.isValid());
        put(d.filePath("report.txt"));
        QCOMPARE(uniqueName(d.path(), "report.txt"), QString("report copy.txt"));
        put(d.filePath("report copy.txt"));
        QCOMPARE(uniqueName(d.path(), "report.txt"), QString("report copy 2.txt"));
        QCOMPARE(uniqueName(d.path(), "fresh.txt", ""), QString("fresh.txt"));
        put(d.filePath("a.tar.gz"));
        QCOMPARE(uniqueName(d.path(), "a.tar.gz"), QString("a copy.tar.gz"));
        put(d.filePath(".bashrc"));
        QCOMPARE(uniqueName(d.path(), ".bashrc"), QString(".bashrc copy"));
    }

    void makeFolderAndRename()
    {
        QTemporaryDir d;
        QVERIFY(makeFolder(d.path(), "Docs").ok);
        QVERIFY(QFileInfo(d.filePath("Docs")).isDir());
        const OpResult dup = makeFolder(d.path(), "Docs");
        QVERIFY(!dup.ok);
        QVERIFY(dup.error.contains("already exists"));
        QVERIFY(!makeFolder(d.path(), "bad/name").ok);
        put(d.filePath("Docs/a.txt"));
        const OpResult r = rename(d.filePath("Docs"), "Papers");
        QVERIFY(r.ok);
        QCOMPARE(r.path, d.filePath("Papers"));
        QVERIFY(QFileInfo::exists(d.filePath("Papers/a.txt")));
        QVERIFY(!QFileInfo::exists(d.filePath("Docs")));
        put(d.filePath("x.txt"));
        QVERIFY(!rename(d.filePath("x.txt"), "Papers").ok);               // target exists
        QVERIFY(rename(d.filePath("x.txt"), "x.txt").ok);                 // no-op
        QVERIFY(!rename(d.filePath("missing"), "y").ok);
    }

    void duplicateCopyMove()
    {
        QTemporaryDir d;
        put(d.filePath("A/one.txt"), "1");
        put(d.filePath("A/sub/two.txt"), "22");
        QDir().mkpath(d.filePath("B"));

        const OpResult dup = duplicate(d.filePath("A"));
        QVERIFY(dup.ok);
        QCOMPARE(dup.path, d.filePath("A copy"));
        QVERIFY(QFileInfo::exists(d.filePath("A copy/sub/two.txt")));

        const OpResult c1 = copyTo(d.filePath("A/one.txt"), d.filePath("B"));
        QVERIFY(c1.ok);
        QCOMPARE(c1.path, d.filePath("B/one.txt"));                // free name is kept
        const OpResult c2 = copyTo(d.filePath("A/one.txt"), d.filePath("B"));   // name clash gets a suffix
        QVERIFY(c2.ok);
        QCOMPARE(QFileInfo(c2.path).fileName(), QString("one copy.txt"));
        QVERIFY(QFileInfo::exists(d.filePath("A/one.txt")));

        const OpResult mv = moveTo(d.filePath("A/sub"), d.filePath("B"));
        QVERIFY(mv.ok);
        QVERIFY(!QFileInfo::exists(d.filePath("A/sub")));
        QVERIFY(QFileInfo::exists(d.filePath("B/sub/two.txt")));

        // Into itself or a descendant is refused, nothing changes.
        QVERIFY(!moveTo(d.filePath("B"), d.filePath("B/sub")).ok);
        QVERIFY(!copyTo(d.filePath("B"), d.filePath("B")).ok);
        QVERIFY(QFileInfo::exists(d.filePath("B/sub/two.txt")));
        // Moving to where it already is succeeds without a rename.
        const OpResult same = moveTo(d.filePath("B/one.txt"), d.filePath("B"));
        QVERIFY(same.ok);
        QCOMPARE(same.path, d.filePath("B/one.txt"));
        QVERIFY(!copyTo(d.filePath("A/one.txt"), d.filePath("A/one.txt")).ok);   // destination is a file
    }

    void removeAndTrash()
    {
        QTemporaryDir d;
        qputenv("XDG_DATA_HOME", d.filePath("share").toUtf8());
        put(d.filePath("gone.txt"));
        put(d.filePath("dir/inner.txt"));
        QVERIFY(removePermanently(d.filePath("dir")).ok);
        QVERIFY(!QFileInfo::exists(d.filePath("dir")));
        QVERIFY(!removePermanently(d.filePath("dir")).ok);
        const OpResult t = trash(d.filePath("gone.txt"));
        if (!t.ok)
            QSKIP("no trash available on this file system");
        QVERIFY(!QFileInfo::exists(d.filePath("gone.txt")));
        QVERIFY(QFileInfo::exists(t.path));
    }

    void trashFailureNeverDeletes()
    {
        QTemporaryDir d;
        put(d.filePath("blocker"));                                       // a file where the trash dir would be
        qputenv("XDG_DATA_HOME", d.filePath("blocker/share").toUtf8());
        put(d.filePath("keep.txt"));
        FilesBackend b(d.filePath("home"), QString(), QString());
        const QString err = b.trash({d.filePath("keep.txt")});
        // Either the system found some trash, or it reported an error and left the file alone.
        if (!err.isEmpty())
            QVERIFY(QFileInfo::exists(d.filePath("keep.txt")));
        else
            QVERIFY(!QFileInfo::exists(d.filePath("keep.txt")));
    }

    void infoAndFormat()
    {
        QTemporaryDir d;
        put(d.filePath("F/a.txt"), QByteArray(1500, 'a'));
        put(d.filePath("F/b.txt"), QByteArray(500, 'b'));
        const QVariantMap m = info(d.filePath("F"));
        QCOMPARE(m["kind"].toString(), QString("folder"));
        QCOMPARE(m["size"].toLongLong(), qint64(2000));
        QCOMPARE(m["items"].toInt(), 2);
        QCOMPARE(m["name"].toString(), QString("F"));
        const QVariantMap f = info(d.filePath("F/a.txt"));
        QCOMPARE(f["sizeText"].toString(), QString("1.5 kB"));
        QCOMPARE(f["kindLabel"].toString(), QString("Text document"));
        QVERIFY(info(d.filePath("nope")).isEmpty());

        const QDateTime now(QDate(2026, 5, 10), QTime(12, 0));
        QCOMPARE(formatDate(QDateTime(QDate(2026, 5, 10), QTime(8, 5)), now), QString("08:05"));
        QCOMPARE(formatDate(QDateTime(QDate(2026, 5, 9), QTime(8, 5)), now), QString("Yesterday"));
        QCOMPARE(formatDate(QDateTime(QDate(2026, 3, 2), QTime(8, 5)), now), QString("2 Mar 2026"));
    }

    void folderModelListsAndSorts()
    {
        QTemporaryDir d;
        put(d.filePath("b.txt"), QByteArray(300, 'b'));
        put(d.filePath("a10.txt"), QByteArray(100, 'a'));
        put(d.filePath("a2.txt"), QByteArray(200, 'a'));
        put(d.filePath(".hidden"), "h");
        QDir().mkpath(d.filePath("Zed"));
        QDir().mkpath(d.filePath("alpha"));
        {
            // setFileTime() needs an open file; unopened it silently fails and the
            // date order below then depends on creation timing (flaky under load).
            QFile old(d.filePath("a2.txt"));
            QVERIFY(old.open(QIODevice::ReadWrite));
            QVERIFY(old.setFileTime(QDateTime(QDate(2026, 1, 1), QTime(0, 0)), QFileDevice::FileModificationTime));
        }

        FolderModel m;
        m.setPath(d.path());
        QCOMPARE(m.count(), 5);                         // hidden file excluded, folders first
        QCOMPARE(m.get(0)["name"].toString(), QString("alpha"));
        QCOMPARE(m.get(1)["name"].toString(), QString("Zed"));
        QCOMPARE(m.get(2)["name"].toString(), QString("a2.txt"));   // natural order: 2 before 10
        QCOMPARE(m.get(3)["name"].toString(), QString("a10.txt"));
        QCOMPARE(m.get(0)["detail"].toString(), QString("0 items"));

        m.setSortKey("size");
        QCOMPARE(m.get(2)["name"].toString(), QString("a10.txt"));
        m.setAscending(false);
        QCOMPARE(m.get(2)["name"].toString(), QString("b.txt"));
        QCOMPARE(m.get(0)["isDir"].toBool(), true);       // folders stay first when descending
        m.setSortKey("date");
        m.setAscending(true);
        QCOMPARE(m.get(2)["name"].toString(), QString("a2.txt"));   // oldest first

        m.setShowHidden(true);
        QCOMPARE(m.count(), 6);
        m.setShowHidden(false);

        m.setFoldersOnly(true);
        QCOMPARE(m.count(), 2);
        m.setFoldersOnly(false);
    }

    // The phone runs the app with LANG=C.UTF-8, and Qt may be built without ICU (QCollator then
    // ignores numeric mode): names must still sort numerically ("a2" < "a10"). Text runs are
    // compared the way the POSIX collation backend does in the C locale.
    void numericSortUnderTheCLocale()
    {
        const QByteArray oldLang = qgetenv("LANG");
        qputenv("LANG", "C.UTF-8");
        QLocale::setDefault(QLocale::c());
        KitCollation::setPlainTextCompareForTests(true);
        QCOMPARE(QLocale().name(), QString("C"));
        QVERIFY(compareNames("a2", "a10") < 0);
        QVERIFY(compareNames("File 9.txt", "file 10.txt") < 0);

        QTemporaryDir d;
        for (const char *n : {"a10.txt", "a2.txt", "a1.txt", "B3.txt", "b20.txt"})
            put(d.filePath(n));
        FolderModel m;
        m.setPath(d.path());
        QStringList order;
        for (int i = 0; i < m.count(); ++i)
            order << m.get(i)["name"].toString();
        QCOMPARE(order, QStringList({"a1.txt", "a2.txt", "a10.txt", "B3.txt", "b20.txt"}));
        m.setAscending(false);
        order.clear();
        for (int i = 0; i < m.count(); ++i)
            order << m.get(i)["name"].toString();
        QCOMPARE(order, QStringList({"b20.txt", "B3.txt", "a10.txt", "a2.txt", "a1.txt"}));

        KitCollation::setPlainTextCompareForTests(false);
        QLocale::setDefault(QLocale::system());
        qputenv("LANG", oldLang);
    }

    void folderModelSearchAndSelection()
    {
        QTemporaryDir d;
        put(d.filePath("notes.txt"));
        put(d.filePath("sub/Notes archive.txt"));
        put(d.filePath("sub/deeper/other.txt"));
        put(d.filePath("sub/deeper/my notes.md"));

        FolderModel m;
        m.setPath(d.path());
        QCOMPARE(m.count(), 2);
        m.setFilter("NOTES");                           // case-insensitive, recursive
        QCOMPARE(m.count(), 3);
        QVERIFY(m.get(0)["detail"].toString().length() > 0);
        m.setFilter("");
        QCOMPARE(m.count(), 2);

        QSignalSpy spy(&m, &FolderModel::selectionChanged);
        m.toggleSelected(0);
        m.toggleSelected(1);
        QCOMPARE(m.selectionCount(), 2);
        QVERIFY(m.get(0)["selected"].toBool());
        m.toggleSelected(0);
        QCOMPARE(m.selectionCount(), 1);
        QCOMPARE(m.selectedPaths(), QStringList{m.pathAt(1)});
        m.selectAll();
        QCOMPARE(m.selectionCount(), 2);
        m.clearSelection();
        QCOMPARE(m.selectionCount(), 0);
        QVERIFY(spy.count() >= 4);

        // A path change clears the selection.
        m.selectAll();
        m.setPath(d.filePath("sub"));
        QCOMPARE(m.selectionCount(), 0);
        m.setPath(d.filePath("does-not-exist"));
        QCOMPARE(m.count(), 0);
        QVERIFY(!m.readable());
    }

    void folderModelWatchesTheDirectory()
    {
        QTemporaryDir d;
        put(d.filePath("one.txt"));
        FolderModel m;
        m.setPath(d.path());
        QCOMPARE(m.count(), 1);
        put(d.filePath("two.txt"));
        QTRY_COMPARE_WITH_TIMEOUT(m.count(), 2, 3000);
    }

    void backendBookkeeping()
    {
        QTemporaryDir d;
        const QString home = d.filePath("home");
        put(home + "/Documents/a.txt");
        put(home + "/Documents/Proj/b.txt");
        // b.txt was modified later than a.txt: the Recents order below must come from the times the
        // files were opened, also after they moved, never from their mtimes.
        {
            QFile b(home + "/Documents/Proj/b.txt");
            QVERIFY(b.open(QIODevice::ReadWrite));
            QVERIFY(b.setFileTime(QDateTime::currentDateTime().addSecs(60), QFileDevice::FileModificationTime));
        }
        QDir().mkpath(home + "/Downloads");
        const QString state = d.filePath("state");
        {
            FilesBackend b(home, state, d.filePath("trash"));
            b.setExternalRoots({d.filePath("media")});
            QDir().mkpath(d.filePath("media/USB"));
            QVariantList places = b.places();
            QCOMPARE(places.first().toMap()["path"].toString(), home);
            QStringList ids;
            for (const QVariant &v : places)
                ids << v.toMap()["id"].toString();
            QVERIFY(ids.contains("documents"));
            QVERIFY(ids.contains("downloads"));
            QVERIFY(!ids.contains("pictures"));                   // does not exist -> not listed
            QCOMPARE(b.externalLocations().size(), 1);
            QCOMPARE(b.externalLocations().first().toMap()["name"].toString(), QString("USB"));

            b.addRecent(home + "/Documents/a.txt");
            b.addRecent(home + "/Documents/Proj/b.txt");
            b.addRecent(home + "/Documents/a.txt");               // moves to the front, no duplicate
            b.addRecent(home + "/Documents/Proj");                // folders are not recents
            QCOMPARE(b.recents().size(), 2);
            QCOMPARE(b.recents().first().toMap()["name"].toString(), QString("a.txt"));
            b.addRecent(home + "/Downloads/tmp-recent.txt");       // not existing: ignored in the list
            put(home + "/Downloads/tmp-recent.txt");
            b.addRecent(home + "/Downloads/tmp-recent.txt");
            QCOMPARE(b.recents().size(), 3);
            b.removeRecent(home + "/Downloads/tmp-recent.txt");
            QCOMPARE(b.recents().size(), 2);
            QFile::remove(home + "/Downloads/tmp-recent.txt");
            b.setFavorite(home + "/Documents/Proj", true);
            QVERIFY(b.isFavorite(home + "/Documents/Proj"));

            // Renaming a folder keeps favourites and recents pointing at the new place.
            QSignalSpy changed(&b, &FilesBackend::changed);
            QCOMPARE(b.rename(home + "/Documents/Proj", "Work"), QString());
            QVERIFY(changed.count() >= 1);
            QVERIFY(b.isFavorite(home + "/Documents/Work"));
            QVERIFY(!b.isFavorite(home + "/Documents/Proj"));
            QCOMPARE(b.recents().size(), 2);
            QVERIFY(b.recents().at(1).toMap()["path"].toString().contains("/Work/"));
            QVERIFY(!b.rename(home + "/Documents/Work", "").isEmpty());   // error text

            // Move updates references, delete drops them; trash dir is ours.
            QCOMPARE(b.move({home + "/Documents/a.txt"}, home + "/Downloads"), QString());
            QVERIFY(QFileInfo::exists(home + "/Downloads/a.txt"));
            QCOMPARE(b.recents().first().toMap()["path"].toString(), home + "/Downloads/a.txt");
            QCOMPARE(b.trash({home + "/Documents/Work"}), QString());
            QVERIFY(QFileInfo::exists(d.filePath("trash/Work")));
            QVERIFY(!b.isFavorite(home + "/Documents/Work"));
            QCOMPARE(b.recents().size(), 1);

            // A failing item does not stop the rest, the first error is returned.
            QVERIFY(!b.trash({home + "/missing", home + "/Downloads/a.txt"}).isEmpty());
            QVERIFY(!QFileInfo::exists(home + "/Downloads/a.txt"));

            QCOMPARE(b.makeFolder(home + "/Downloads", "New"), QString());
            QCOMPARE(b.duplicate({home + "/Downloads/New"}), QString());
            QVERIFY(QFileInfo(home + "/Downloads/New copy").isDir());
            QCOMPARE(b.copy({home + "/Downloads/New"}, home + "/Documents"), QString());
            QVERIFY(QFileInfo(home + "/Documents/New").isDir());

            b.addRecent(home + "/Downloads/gone-soon.txt");        // nonexistent: not listed
            b.setFavorite(home + "/Documents/New", true);
        }
        // State survives a restart (favourite of an existing folder).
        FilesBackend again(home, state, d.filePath("trash"));
        QVERIFY(again.isFavorite(home + "/Documents/New"));
        QCOMPARE(again.favorites().size(), 1);
    }

    // Without QtPdf, PDFs are rendered by an external pdftoppm into cached page images.
    void pdfThroughTheExternalRenderer()
    {
        QTemporaryDir d;
        const QString home = d.filePath("home");
        put(home + "/doc.pdf", "%PDF-1.4 not really");
        FilesBackend b(home, QString(), d.filePath("trash"));
        b.setCacheDir(d.filePath("cache"));

        b.setPdfRenderer(QString());
#ifndef FILES_HAVE_PDF
        QVERIFY(!b.pdfSupported());
#endif
        QVERIFY(!b.renderPdf(home + "/doc.pdf", 400));        // nothing to render with: the UI shows its card

        const QString fake = QFINDTESTDATA("fake-pdftoppm.sh");
        QVERIFY(!fake.isEmpty());
        b.setPdfRenderer(fake);
        QVERIFY(b.pdfSupported());
        QSignalSpy spy(&b, &FilesBackend::pdfRendered);
        QVERIFY(b.renderPdf(home + "/doc.pdf", 400));
        QTRY_COMPARE_WITH_TIMEOUT(spy.count(), 1, 10000);
        QCOMPARE(spy.at(0).at(0).toString(), home + "/doc.pdf");
        const QVariantList pages = spy.at(0).at(1).toList();
        QCOMPARE(pages.size(), 3);
        QVERIFY(pages.at(0).toUrl().toLocalFile().endsWith("page-1.png"));
        QVERIFY(!QImage(pages.at(2).toUrl().toLocalFile()).isNull());

        // The second request is answered from the cache, without running the renderer.
        b.setPdfRenderer(d.filePath("no-such-renderer"));
        QVERIFY(b.renderPdf(home + "/doc.pdf", 400));
        QTRY_COMPARE_WITH_TIMEOUT(spy.count(), 2, 5000);
        QCOMPARE(spy.at(1).at(1).toList().size(), 3);

        // A renderer that cannot start reports an empty page list (never a silent no-op).
        QVERIFY(b.renderPdf(home + "/doc.pdf", 500));
        QTRY_COMPARE_WITH_TIMEOUT(spy.count(), 3, 5000);
        QVERIFY(spy.at(2).at(1).toList().isEmpty());
    }

    void backendQueriesAndOpen()
    {
        QTemporaryDir d;
        const QString home = d.filePath("home");
        put(home + "/t.txt", "hello\nworld\n");
        put(home + "/big.txt", QByteArray(5000, 'q'));
        FilesBackend b(home, QString(), QString());
        QCOMPARE(b.baseName(home), QString("On This Phone"));
        QCOMPARE(b.displayPath(home + "/t.txt"), QString("On This Phone/t.txt"));
        QCOMPARE(b.parentOf(home + "/t.txt"), home);
        const QVariantMap t = b.readText(home + "/t.txt");
        QVERIFY(t["ok"].toBool());
        QCOMPARE(t["text"].toString(), QString("hello\nworld\n"));
        const QVariantMap big = b.readText(home + "/big.txt", 100);
        QVERIFY(big["truncated"].toBool());
        QCOMPARE(big["text"].toString().size(), 100);
        QVERIFY(!b.readText(home + "/nope.txt")["ok"].toBool());

        b.setDryRunOpen(true);
        QSignalSpy opened(&b, &FilesBackend::opened);
        QVERIFY(b.openExternally(home + "/t.txt"));
        QCOMPARE(opened.count(), 1);
        QCOMPARE(b.lastOpened(), home + "/t.txt");
        QVERIFY(b.pdfPageCount(home + "/t.txt") == 0);
    }

    void viewHelpersAndRecentGroups()
    {
        QTemporaryDir d;
        FilesBackend b(d.filePath("home"), QString(), d.filePath("trash"));
        QCOMPARE(b.displayName("Trip plan.txt", false, "text"), QString("Trip plan"));
        QCOMPARE(b.displayName("archive.tar", true, "folder"), QString("archive.tar"));
        QCOMPARE(b.displayName("README", false, "other"), QString("README"));
        b.setShowExtensions(true);
        QCOMPARE(b.displayName("Trip plan.txt", false, "text"), QString("Trip plan.txt"));

        const QDateTime now(QDate(2026, 3, 14), QTime(12, 0));
        b.setNow(now);
        QCOMPARE(b.groupFor(now.addSecs(-3600)), QString("Today"));
        QCOMPARE(b.groupFor(now.addDays(-1)), QString("Yesterday"));
        QCOMPARE(b.groupFor(now.addDays(-5)), QString("Previous 7 Days"));
        QCOMPARE(b.groupFor(now.addDays(-20)), QString("Previous 30 Days"));
        QCOMPARE(b.groupFor(QDateTime(QDate(2026, 1, 3), QTime(9, 0))), QString("January"));
        QCOMPARE(b.groupFor(QDateTime(QDate(2025, 11, 3), QTime(9, 0))), QString("November 2025"));

        QVERIFY(b.footerText(d.path(), 3).startsWith("3 items, "));
        QVERIFY(b.footerText(d.path(), 3).endsWith(" available"));
        QVERIFY(b.footerText(d.path(), 1).startsWith("1 item, "));
    }

    void untitledFoldersAndRenameChecks()
    {
        QTemporaryDir d;
        const QString home = d.filePath("home");
        put(home + "/Documents/a.txt");
        put(home + "/Documents/b.txt");
        FilesBackend b(home, QString(), d.filePath("trash"));
        QCOMPARE(b.makeUntitledFolder(home + "/Documents"), home + "/Documents/untitled folder");
        QCOMPARE(b.makeUntitledFolder(home + "/Documents"), home + "/Documents/untitled folder 2");
        QVERIFY(QFileInfo(home + "/Documents/untitled folder 2").isDir());
        QCOMPARE(b.renameProblem(home + "/Documents/a.txt", "b.txt"), QString("A file with this name already exists."));
        QCOMPARE(b.renameProblem(home + "/Documents/a.txt", "x/y"), QString("Names can’t contain “/”."));
        QVERIFY(!b.renameProblem(home + "/Documents/a.txt", "  ").isEmpty());
        QCOMPARE(b.renameProblem(home + "/Documents/a.txt", "a.txt"), QString());
        QCOMPARE(b.renameProblem(home + "/Documents/a.txt", "c.txt"), QString());
    }

    void recentsListModifiedFilesButNoFolders()
    {
        QTemporaryDir d;
        const QString home = d.filePath("home");
        put(home + "/Downloads/new.txt");
        put(home + "/Downloads/.hidden");
        put(home + "/Elsewhere/outside.txt");
        QDir().mkpath(home + "/Documents/Empty");
        FilesBackend b(home, QString(), d.filePath("trash"));
        QVariantList r = b.recents();
        QCOMPARE(r.size(), 1);
        QCOMPARE(r.first().toMap()["name"].toString(), QString("new.txt"));
        QCOMPARE(r.first().toMap()["group"].toString(), QString("Today"));
        b.removeRecent(home + "/Downloads/new.txt");          // hidden until opened again
        QCOMPARE(b.recents().size(), 0);
        b.addRecent(home + "/Downloads/new.txt");
        QCOMPARE(b.recents().size(), 1);
        b.setNow(QDateTime::currentDateTime().addDays(45));    // a month and a half later
        b.clearRecents();
        QCOMPARE(b.recents().size(), 0);
    }

    void trashPutsBackAndPurges()
    {
        QTemporaryDir d;
        const QString home = d.filePath("home");
        put(home + "/Documents/Shed/sketch.txt", "shed");
        put(home + "/Documents/old.txt", "old");
        put(home + "/Documents/undo.txt", "undo");
        FilesBackend b(home, QString(), d.filePath("trash"));
        const QDateTime now(QDate(2026, 3, 14), QTime(12, 0));
        b.setNow(now.addDays(-40));
        QCOMPARE(b.trash({home + "/Documents/old.txt"}), QString());
        b.setNow(now.addDays(-27));
        QCOMPARE(b.trash({home + "/Documents/Shed/sketch.txt"}), QString());
        b.setNow(now);
        QVERIFY(b.trashHasDates());
        const QVariantMap info = b.trashInfo(d.filePath("trash/sketch.txt"));
        QCOMPARE(info["originalPath"].toString(), home + "/Documents/Shed/sketch.txt");
        QCOMPARE(info["daysLeft"].toInt(), 3);

        // The folder it came from is gone: putting it back recreates it.
        QVERIFY(QDir(home + "/Documents/Shed").removeRecursively());
        QCOMPARE(b.recover({d.filePath("trash/sketch.txt")}), QString());
        QVERIFY(QFileInfo(home + "/Documents/Shed/sketch.txt").isFile());
        QVERIFY(!QFileInfo::exists(d.filePath("trash/sketch.txt")));
        QVERIFY(!QFileInfo::exists(d.filePath("trash-info/sketch.txt.trashinfo")));

        // Older than 30 days: purged.
        QCOMPARE(b.purgeTrash(30), 1);
        QVERIFY(!QFileInfo::exists(d.filePath("trash/old.txt")));

        // Undo the last delete.
        QCOMPARE(b.trash({home + "/Documents/undo.txt"}), QString());
        QVERIFY(b.canUndoTrash());
        QCOMPARE(b.undoTrash(), QString());
        QVERIFY(QFileInfo(home + "/Documents/undo.txt").isFile());
        QVERIFY(!b.canUndoTrash());

        // Recover All and Empty.
        QCOMPARE(b.trash({home + "/Documents/undo.txt"}), QString());
        QCOMPARE(b.recoverAll(), QString());
        QVERIFY(QFileInfo(home + "/Documents/undo.txt").isFile());
        QCOMPARE(b.trash({home + "/Documents/undo.txt"}), QString());
        QCOMPARE(b.emptyTrash(), QString());
        QCOMPARE(QDir(d.filePath("trash")).entryList(QDir::AllEntries | QDir::NoDotAndDotDot).size(), 0);
    }

    void zipRoundTrip()
    {
        const bool haveTool = !QStandardPaths::findExecutable("bsdtar").isEmpty() || !QStandardPaths::findExecutable("7z").isEmpty()
                              || (!QStandardPaths::findExecutable("zip").isEmpty() && !QStandardPaths::findExecutable("unzip").isEmpty());
        if (!haveTool)
            QSKIP("no archiver on this machine (bsdtar, 7z or zip/unzip)");
        QTemporaryDir d;
        const QString home = d.filePath("home");
        put(home + "/Documents/Photos/one.txt", "first");
        put(home + "/Documents/Photos/sub/two.txt", "second");
        FilesBackend b(home, QString(), d.filePath("trash"));
        QSignalSpy done(&b, &FilesBackend::archiveFinished);
        QVERIFY(b.compress({home + "/Documents/Photos"}));
        QVERIFY(b.busyPaths().contains(home + "/Documents/Photos"));
        QTRY_COMPARE_WITH_TIMEOUT(done.count(), 1, 20000);
        QCOMPARE(done.at(0).at(0).toString(), home + "/Documents/Photos.zip");
        QVERIFY2(done.at(0).at(1).toBool(), qPrintable(done.at(0).at(2).toString()));
        QVERIFY(b.busyPaths().isEmpty());
        QCOMPARE(b.kindOf(home + "/Documents/Photos.zip"), QString("archive"));

        // Expanding next to the original gives "Photos 2" with the same content.
        QVERIFY(b.expand(home + "/Documents/Photos.zip"));
        QTRY_COMPARE_WITH_TIMEOUT(done.count(), 2, 20000);
        QVERIFY2(done.at(1).at(1).toBool(), qPrintable(done.at(1).at(2).toString()));
        const QString out = done.at(1).at(0).toString();
        QCOMPARE(out, home + "/Documents/Photos 2");
        QFile f(out + "/Photos/sub/two.txt");
        QVERIFY(f.open(QIODevice::ReadOnly));
        QCOMPARE(f.readAll(), QByteArray("second"));

        // A broken archive reports failure and leaves nothing behind.
        put(home + "/Documents/broken.zip", "not a zip");
        QVERIFY(b.expand(home + "/Documents/broken.zip"));
        QTRY_COMPARE_WITH_TIMEOUT(done.count(), 3, 20000);
        QVERIFY(!done.at(2).at(1).toBool());
        QVERIFY(!QFileInfo::exists(home + "/Documents/broken"));
    }

    void mockSeed()
    {
        qputenv("TESSERA_MOCK", "1");
        FilesBackend b;
        qunsetenv("TESSERA_MOCK");
        QVERIFY(b.mock());
        QVERIFY(QFileInfo(b.home() + "/Documents/Trip plan.txt").isFile());
        QVERIFY(QFileInfo(b.home() + "/Pictures/Sunset.png").size() > 1000);
        QCOMPARE(QFileInfo(b.home() + "/Documents/Trip plan.txt").lastModified().toUTC().date(), QDate(2026, 3, 12));
        QVERIFY(b.recents().size() >= 4);
        QVERIFY(b.favorites().size() >= 2);
        QCOMPARE(b.externalLocations().size(), 1);
        QVERIFY(b.openExternally(b.home() + "/Videos/clip.mp4"));   // recorded, never started
        QCOMPARE(b.lastOpened(), b.home() + "/Videos/clip.mp4");
        const QString before = b.home();
        QCOMPARE(b.trash({b.home() + "/Documents/Budget 2026.csv"}), QString());
        QVERIFY(QFileInfo::exists(b.trashPath() + "/Budget 2026.csv"));
        QCOMPARE(before, b.home());
    }
};

QTEST_MAIN(TstFilesBackend)
#include "tst_filesbackend.moc"
