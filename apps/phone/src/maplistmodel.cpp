#include "maplistmodel.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QStandardPaths>

MapListModel::MapListModel(const QStringList &keys, QObject *parent)
    : QAbstractListModel(parent), m_keys(keys)
{
}

int MapListModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_rows.size());
}

QVariant MapListModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() >= m_rows.size())
        return {};
    const int k = role - Qt::UserRole - 1;
    if (k < 0 || k >= m_keys.size())
        return {};
    return m_rows.at(index.row()).toMap().value(m_keys.at(k));
}

QHash<int, QByteArray> MapListModel::roleNames() const
{
    QHash<int, QByteArray> r;
    for (int i = 0; i < m_keys.size(); ++i)
        r.insert(Qt::UserRole + 1 + i, m_keys.at(i).toUtf8());
    return r;
}

QVariantMap MapListModel::get(int row) const
{
    return row >= 0 && row < m_rows.size() ? m_rows.at(row).toMap() : QVariantMap();
}

void MapListModel::append(const QVariantMap &row)
{
    beginInsertRows({}, int(m_rows.size()), int(m_rows.size()));
    m_rows.append(row);
    endInsertRows();
    emit countChanged();
    save();
}

void MapListModel::prepend(const QVariantMap &row)
{
    beginInsertRows({}, 0, 0);
    m_rows.prepend(row);
    endInsertRows();
    emit countChanged();
    save();
}

void MapListModel::removeAt(int row)
{
    if (row < 0 || row >= m_rows.size())
        return;
    beginRemoveRows({}, row, row);
    m_rows.removeAt(row);
    endRemoveRows();
    emit countChanged();
    save();
}

void MapListModel::clear()
{
    if (m_rows.isEmpty())
        return;
    beginResetModel();
    m_rows.clear();
    endResetModel();
    emit countChanged();
    save();
}

void MapListModel::truncate(int n)
{
    if (n < 0 || m_rows.size() <= n)
        return;
    beginRemoveRows({}, n, int(m_rows.size()) - 1);
    m_rows.erase(m_rows.begin() + n, m_rows.end());
    endRemoveRows();
    emit countChanged();
    save();
}

void MapListModel::moveRow(int from, int to)
{
    if (from < 0 || from >= m_rows.size() || to < 0 || to >= m_rows.size() || from == to)
        return;
    beginMoveRows({}, from, from, {}, to > from ? to + 1 : to);
    m_rows.move(from, to);
    endMoveRows();
    save();
}

void MapListModel::setRow(int row, const QVariantMap &values)
{
    if (row < 0 || row >= m_rows.size())
        return;
    m_rows[row] = values;
    emit dataChanged(index(row), index(row));
    save();
}

void MapListModel::setRows(const QVariantList &rows)
{
    beginResetModel();
    m_rows = rows;
    endResetModel();
    emit countChanged();
    save();
}

void MapListModel::setStoragePath(const QString &path)
{
    if (path == m_path)
        return;
    m_path = path;
    if (!path.isEmpty()) {
        QFile f(path);
        if (f.open(QIODevice::ReadOnly)) {
            const QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
            if (!doc.isArray()) {
                // Unreadable: keep the bytes for the user instead of overwriting them on the next save.
                f.close();
                QFile::remove(path + QStringLiteral(".bad"));
                QFile::rename(path, path + QStringLiteral(".bad"));
            } else {
                beginResetModel();
                m_rows.clear();
                for (const QJsonValue &v : doc.array())
                    if (v.isObject())
                        m_rows.append(v.toObject().toVariantMap());
                endResetModel();
                emit countChanged();
                loaded();
            }
        }
    }
    emit storagePathChanged();
}

void MapListModel::save() const
{
    if (m_path.isEmpty())
        return;
    QDir().mkpath(QFileInfo(m_path).absolutePath());
    QSaveFile f(m_path);
    if (!f.open(QIODevice::WriteOnly))
        return;
    QJsonArray a;
    for (const QVariant &v : m_rows)
        a.append(QJsonObject::fromVariantMap(v.toMap()));
    f.write(QJsonDocument(a).toJson(QJsonDocument::Compact));
    f.commit();
}

QString MapListModel::defaultPath(const QString &fileName)
{
    if (qEnvironmentVariableIsSet("TESSERA_MOCK"))
        return {};
    return QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + '/' + fileName;
}
