#include "foldermodel.h"

#include "fileops.h"

#include <QCollator>
#include <QDir>
#include <QDirIterator>
#include <QFileInfo>
#include <algorithm>

using namespace filesapp;

FolderModel::FolderModel(QObject *parent)
    : QAbstractListModel(parent)
{
    m_reloadTimer.setSingleShot(true);
    m_reloadTimer.setInterval(120);
    connect(&m_reloadTimer, &QTimer::timeout, this, &FolderModel::reload);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, &FolderModel::scheduleReload);
}

int FolderModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_entries.size());
}

QHash<int, QByteArray> FolderModel::roleNames() const
{
    return {{NameRole, "name"}, {PathRole, "path"}, {IsDirRole, "isDir"}, {KindRole, "kind"}, {IconRole, "iconName"},
            {ColorRole, "colorName"}, {SizeRole, "size"}, {SizeTextRole, "sizeText"}, {ModifiedTextRole, "modifiedText"},
            {DetailRole, "detail"}, {SelectedRole, "selected"}, {HiddenRole, "hidden"}, {ParentRole, "parentDir"}};
}

QVariant FolderModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_entries.size())
        return {};
    const Entry &e = m_entries.at(index.row());
    switch (role) {
    case NameRole: case Qt::DisplayRole: return e.name;
    case PathRole: return e.path;
    case IsDirRole: return e.isDir;
    case KindRole: return e.kind;
    case IconRole: return iconForKind(e.kind);
    case ColorRole: return colorForKind(e.kind);
    case SizeRole: return e.size;
    case SizeTextRole: return e.isDir ? QString() : formatSize(e.size);
    case ModifiedTextRole: return formatDate(e.modified);
    case DetailRole: return e.detail;
    case SelectedRole: return m_selected.contains(e.path);
    case HiddenRole: return e.hidden;
    case ParentRole: return e.parentDir;
    default: return {};
    }
}

void FolderModel::setPath(const QString &p)
{
    const QString clean = p.isEmpty() ? p : QDir::cleanPath(p);
    if (clean == m_path)
        return;
    if (!m_path.isEmpty())
        m_watcher.removePath(m_path);
    m_path = clean;
    m_selected.clear();
    if (!m_path.isEmpty())
        m_watcher.addPath(m_path);
    rebuild();
    emit pathChanged();
    emit selectionChanged();
}

void FolderModel::setSortKey(const QString &k)
{
    if (k == m_sortKey)
        return;
    m_sortKey = k;
    beginResetModel();
    sortEntries();
    endResetModel();
    emit sortChanged();
}

void FolderModel::setAscending(bool a)
{
    if (a == m_ascending)
        return;
    m_ascending = a;
    beginResetModel();
    sortEntries();
    endResetModel();
    emit sortChanged();
}

void FolderModel::setShowHidden(bool s)
{
    if (s == m_showHidden)
        return;
    m_showHidden = s;
    rebuild();
    emit showHiddenChanged();
}

void FolderModel::setFoldersOnly(bool f)
{
    if (f == m_foldersOnly)
        return;
    m_foldersOnly = f;
    rebuild();
    emit foldersOnlyChanged();
}

void FolderModel::setFilter(const QString &f)
{
    if (f == m_filter)
        return;
    m_filter = f;
    rebuild();
    emit filterChanged();
}

void FolderModel::reload()
{
    // Keep only selections that still exist.
    rebuild();
}

void FolderModel::scheduleReload()
{
    m_reloadTimer.start();
}

void FolderModel::sortEntries()
{
    QCollator coll;
    coll.setNumericMode(true);
    coll.setCaseSensitivity(Qt::CaseInsensitive);
    const bool asc = m_ascending;
    const QString key = m_sortKey;
    std::stable_sort(m_entries.begin(), m_entries.end(), [&](const Entry &a, const Entry &b) {
        if (a.isDir != b.isDir)
            return a.isDir;                      // folders always first
        int c = 0;
        if (key == QLatin1String("date")) {
            c = a.modified < b.modified ? -1 : (a.modified > b.modified ? 1 : 0);
        } else if (key == QLatin1String("size")) {
            c = a.size < b.size ? -1 : (a.size > b.size ? 1 : 0);
        } else if (key == QLatin1String("kind")) {
            c = QString::compare(a.kind, b.kind);
            if (c == 0)
                c = QString::compare(QFileInfo(a.name).suffix(), QFileInfo(b.name).suffix(), Qt::CaseInsensitive);
        }
        if (c == 0)
            c = coll.compare(a.name, b.name);
        return asc ? c < 0 : c > 0;
    });
}

void FolderModel::rebuild()
{
    beginResetModel();
    m_entries.clear();
    m_truncated = false;
    m_readable = true;
    if (!m_path.isEmpty()) {
        const QDir dir(m_path);
        m_readable = dir.exists() && QFileInfo(m_path).isReadable();
        QDir::Filters flt = QDir::AllEntries | QDir::NoDotAndDotDot;
        if (m_showHidden)
            flt |= QDir::Hidden;
        const bool search = !m_filter.trimmed().isEmpty();
        auto add = [&](const QFileInfo &fi) {
            Entry e;
            e.name = fi.fileName();
            e.path = fi.absoluteFilePath();
            e.parentDir = fi.absolutePath();
            e.isDir = fi.isDir();
            e.hidden = fi.isHidden();
            e.size = e.isDir ? 0 : fi.size();
            e.modified = fi.lastModified();
            e.kind = kindOf(e.path, e.isDir);
            if (search) {
                e.detail = QDir(m_path).relativeFilePath(e.parentDir);
                if (e.detail == QLatin1String("."))
                    e.detail = QDir(m_path).dirName();
            } else if (e.isDir) {
                const int n = int(QDir(e.path).entryList(QDir::AllEntries | QDir::NoDotAndDotDot | (m_showHidden ? QDir::Hidden : QDir::Filters())).size());
                e.detail = n == 1 ? QStringLiteral("1 item") : QStringLiteral("%1 items").arg(n);
            } else {
                e.detail = formatDate(e.modified) + QStringLiteral(" · ") + formatSize(e.size);
            }
            m_entries.append(e);
        };
        if (!m_readable) {
            // empty, reported through `readable`
        } else if (search) {
            const QString needle = m_filter.trimmed();
            QDirIterator it(m_path, flt, QDirIterator::Subdirectories);
            while (it.hasNext()) {
                it.next();
                const QFileInfo fi = it.fileInfo();
                if (!fi.fileName().contains(needle, Qt::CaseInsensitive))
                    continue;
                if (m_foldersOnly && !fi.isDir())
                    continue;
                if (m_entries.size() >= kSearchCap) {
                    m_truncated = true;
                    break;
                }
                add(fi);
            }
        } else {
            const auto list = dir.entryInfoList(flt);
            for (const QFileInfo &fi : list) {
                if (m_foldersOnly && !fi.isDir())
                    continue;
                add(fi);
            }
        }
        sortEntries();
    }
    // Drop selections of vanished entries.
    QSet<QString> alive;
    for (const Entry &e : std::as_const(m_entries))
        alive.insert(e.path);
    const int before = int(m_selected.size());
    m_selected.intersect(alive);
    endResetModel();
    emit countChanged();
    if (before != int(m_selected.size()))
        emit selectionChanged();
}

QString FolderModel::pathAt(int row) const
{
    return row >= 0 && row < m_entries.size() ? m_entries.at(row).path : QString();
}

QVariantMap FolderModel::get(int row) const
{
    QVariantMap m;
    if (row < 0 || row >= m_entries.size())
        return m;
    const auto names = roleNames();
    for (auto it = names.begin(); it != names.end(); ++it)
        m.insert(QString::fromUtf8(it.value()), data(index(row), it.key()));
    return m;
}

void FolderModel::setSelected(int row, bool on)
{
    if (row < 0 || row >= m_entries.size())
        return;
    const QString p = m_entries.at(row).path;
    if (on == m_selected.contains(p))
        return;
    if (on)
        m_selected.insert(p);
    else
        m_selected.remove(p);
    emit dataChanged(index(row), index(row), {SelectedRole});
    emit selectionChanged();
}

void FolderModel::toggleSelected(int row)
{
    if (row < 0 || row >= m_entries.size())
        return;
    setSelected(row, !m_selected.contains(m_entries.at(row).path));
}

void FolderModel::selectAll()
{
    for (const Entry &e : std::as_const(m_entries))
        m_selected.insert(e.path);
    if (!m_entries.isEmpty())
        emit dataChanged(index(0), index(int(m_entries.size()) - 1), {SelectedRole});
    emit selectionChanged();
}

void FolderModel::clearSelection()
{
    if (m_selected.isEmpty())
        return;
    m_selected.clear();
    if (!m_entries.isEmpty())
        emit dataChanged(index(0), index(int(m_entries.size()) - 1), {SelectedRole});
    emit selectionChanged();
}

QStringList FolderModel::selectedPaths() const
{
    QStringList out;
    for (const Entry &e : m_entries) {         // in display order
        if (m_selected.contains(e.path))
            out.append(e.path);
    }
    return out;
}
