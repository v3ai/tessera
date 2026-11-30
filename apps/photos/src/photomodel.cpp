// SPDX-License-Identifier: GPL-3.0-or-later
#include "photomodel.h"

#include "library.h"

#include <QSet>

PhotoModel::PhotoModel(QObject *parent) : QAbstractListModel(parent) {}

int PhotoModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : m_paths.size();
}

QHash<int, QByteArray> PhotoModel::roleNames() const
{
    return {
        {PathRole, "path"},         {NameRole, "name"},         {DateRole, "date"},       {WidthRole, "photoWidth"},
        {HeightRole, "photoHeight"}, {FavoriteRole, "favorite"}, {ThumbRole, "thumb"},     {ImageRole, "image"},
        {EditedRole, "edited"},     {CameraRole, "camera"},     {DeletedAtRole, "deletedAt"}, {SectionRole, "section"},
    };
}

QVariant PhotoModel::data(const QModelIndex &index, int role) const
{
    if (!m_lib || !index.isValid() || index.row() >= m_paths.size())
        return {};
    const QString &path = m_paths[index.row()];
    const bool deleted = m_source == QLatin1String("deleted");
    const Photo *p = deleted ? m_lib->findDeleted(path) : m_lib->find(path);
    if (!p)
        return {};
    switch (role) {
    case PathRole:
        return path;
    case NameRole:
        return p->name;
    case DateRole:
        return p->date;
    case WidthRole: {
        const QSize s = m_lib->editOf(path).resultSize(p->size);
        return s.width();
    }
    case HeightRole: {
        const QSize s = m_lib->editOf(path).resultSize(p->size);
        return s.height();
    }
    case FavoriteRole:
        return m_lib->isFavorite(deleted ? p->origPath : path);
    case ThumbRole:
        return m_lib->thumbUrl(path);
    case ImageRole:
        return m_lib->imageUrl(path);
    case EditedRole:
        return !m_lib->editOf(path).isIdentity();
    case CameraRole:
        return p->camera;
    case DeletedAtRole:
        return p->deletedAt;
    case SectionRole:
        return p->date.toString(QStringLiteral("yyyy-MM"));
    default:
        return {};
    }
}

QVariant PhotoModel::get(int row, const QString &role) const
{
    const auto names = roleNames();
    for (auto it = names.begin(); it != names.end(); ++it)
        if (it.value() == role.toUtf8())
            return data(index(row, 0), it.key());
    return {};
}

void PhotoModel::setLibrary(Library *lib)
{
    if (m_lib == lib)
        return;
    if (m_lib)
        disconnect(m_lib, nullptr, this, nullptr);
    m_lib = lib;
    if (lib)
        connect(lib, &Library::changed, this, &PhotoModel::sync);
    emit libraryChanged();
    sync();
}

void PhotoModel::setSource(const QString &s)
{
    if (m_source == s)
        return;
    m_source = s;
    emit sourceChanged();
    beginResetModel();
    m_paths = computePaths();
    endResetModel();
    emit countChanged();
}

void PhotoModel::setAlbumId(const QString &id)
{
    if (m_albumId == id)
        return;
    m_albumId = id;
    emit albumIdChanged();
    if (m_source == QLatin1String("album")) {
        beginResetModel();
        m_paths = computePaths();
        endResetModel();
        emit countChanged();
    }
}

QStringList PhotoModel::computePaths() const
{
    QStringList out;
    if (!m_lib)
        return out;
    if (m_source == QLatin1String("deleted")) {
        QVector<Photo> d = m_lib->deleted();
        std::sort(d.begin(), d.end(), [](const Photo &a, const Photo &b) { return a.deletedAt < b.deletedAt; });
        for (const Photo &p : std::as_const(d))
            out << p.path;
        return out;
    }
    QSet<QString> albumSet;
    const bool album = m_source == QLatin1String("album");
    if (album) {
        const QStringList ap = m_lib->albumPaths(m_albumId);
        albumSet = QSet<QString>(ap.begin(), ap.end());
    }
    for (const Photo &p : m_lib->photos()) {
        if (m_source == QLatin1String("favorites") && !m_lib->isFavorite(p.path))
            continue;
        if (m_source == QLatin1String("camera") && !p.camera)
            continue;
        if (album && !albumSet.contains(p.path))
            continue;
        out << p.path;
    }
    return out;
}

void PhotoModel::sync()
{
    const QStringList next = computePaths();
    const int before = m_paths.size();
    if (next != m_paths) {
        // Remove rows that vanished, then insert the new ones; both lists are in the same order.
        const QSet<QString> keep(next.begin(), next.end());
        for (int i = m_paths.size() - 1; i >= 0; --i) {
            if (!keep.contains(m_paths[i])) {
                int j = i;
                while (j > 0 && !keep.contains(m_paths[j - 1]))
                    --j;
                beginRemoveRows({}, j, i);
                for (int k = i; k >= j; --k)
                    m_paths.removeAt(k);
                endRemoveRows();
                i = j;
            }
        }
        const QSet<QString> have(m_paths.begin(), m_paths.end());
        int i = 0;
        while (i < next.size()) {
            if (i < m_paths.size() && m_paths[i] == next[i]) {
                ++i;
                continue;
            }
            int j = i;
            while (j < next.size() && !have.contains(next[j]))
                ++j;
            if (j == i) {
                // Order differs (should not happen): fall back to a reset.
                beginResetModel();
                m_paths = next;
                endResetModel();
                break;
            }
            beginInsertRows({}, i, j - 1);
            for (int k = i; k < j; ++k)
                m_paths.insert(k, next[k]);
            endInsertRows();
            i = j;
        }
    }
    if (!m_paths.isEmpty())
        emit dataChanged(index(0), index(m_paths.size() - 1),
                         {FavoriteRole, ThumbRole, ImageRole, EditedRole, WidthRole, HeightRole});
    if (before != m_paths.size())
        emit countChanged();
}
