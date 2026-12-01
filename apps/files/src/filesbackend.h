#pragma once
#include <QDateTime>
#include <QHash>
#include <QObject>
#include <QPair>
#include <QSet>
#include <QStringList>
#include <QUrl>
#include <QVariantMap>
#include <QVariantList>
#include <memory>
#include <QTemporaryDir>
#include <QtQml/qqmlregistration.h>

// Everything the UI needs besides the folder listing: locations, recents, favorites, file
// operations (with bookkeeping), opening, text and PDF preview.
//
// With TESSERA_MOCK=1 the whole thing lives in a deterministic temp tree (no home directory, no
// xdg-open, nothing persisted). Tests configure it explicitly through the setters before use.
class FilesBackend : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool mock READ mock CONSTANT)
    Q_PROPERTY(QString home READ home CONSTANT)
    Q_PROPERTY(QString trashPath READ trashPath CONSTANT)
    Q_PROPERTY(bool pdfSupported READ pdfSupported NOTIFY prefsChanged)
    // Built with QtPdf: PDFs always render in the app (pdfRenderer is not used). Alpine's Qt has
    // it (qt6-qtwebengine-dev brings Qt6Pdf), many desktop hosts do not.
    Q_PROPERTY(bool pdfBuiltIn READ pdfBuiltIn CONSTANT)
    // External PDF page renderer (poppler's pdftoppm) used when the app is built without QtPdf.
    // Default: TESSERA_FILES_PDFTOPPM, else pdftoppm from PATH (mock mode: only the variable).
    Q_PROPERTY(QString pdfRenderer READ pdfRenderer WRITE setPdfRenderer NOTIFY prefsChanged)
    Q_PROPERTY(QString lastOpened READ lastOpened NOTIFY opened)
    Q_PROPERTY(QString viewMode READ viewMode WRITE setViewMode NOTIFY prefsChanged)       // "list" | "icons"
    Q_PROPERTY(QString sortKey READ sortKey WRITE setSortKey NOTIFY prefsChanged)           // name | date | size | kind
    Q_PROPERTY(bool ascending READ ascending WRITE setAscending NOTIFY prefsChanged)
    Q_PROPERTY(bool showHidden READ showHidden WRITE setShowHidden NOTIFY prefsChanged)
    Q_PROPERTY(int revision READ revision NOTIFY changed)   // bumps on every mutation (re-evaluate bindings)
    Q_PROPERTY(bool showExtensions READ showExtensions WRITE setShowExtensions NOTIFY prefsChanged)
    Q_PROPERTY(QString archiver READ archiver WRITE setArchiver NOTIFY prefsChanged)   // bsdtar | zip+unzip | 7z path
    Q_PROPERTY(QStringList busyPaths READ busyPaths NOTIFY busyChanged)                // archives being written / read
    Q_PROPERTY(bool canUndoTrash READ canUndoTrash NOTIFY changed)
    Q_PROPERTY(QStringList recentSearches READ recentSearches NOTIFY recentSearchesChanged)            // newest first, max 6

public:
    // Normal construction: reads the environment (TESSERA_MOCK, HOME, XDG_*).
    explicit FilesBackend(QObject *parent = nullptr);
    // Explicit: a home directory, a state file directory ("" = do not persist), a trash directory ("" = freedesktop trash).
    FilesBackend(const QString &home, const QString &stateDir, const QString &trashDir, QObject *parent = nullptr);

    bool mock() const { return m_mock; }
    QString home() const { return m_home; }
    QString trashPath() const;
    bool pdfSupported() const;
    static bool pdfBuiltIn();
    QString pdfRenderer() const { return m_pdfRenderer; }
    void setPdfRenderer(const QString &path);
    QString lastOpened() const { return m_lastOpened; }
    int revision() const { return m_revision; }
    QString viewMode() const { return m_viewMode; }
    void setViewMode(const QString &v);
    QString sortKey() const { return m_sortKey; }
    void setSortKey(const QString &v);
    bool ascending() const { return m_ascending; }
    void setAscending(bool v);
    bool showHidden() const { return m_showHidden; }
    void setShowHidden(bool v);
    bool showExtensions() const { return m_showExtensions; }
    void setShowExtensions(bool v);
    QString archiver() const { return m_archiver; }
    void setArchiver(const QString &path);
    QStringList busyPaths() const { return m_busy; }
    bool canUndoTrash() const { return !m_lastTrashed.isEmpty(); }
    QStringList recentSearches() const { return m_recentSearches; }

    // Global search (Search tab): every location; kindToken one of documents, images, pdfs, audio,
    // videos, archives (or ""). [{name, path, kind, icon, color, detail "Documents > Projects"}]
    Q_INVOKABLE QVariantList search(const QString &query, const QString &kindToken = QString(), int limit = 400) const;
    Q_INVOKABLE void addRecentSearch(const QString &text);
    Q_INVOKABLE void clearRecentSearches();

    // ---- folder view (F5)
    // The name a cell shows: without the extension unless showExtensions, for folders and unknown kinds.
    Q_INVOKABLE QString displayName(const QString &name, bool isDir, const QString &kind) const;
    // "7 items, 12.3 GB available" (free space of the volume holding `dir`).
    Q_INVOKABLE QString footerText(const QString &dir, int count) const;
    // Recents (F4): opened files plus files modified in the last 30 days in the standard folders,
    // newest first, at most 200; each entry has `time` (ms) and `group` ("Today", "Yesterday",
    // "Previous 7 Days", "Previous 30 Days", month name).
    Q_INVOKABLE QString groupFor(const QDateTime &t) const;
    QDateTime now() const;
    void setNow(const QDateTime &t) { m_now = t; }

    // ---- item actions (F6)
    // Why `newName` cannot be used for `path` ("" when it can): invalid characters or a clash.
    Q_INVOKABLE QString renameProblem(const QString &path, const QString &newName) const;
    // Creates "untitled folder" (" 2", " 3"... when taken) and returns its path ("" on failure).
    Q_INVOKABLE QString makeUntitledFolder(const QString &parentDir);
    // Compress to "<name>.zip" (several items: "Archive.zip") next to the first item, or expand an
    // archive into a folder named like it. Asynchronous: archiveFinished(result, ok, error) follows.
    // False when no archiver is installed.
    Q_INVOKABLE bool compress(const QStringList &paths);
    Q_INVOKABLE bool expand(const QString &archive);
    // Puts back what the last trash() call moved away.
    Q_INVOKABLE QString undoTrash();

    // ---- trash (F8)
    // {originalPath, deletionDate (ISO), daysLeft (30-day policy, -1 unknown)} from the .trashinfo.
    Q_INVOKABLE QVariantMap trashInfo(const QString &trashedPath) const;
    // Back to the original place (folders recreated, clashes get a unique name).
    Q_INVOKABLE QString recover(const QStringList &trashedPaths);
    Q_INVOKABLE QString recoverAll();
    Q_INVOKABLE QString emptyTrash();
    // Deletes trashed items whose deletion date is older than `days`; returns how many.
    Q_INVOKABLE int purgeTrash(int days = 30);
    static int purgeTrashDir(const QString &filesDir, const QString &infoDir, const QDateTime &now, int days);
    Q_INVOKABLE bool trashHasDates() const;

    // [{id, name, path, icon, color}] user directories that exist, then removable media.
    Q_INVOKABLE QVariantList places() const;
    Q_INVOKABLE QVariantList externalLocations() const;

    Q_INVOKABLE QVariantList recents() const;                 // [{name, path, parentName, kind, icon, color, detail}]
    Q_INVOKABLE void addRecent(const QString &path);
    Q_INVOKABLE void clearRecents();
    Q_INVOKABLE void removeRecent(const QString &path);
    Q_INVOKABLE QVariantList favorites() const;
    Q_INVOKABLE bool isFavorite(const QString &path) const;
    Q_INVOKABLE void setFavorite(const QString &path, bool on);

    // Operations return "" on success or a user-readable error (first failure; the rest still run).
    Q_INVOKABLE QString makeFolder(const QString &parentDir, const QString &name);
    Q_INVOKABLE QString rename(const QString &path, const QString &newName);
    Q_INVOKABLE QString duplicate(const QStringList &paths);
    Q_INVOKABLE QString copy(const QStringList &paths, const QString &destDir);
    Q_INVOKABLE QString move(const QStringList &paths, const QString &destDir);
    Q_INVOKABLE QString trash(const QStringList &paths);
    Q_INVOKABLE QString deletePermanently(const QStringList &paths);

    Q_INVOKABLE QVariantMap fileInfo(const QString &path) const;
    Q_INVOKABLE QString kindOf(const QString &path) const;
    Q_INVOKABLE QString baseName(const QString &path) const;
    Q_INVOKABLE QString parentOf(const QString &path) const;
    Q_INVOKABLE QString displayPath(const QString &path) const;   // "~/Documents" style
    Q_INVOKABLE QUrl fileUrl(const QString &path) const;
    Q_INVOKABLE bool exists(const QString &path) const;
    Q_INVOKABLE QVariantMap readText(const QString &path, int maxBytes = 200000) const;   // {text, truncated, ok}

    // xdg-open (recorded in lastOpened and not started in mock mode). Returns false when nothing could be started.
    Q_INVOKABLE bool openExternally(const QString &path);

    // PDF preview (QtPdf when built with it).
    Q_INVOKABLE int pdfPageCount(const QString &path) const;
    Q_INVOKABLE QUrl pdfPage(const QString &path, int page, int width) const;
    // Without QtPdf: renders the first pages through pdfRenderer into the cache, asynchronously;
    // pdfRendered(path, [page image urls]) follows (an empty list when nothing could be rendered).
    // Returns false (and signals nothing) when there is no renderer.
    Q_INVOKABLE bool renderPdf(const QString &path, int width);

    // Test hooks.
    void setExternalRoots(const QStringList &roots) { m_externalRoots = roots; }
    void setDryRunOpen(bool on) { m_dryRunOpen = on; }
    void setCacheDir(const QString &dir) { m_cacheDir = dir; }

signals:
    void changed();
    void prefsChanged();
    void opened(const QString &path);
    void pdfRendered(const QString &path, const QVariantList &pages);
    void archiveFinished(const QString &result, bool ok, const QString &error);
    void busyChanged();
    void recentSearchesChanged();

private:
    void init(const QString &home, const QString &stateDir, const QString &trashDir);
    void seedMock();
    void seedMockTrash();
    void load();
    void save() const;
    void bump();
    void remap(const QString &from, const QString &to);   // a path was renamed/moved; to == "" means gone
    QString finishOps(const QStringList &errors);
    QString infoDir() const;
    void writeTrashInfo(const QString &original, const QString &trashed) const;
    QString recoverOne(const QString &trashed, QString *error);
    bool runArchiver(const QString &busyPath, const QString &workDir, const QString &program, const QStringList &args,
                     const QString &result);
    QDateTime m_now;
    QString m_archiver;
    QStringList m_busy;
    QList<QPair<QString, QString>> m_lastTrashed;   // (original, in trash)
    QHash<QString, qint64> m_recentTimes;           // opened files: when (ms)
    bool m_showExtensions = false;
    QStringList m_recentSearches;
    QSet<QString> m_recentsHidden;                  // "Remove from Recents" on a modified-file entry
    qint64 m_recentsClearedAt = 0;                  // "Clear Recents": nothing older shows again

    bool m_mock = false, m_dryRunOpen = false;
    std::unique_ptr<QTemporaryDir> m_tmp;
    QString m_home, m_stateDir, m_trashDir, m_lastOpened, m_cacheDir, m_pdfRenderer;
    QStringList m_recents, m_favorites, m_externalRoots;
    int m_revision = 0;
    QString m_viewMode = QStringLiteral("icons"), m_sortKey = QStringLiteral("name");
    bool m_ascending = true, m_showHidden = false;
};
