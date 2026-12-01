#pragma once
#include <QAbstractListModel>
#include <QDateTime>
#include <QFileSystemWatcher>
#include <QSet>
#include <QStringList>
#include <QTimer>
#include <QtQml/qqmlregistration.h>

// The content of one directory (or the recursive search results below it), sorted, filtered,
// with a multi-selection. Re-reads itself when the directory changes on disk.
class FolderModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QString path READ path WRITE setPath NOTIFY pathChanged)
    Q_PROPERTY(QString sortKey READ sortKey WRITE setSortKey NOTIFY sortChanged)      // name | date | size | kind
    Q_PROPERTY(bool ascending READ ascending WRITE setAscending NOTIFY sortChanged)
    Q_PROPERTY(bool showHidden READ showHidden WRITE setShowHidden NOTIFY showHiddenChanged)
    Q_PROPERTY(bool foldersOnly READ foldersOnly WRITE setFoldersOnly NOTIFY foldersOnlyChanged)
    Q_PROPERTY(QString filter READ filter WRITE setFilter NOTIFY filterChanged)       // name substring, searches subfolders
    Q_PROPERTY(int count READ count NOTIFY countChanged)
    Q_PROPERTY(int selectionCount READ selectionCount NOTIFY selectionChanged)
    Q_PROPERTY(bool truncated READ truncated NOTIFY countChanged)                     // search hit the result cap
    Q_PROPERTY(bool readable READ readable NOTIFY pathChanged)

public:
    enum Roles {
        NameRole = Qt::UserRole + 1, PathRole, IsDirRole, KindRole, IconRole, ColorRole, SizeRole,
        SizeTextRole, ModifiedTextRole, DetailRole, SelectedRole, HiddenRole, ParentRole
    };
    explicit FolderModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    QString path() const { return m_path; }
    void setPath(const QString &p);
    QString sortKey() const { return m_sortKey; }
    void setSortKey(const QString &k);
    bool ascending() const { return m_ascending; }
    void setAscending(bool a);
    bool showHidden() const { return m_showHidden; }
    void setShowHidden(bool s);
    bool foldersOnly() const { return m_foldersOnly; }
    void setFoldersOnly(bool f);
    QString filter() const { return m_filter; }
    void setFilter(const QString &f);
    int count() const { return int(m_entries.size()); }
    int selectionCount() const { return int(m_selected.size()); }
    bool truncated() const { return m_truncated; }
    bool readable() const { return m_readable; }

    Q_INVOKABLE void reload();
    Q_INVOKABLE QString pathAt(int row) const;
    Q_INVOKABLE QVariantMap get(int row) const;
    Q_INVOKABLE void toggleSelected(int row);
    Q_INVOKABLE void setSelected(int row, bool on);
    Q_INVOKABLE void selectAll();
    Q_INVOKABLE void clearSelection();
    Q_INVOKABLE QStringList selectedPaths() const;
    Q_INVOKABLE bool isSelected(const QString &path) const { return m_selected.contains(path); }

    static constexpr int kSearchCap = 400;

signals:
    void pathChanged();
    void sortChanged();
    void showHiddenChanged();
    void foldersOnlyChanged();
    void filterChanged();
    void countChanged();
    void selectionChanged();

private:
    struct Entry {
        QString name, path, parentDir, kind, detail;
        bool isDir = false, hidden = false;
        qint64 size = 0;
        QDateTime modified;
    };
    void rebuild();
    void scheduleReload();
    void sortEntries();

    QString m_path, m_sortKey = QStringLiteral("name"), m_filter;
    bool m_ascending = true, m_showHidden = false, m_foldersOnly = false, m_truncated = false, m_readable = true;
    QList<Entry> m_entries;
    QSet<QString> m_selected;
    QFileSystemWatcher m_watcher;
    QTimer m_reloadTimer;
};
