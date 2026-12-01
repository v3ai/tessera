#pragma once
#include <QDateTime>
#include <QObject>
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
    // External PDF page renderer (poppler's pdftoppm) used when the app is built without QtPdf.
    // Default: TESSERA_FILES_PDFTOPPM, else pdftoppm from PATH (mock mode: only the variable).
    Q_PROPERTY(QString pdfRenderer READ pdfRenderer WRITE setPdfRenderer NOTIFY prefsChanged)
    Q_PROPERTY(QString lastOpened READ lastOpened NOTIFY opened)
    Q_PROPERTY(QString viewMode READ viewMode WRITE setViewMode NOTIFY prefsChanged)       // "list" | "icons"
    Q_PROPERTY(QString sortKey READ sortKey WRITE setSortKey NOTIFY prefsChanged)           // name | date | size | kind
    Q_PROPERTY(bool ascending READ ascending WRITE setAscending NOTIFY prefsChanged)
    Q_PROPERTY(bool showHidden READ showHidden WRITE setShowHidden NOTIFY prefsChanged)
    Q_PROPERTY(int revision READ revision NOTIFY changed)   // bumps on every mutation (re-evaluate bindings)

public:
    // Normal construction: reads the environment (TESSERA_MOCK, HOME, XDG_*).
    explicit FilesBackend(QObject *parent = nullptr);
    // Explicit: a home directory, a state file directory ("" = do not persist), a trash directory ("" = freedesktop trash).
    FilesBackend(const QString &home, const QString &stateDir, const QString &trashDir, QObject *parent = nullptr);

    bool mock() const { return m_mock; }
    QString home() const { return m_home; }
    QString trashPath() const;
    bool pdfSupported() const;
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

private:
    void init(const QString &home, const QString &stateDir, const QString &trashDir);
    void seedMock();
    void load();
    void save() const;
    void bump();
    void remap(const QString &from, const QString &to);   // a path was renamed/moved; to == "" means gone
    QString finishOps(const QStringList &errors);

    bool m_mock = false, m_dryRunOpen = false;
    std::unique_ptr<QTemporaryDir> m_tmp;
    QString m_home, m_stateDir, m_trashDir, m_lastOpened, m_cacheDir, m_pdfRenderer;
    QStringList m_recents, m_favorites, m_externalRoots;
    int m_revision = 0;
    QString m_viewMode = QStringLiteral("list"), m_sortKey = QStringLiteral("name");
    bool m_ascending = true, m_showHidden = false;
};
