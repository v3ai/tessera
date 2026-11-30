// NoteStore - the notes database and the list model the UI shows.
//
// Storage ($XDG_DATA_HOME/tessera/notes):
//   <id>.md      the note body (markdown subset; first line is the title)
//   index.json   { "version": 1, "folders": [{id, name}],
//                  "notes": [{id, folder, pinned, created, modified, deleted}] }   (times: ms since epoch)
// The index is rebuilt from the .md files when it is missing or damaged, so a user can also
// drop plain markdown files into the directory. Everything is kept in memory (notes are small),
// every change is written through immediately (QSaveFile, atomic).
//
// As a list model it shows the notes of `folder` ("all", "trash" or a folder id) filtered by
// `searchText`, pinned first then newest first. The roles carry what rows and cards need.
// With TESSERA_MOCK=1 the default instance lives in a temporary directory seeded with
// deterministic notes and a frozen clock; it never touches the real data.
#pragma once

#include <QAbstractListModel>
#include <QDateTime>
#include <QDir>
#include <QList>
#include <QSet>
#include <QTemporaryDir>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>
#include <memory>

#include "noteops.h"

class NoteStore : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString rootPath READ rootPath WRITE setRootPath NOTIFY rootPathChanged)
    Q_PROPERTY(QString folder READ folder WRITE setFolder NOTIFY folderChanged)
    Q_PROPERTY(QString folderName READ folderName NOTIFY folderChanged)
    Q_PROPERTY(QString searchText READ searchText WRITE setSearchText NOTIFY searchTextChanged)
    Q_PROPERTY(QVariantList folders READ folders NOTIFY foldersChanged)
    Q_PROPERTY(int count READ count NOTIFY countChanged)
    Q_PROPERTY(bool mock READ mock CONSTANT)

public:
    enum Roles {
        IdRole = Qt::UserRole + 1,
        TitleRole,
        SnippetRole,
        PreviewRole,
        DateTextRole,
        PinnedRole,
        SectionRole,
        FolderIdRole,
        FolderNameRole,
        ModifiedRole,
    };

    explicit NoteStore(QObject *parent = nullptr);       // default location (or mock)
    explicit NoteStore(const QString &root, QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    QString rootPath() const { return m_root; }
    void setRootPath(const QString &path);
    QString folder() const { return m_filter; }
    void setFolder(const QString &id);
    QString folderName() const;
    QString searchText() const { return m_search; }
    void setSearchText(const QString &text);
    QVariantList folders() const;
    int count() const { return int(m_view.size()); }
    bool mock() const { return m_mock; }

    // Test hook: freeze the clock (ms since epoch); 0 = real time (mock mode: frozen by default).
    void setFixedNow(qint64 ms) { m_fixedNow = ms; }
    qint64 now() const;

    // ---- notes
    Q_INVOKABLE QString createNote(const QString &folderId = QString(), const QString &body = QString());
    Q_INVOKABLE bool contains(const QString &id) const;
    Q_INVOKABLE QString body(const QString &id) const;
    Q_INVOKABLE bool setBody(const QString &id, const QString &text);
    Q_INVOKABLE QVariantMap info(const QString &id) const; // {id,title,pinned,folder,folderName,created,modified,deleted,dateLong}
    Q_INVOKABLE void setPinned(const QString &id, bool pinned);
    Q_INVOKABLE void togglePinned(const QString &id);
    Q_INVOKABLE void moveToFolder(const QString &id, const QString &folderId);
    Q_INVOKABLE void trash(const QString &id);              // into Recently Deleted
    Q_INVOKABLE void restore(const QString &id);
    Q_INVOKABLE void remove(const QString &id);             // forever
    Q_INVOKABLE bool removeIfEmpty(const QString &id);      // drops a note nobody typed into
    Q_INVOKABLE void emptyTrash();
    Q_INVOKABLE int totalCount() const;                     // live notes in all folders
    Q_INVOKABLE QString nowLong() const;                    // "15 June 2026 at 12:00", for a note not saved yet

    // ---- folders
    Q_INVOKABLE QString createFolder(const QString &name);
    Q_INVOKABLE void renameFolder(const QString &id, const QString &name);
    Q_INVOKABLE void deleteFolder(const QString &id);       // its notes go to Recently Deleted
    Q_INVOKABLE int notesIn(const QString &folderId) const;

    // Mock mode only: wipe and re-seed the temporary directory (tests, screenshots).
    Q_INVOKABLE void resetMock();
    // Remembered list/gallery choice ("list" | "grid"), kept in <root>/view-mode.
    Q_INVOKABLE QString viewMode() const;
    Q_INVOKABLE void setViewMode(const QString &mode);
    // Re-read everything from disk (another process may have written).
    Q_INVOKABLE void reload();

    static constexpr auto DefaultFolder = "notes";

signals:
    void rootPathChanged();
    void folderChanged();
    void searchTextChanged();
    void foldersChanged();
    void countChanged();

private:
    struct Note {
        QString id;
        QString folder;
        QString body;
        QString title;
        QString snippet;
        QString preview;
        bool pinned = false;
        qint64 created = 0;
        qint64 modified = 0;
        qint64 deleted = 0; // 0 = live
    };
    struct Folder {
        QString id;
        QString name;
    };

    void init();
    void load();
    void seedMock();
    bool writeIndex() const;
    bool writeBody(const Note &n) const;
    void derive(Note &n) const;
    int indexOfNote(const QString &id) const;
    bool folderExists(const QString &id) const;
    void rebuild();
    QString dateText(qint64 ms) const;
    QString sectionFor(const Note &n) const;
    QString newId() const;

    QString m_root;
    QString m_filter = QStringLiteral("all");
    QString m_search;
    QList<Note> m_notes;
    QList<Folder> m_folders;
    QStringList m_view;            // ids of the notes shown, in order
    QHash<QString, int> m_index;   // id -> index in m_notes (rebuilt by rebuild())
    NoteOps m_ops;
    bool m_mock = false;
    qint64 m_fixedNow = 0;
    std::unique_ptr<QTemporaryDir> m_tmp;
};
