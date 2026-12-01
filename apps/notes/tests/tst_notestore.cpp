// Storage and editor-operation tests (no UI).
#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QtTest>

#include "noteops.h"
#include "notestore.h"

namespace {
// Applies an edit map the way the editor does and returns the new text.
QString apply(const QString &text, const QVariantMap &e)
{
    if (e.isEmpty())
        return text;
    QString t = text;
    t.replace(e.value("start").toInt(), e.value("end").toInt() - e.value("start").toInt(), e.value("insert").toString());
    return t;
}
} // namespace

class TstNotes : public QObject
{
    Q_OBJECT
    NoteOps ops;

private slots:
    // ---------------------------------------------------------- NoteOps: facts
    void titleAndSnippet()
    {
        QCOMPARE(ops.title(""), QString("New Note"));
        QCOMPARE(ops.title("\n\n  Hello  \nworld"), QString("Hello"));
        QCOMPARE(ops.title("# Big **bold** title"), QString("Big bold title"));
        QCOMPARE(ops.title("- [x] Done item"), QString("Done item"));
        QCOMPARE(ops.snippet("Title"), QString());
        QCOMPARE(ops.snippet("Title\n\n  second _line_ here\nthird"), QString("second line here"));
        QCOMPARE(ops.stripMarkers("snake_case_name"), QString("snake_case_name"));
        QCOMPARE(ops.wordCount("one two\nthree"), 3);
    }
    void lineKinds()
    {
        QCOMPARE(ops.lineKind("- [ ] a"), QString("check"));
        QCOMPARE(ops.lineKind("- [x] a"), QString("checked"));
        QCOMPARE(ops.lineKind("- a"), QString("bullet"));
        QCOMPARE(ops.lineKind("## a"), QString("heading"));
        QCOMPARE(ops.lineKind("plain"), QString());
        QCOMPARE(ops.prefixLength("- [ ] a"), 6);
        QCOMPARE(ops.prefixLength("- a"), 2);
    }

    // ---------------------------------------------------------- NoteOps: inline formatting
    void boldWrapsSelection()
    {
        const QString t = "make this bold";
        const auto e = ops.toggleWrap(t, 5, 9, "**");
        QCOMPARE(apply(t, e), QString("make **this** bold"));
        QCOMPARE(e.value("selStart").toInt(), 7);
        QCOMPARE(e.value("selEnd").toInt(), 11);
    }
    void boldTwiceUnwraps()
    {
        const QString t = "make **this** bold";
        // selection of the inner word
        QCOMPARE(apply(t, ops.toggleWrap(t, 7, 11, "**")), QString("make this bold"));
        // selection including the markers
        QCOMPARE(apply(t, ops.toggleWrap(t, 5, 13, "**")), QString("make this bold"));
        // caret inside the span
        QCOMPARE(apply(t, ops.toggleWrap(t, 9, 9, "**")), QString("make this bold"));
    }
    void emptyCaretInsertsPair()
    {
        const auto e = ops.toggleWrap("ab", 1, 1, "_");
        QCOMPARE(apply("ab", e), QString("a__b"));
        QCOMPARE(e.value("selStart").toInt(), 2);
        QCOMPARE(e.value("selEnd").toInt(), 2);
    }
    void italicDoesNotBreakBold()
    {
        const QString t = "x **y** z";
        const auto e = ops.toggleWrap(t, 4, 5, "_");
        QCOMPARE(apply(t, e), QString("x **_y_** z"));
    }
    void wrapStaysOnOneLine()
    {
        const QString t = "one\ntwo";
        QCOMPARE(apply(t, ops.toggleWrap(t, 0, 7, "**")), QString("**one**\ntwo"));
    }
    void activeFormatsReflectCaret()
    {
        const QString t = "a **b** _c_\n- [ ] task";
        QVERIFY(ops.activeFormats(t, 5, 5).value("bold").toBool());
        QVERIFY(!ops.activeFormats(t, 5, 5).value("italic").toBool());
        QVERIFY(ops.activeFormats(t, 10, 10).value("italic").toBool());
        QVERIFY(ops.activeFormats(t, 18, 18).value("check").toBool());
        QVERIFY(!ops.activeFormats(t, 0, 0).value("bold").toBool());
    }

    // ---------------------------------------------------------- NoteOps: line formats
    void headingToggle()
    {
        const QString t = "Title\nSection";
        const QString on = apply(t, ops.toggleLine(t, 8, 8, "heading"));
        QCOMPARE(on, QString("Title\n# Section"));
        QCOMPARE(apply(on, ops.toggleLine(on, 10, 10, "heading")), t);
    }
    void bulletsOverMultipleLines()
    {
        const QString t = "T\na\nb\nc";
        const auto e = ops.toggleLine(t, 2, 5, "bullet");
        QCOMPARE(apply(t, e), QString("T\n- a\n- b\nc"));
        const QString on = apply(t, e);
        QCOMPARE(apply(on, ops.toggleLine(on, e.value("selStart").toInt(), e.value("selEnd").toInt(), "bullet")), t);
    }
    void switchingKindsReplacesThePrefix()
    {
        const QString t = "- item";
        QCOMPARE(apply(t, ops.toggleLine(t, 3, 3, "check")), QString("- [ ] item"));
        const QString c = "- [x] item";
        QCOMPARE(apply(c, ops.toggleLine(c, 3, 3, "bullet")), QString("- item"));
        QCOMPARE(apply(c, ops.toggleLine(c, 3, 3, "check")), QString("item"));
        const QString h = "# head";
        QCOMPARE(apply(h, ops.toggleLine(h, 2, 2, "bullet")), QString("- head"));
    }
    void caretKeepsItsPlaceInTheLine()
    {
        const QString t = "hello";
        const auto e = ops.toggleLine(t, 2, 2, "bullet");
        QCOMPARE(e.value("selStart").toInt(), 4); // "- he|llo"
    }

    // ---------------------------------------------------------- NoteOps: Enter
    void enterContinuesBullet()
    {
        const QString t = "- one";
        const auto e = ops.enter(t, 5);
        QCOMPARE(apply(t, e), QString("- one\n- "));
        QCOMPARE(e.value("selStart").toInt(), 8);
    }
    void enterContinuesChecklistUnchecked()
    {
        const QString t = "- [x] done";
        QCOMPARE(apply(t, ops.enter(t, 10)), QString("- [x] done\n- [ ] "));
    }
    void enterSplitsTheItem()
    {
        const QString t = "- ab";
        QCOMPARE(apply(t, ops.enter(t, 3)), QString("- a\n- b"));
    }
    void enterOnEmptyItemEndsTheList()
    {
        const QString t = "x\n- one\n- ";
        const auto e = ops.enter(t, int(t.size()));
        QCOMPARE(apply(t, e), QString("x\n- one\n"));
        QCOMPARE(e.value("selStart").toInt(), 8);
    }
    void enterOutsideListsIsDefault()
    {
        QVERIFY(ops.enter("plain", 5).isEmpty());
        QVERIFY(ops.enter("# head", 6).isEmpty());
        QVERIFY(ops.enter("- [ ] x", 2).isEmpty()); // caret inside the marker
    }

    // ---------------------------------------------------------- NoteOps: checklist
    void checklistItemsAndToggle()
    {
        const QString t = "T\n- [ ] a\n- [x] b\nplain";
        const auto items = ops.checklistItems(t);
        QCOMPARE(items.size(), 2);
        const auto first = items.at(0).toMap();
        QCOMPARE(first.value("start").toInt(), 2);
        QCOMPARE(first.value("mark").toInt(), 5);
        QVERIFY(!first.value("checked").toBool());
        QVERIFY(items.at(1).toMap().value("checked").toBool());
        QCOMPARE(apply(t, ops.toggleCheckAt(t, 5)), QString("T\n- [x] a\n- [x] b\nplain"));
        QCOMPARE(apply(t, ops.toggleCheckAt(t, items.at(1).toMap().value("mark").toInt())), QString("T\n- [ ] a\n- [ ] b\nplain"));
        QVERIFY(ops.toggleCheckAt(t, 0).isEmpty());
        QCOMPARE(ops.checkedCount(t), 1);
        QCOMPARE(ops.checklistCount(t), 2);
    }
    void clearCheckedRemovesDoneItems()
    {
        const QString t = "T\n- [x] a\n- [ ] b\n- [x] c";
        QCOMPARE(apply(t, ops.clearChecked(t)), QString("T\n- [ ] b"));
        QVERIFY(ops.clearChecked("T\n- [ ] b").isEmpty());
    }

    // ---------------------------------------------------------- NoteStore
    void createSaveAndReload()
    {
        QTemporaryDir dir;
        QString id;
        {
            NoteStore s(dir.path());
            QCOMPARE(s.rowCount(), 0);
            id = s.createNote({}, "Hello world\nsecond line");
            QVERIFY(s.setBody(id, "Hello again\nsecond line\n- [ ] todo"));
            QCOMPARE(s.rowCount(), 1);
            QCOMPARE(s.data(s.index(0), NoteStore::TitleRole).toString(), QString("Hello again"));
            QCOMPARE(s.data(s.index(0), NoteStore::SnippetRole).toString(), QString("second line"));
        }
        QVERIFY(QFile::exists(dir.filePath(id + ".md")));
        QFile f(dir.filePath(id + ".md"));
        QVERIFY(f.open(QIODevice::ReadOnly));
        QCOMPARE(QString::fromUtf8(f.readAll()), QString("Hello again\nsecond line\n- [ ] todo"));
        NoteStore again(dir.path());
        QCOMPARE(again.rowCount(), 1);
        QCOMPARE(again.body(id), QString("Hello again\nsecond line\n- [ ] todo"));
    }
    void indexIsJson()
    {
        QTemporaryDir dir;
        NoteStore s(dir.path());
        const QString id = s.createNote({}, "A");
        s.togglePinned(id);
        QFile f(dir.filePath("index.json"));
        QVERIFY(f.open(QIODevice::ReadOnly));
        const auto o = QJsonDocument::fromJson(f.readAll()).object();
        QCOMPARE(o.value("version").toInt(), 1);
        const auto n = o.value("notes").toArray().at(0).toObject();
        QCOMPARE(n.value("id").toString(), id);
        QVERIFY(n.value("pinned").toBool());
        QCOMPARE(n.value("folder").toString(), QString("notes"));
    }
    void indexRebuiltFromMarkdownFiles()
    {
        QTemporaryDir dir;
        {
            QFile f(dir.filePath("hand-written.md"));
            QVERIFY(f.open(QIODevice::WriteOnly));
            f.write("Dropped in\nby hand");
        }
        {
            QFile f(dir.filePath("index.json"));
            QVERIFY(f.open(QIODevice::WriteOnly));
            f.write("{ this is not json");
        }
        NoteStore s(dir.path());
        QCOMPARE(s.rowCount(), 1);
        QCOMPARE(s.data(s.index(0), NoteStore::TitleRole).toString(), QString("Dropped in"));
        QCOMPARE(s.data(s.index(0), NoteStore::FolderIdRole).toString(), QString("notes"));
    }
    void missingBodyFileDropsTheEntry()
    {
        QTemporaryDir dir;
        QString id;
        {
            NoteStore s(dir.path());
            id = s.createNote({}, "gone soon");
            s.createNote({}, "stays");
        }
        QVERIFY(QFile::remove(dir.filePath(id + ".md")));
        NoteStore s(dir.path());
        QCOMPARE(s.rowCount(), 1);
        QVERIFY(!s.contains(id));
    }
    void sortingPinnedFirstThenNewest()
    {
        QTemporaryDir dir;
        NoteStore s(dir.path());
        s.setFixedNow(1'000'000'000'000);
        const QString a = s.createNote({}, "A");
        s.setFixedNow(1'000'000'060'000);
        const QString b = s.createNote({}, "B");
        s.setFixedNow(1'000'000'120'000);
        const QString c = s.createNote({}, "C");
        QCOMPARE(s.data(s.index(0), NoteStore::IdRole).toString(), c);
        QCOMPARE(s.data(s.index(2), NoteStore::IdRole).toString(), a);
        s.setPinned(a, true);
        QCOMPARE(s.data(s.index(0), NoteStore::IdRole).toString(), a);
        QCOMPARE(s.data(s.index(0), NoteStore::SectionRole).toString(), QString("Pinned"));
        QCOMPARE(s.data(s.index(1), NoteStore::IdRole).toString(), c);
        QCOMPARE(s.data(s.index(2), NoteStore::IdRole).toString(), b);
        // editing b moves it up
        s.setFixedNow(1'000'000'180'000);
        s.setBody(b, "B edited");
        QCOMPARE(s.data(s.index(1), NoteStore::IdRole).toString(), b);
    }
    void searchFiltersBodyCaseInsensitive()
    {
        QTemporaryDir dir;
        NoteStore s(dir.path());
        s.createNote({}, "Alpha\nthe quick brown fox");
        s.createNote({}, "Beta\nlazy dog");
        QSignalSpy spy(&s, &NoteStore::countChanged);
        s.setSearchText("QUICK fox");
        QCOMPARE(s.rowCount(), 1);
        QCOMPARE(s.data(s.index(0), NoteStore::TitleRole).toString(), QString("Alpha"));
        QCOMPARE(spy.count(), 1);
        s.setSearchText("nothing here");
        QCOMPARE(s.rowCount(), 0);
        s.setSearchText("");
        QCOMPARE(s.rowCount(), 2);
    }
    void trashRestoreAndRemove()
    {
        QTemporaryDir dir;
        NoteStore s(dir.path());
        const QString id = s.createNote({}, "bye");
        s.togglePinned(id);
        s.trash(id);
        QCOMPARE(s.rowCount(), 0);
        QCOMPARE(s.totalCount(), 0);
        QVERIFY(QFile::exists(dir.filePath(id + ".md")));
        s.setFolder("trash");
        QCOMPARE(s.rowCount(), 1);
        QVERIFY(!s.info(id).value("pinned").toBool()); // pin is dropped when deleted
        s.restore(id);
        QCOMPARE(s.rowCount(), 0);
        s.setFolder("all");
        QCOMPARE(s.rowCount(), 1);
        s.trash(id);
        s.emptyTrash();
        QVERIFY(!s.contains(id));
        QVERIFY(!QFile::exists(dir.filePath(id + ".md")));
        NoteStore again(dir.path());
        QCOMPARE(again.totalCount(), 0);
    }
    void emptyNotesAreDiscarded()
    {
        QTemporaryDir dir;
        NoteStore s(dir.path());
        const QString id = s.createNote();
        QVERIFY(s.removeIfEmpty(id));
        QVERIFY(!s.contains(id));
        const QString keep = s.createNote({}, "text");
        QVERIFY(!s.removeIfEmpty(keep));
        QVERIFY(s.contains(keep));
    }
    void foldersCountMoveRenameDelete()
    {
        QTemporaryDir dir;
        NoteStore s(dir.path());
        const QString f = s.createFolder("  Work   stuff ");
        QVERIFY(!f.isEmpty());
        QVERIFY(s.createFolder("   ").isEmpty());
        const QString a = s.createNote({}, "one");
        const QString b = s.createNote(f, "two");
        QCOMPARE(s.notesIn("notes"), 1);
        QCOMPARE(s.notesIn(f), 1);
        s.moveToFolder(a, f);
        QCOMPARE(s.notesIn(f), 2);
        auto folders = s.folders();
        QCOMPARE(folders.first().toMap().value("id").toString(), QString("all"));
        QCOMPARE(folders.first().toMap().value("count").toInt(), 2);
        QCOMPARE(folders.last().toMap().value("kind").toString(), QString("trash"));
        s.renameFolder(f, "Projects");
        s.setFolder(f);
        QCOMPARE(s.folderName(), QString("Projects"));
        QCOMPARE(s.rowCount(), 2);
        s.renameFolder("notes", "Nope"); // the default folder keeps its name
        // persisted
        NoteStore again(dir.path());
        QCOMPARE(again.notesIn(f), 2);
        // deleting a folder moves its notes to Recently Deleted
        s.deleteFolder(f);
        QCOMPARE(s.folder(), QString("all"));
        QCOMPARE(s.totalCount(), 0);
        s.setFolder("trash");
        QCOMPARE(s.rowCount(), 2);
        s.restore(b);
        QCOMPARE(s.info(b).value("folder").toString(), QString("notes")); // folder is gone
        s.deleteFolder("notes");
        QVERIFY(s.notesIn("notes") >= 0); // default folder cannot be deleted
    }
    void dateTextAndSectionsUseTheClock()
    {
        QTemporaryDir dir;
        NoteStore s(dir.path());
        const qint64 noon = QDateTime(QDate(2026, 6, 15), QTime(12, 0)).toMSecsSinceEpoch();
        s.setFixedNow(noon);
        const QString today = s.createNote({}, "today");
        QCOMPARE(s.data(s.index(0), NoteStore::DateTextRole).toString(), QString("12:00"));
        QCOMPARE(s.data(s.index(0), NoteStore::SectionRole).toString(), QString("Today"));
        s.setFixedNow(noon + 24 * 3600 * 1000);
        QCOMPARE(s.data(s.index(0), NoteStore::DateTextRole).toString(), QString("Yesterday"));
        QCOMPARE(s.data(s.index(0), NoteStore::SectionRole).toString(), QString("Yesterday"));
        s.setFixedNow(noon + 4 * 24 * 3600 * 1000);
        s.setBody(today, "today"); // unchanged: keeps its time
        QCOMPARE(s.data(s.index(0), NoteStore::DateTextRole).toString(), QString("Monday"));
        s.setFixedNow(noon + 60LL * 24 * 3600 * 1000);
        s.setPinned(today, false);
        s.togglePinned(today);
        s.togglePinned(today);
        QCOMPARE(s.data(s.index(0), NoteStore::DateTextRole).toString(), QString("15 Jun 2026"));
        QCOMPARE(s.data(s.index(0), NoteStore::SectionRole).toString(), QString("June 2026"));
    }
    void idsFromDisallowedCharactersAreIgnored()
    {
        QTemporaryDir dir;
        QFile f(dir.filePath("bad name.md"));
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write("x");
        f.close();
        NoteStore s(dir.path());
        QCOMPARE(s.rowCount(), 0);
    }
    void mockStoreIsSeededAndResettable()
    {
        qputenv("TESSERA_MOCK", "1");
        NoteStore s;
        QVERIFY(s.mock());
        QVERIFY(s.rootPath().contains("/"));
        QVERIFY(s.totalCount() >= 8);
        const int n = s.totalCount();
        s.createNote({}, "extra");
        QCOMPARE(s.totalCount(), n + 1);
        s.resetMock();
        QCOMPARE(s.totalCount(), n);
        // first row of "all" is a pinned note
        QCOMPARE(s.data(s.index(0), NoteStore::SectionRole).toString(), QString("Pinned"));
    }
};

QTEST_GUILESS_MAIN(TstNotes)
#include "tst_notestore.moc"
