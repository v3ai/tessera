// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QAbstractListModel>
#include <QStringList>
#include <QPointer>
#include <QtQml/qqmlregistration.h>

class Library;

// A filtered, chronologically ordered view onto the Library:
//   source "all" | "favorites" | "camera" | "album" (with albumId) | "deleted"
// Rows come in date order (oldest first, like a timeline that ends at "now"). When the library
// changes the model removes / inserts only the rows that differ, so open grids keep their scroll
// position and the viewer keeps its place.
class PhotoModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QString source READ source WRITE setSource NOTIFY sourceChanged)
    Q_PROPERTY(QString albumId READ albumId WRITE setAlbumId NOTIFY albumIdChanged)
    Q_PROPERTY(Library *library READ library WRITE setLibrary NOTIFY libraryChanged)
    Q_PROPERTY(int count READ rowCount NOTIFY countChanged)

public:
    enum Roles {
        PathRole = Qt::UserRole + 1,
        NameRole,
        DateRole,
        WidthRole,
        HeightRole,
        FavoriteRole,
        ThumbRole,
        ImageRole,
        EditedRole,
        CameraRole,
        DeletedAtRole,
        SectionRole, // "yyyy-MM"
    };
    Q_ENUM(Roles)

    explicit PhotoModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    Library *library() const { return m_lib; }
    void setLibrary(Library *lib);
    QString source() const { return m_source; }
    void setSource(const QString &s);
    QString albumId() const { return m_albumId; }
    void setAlbumId(const QString &id);

    Q_INVOKABLE QString pathAt(int row) const { return row >= 0 && row < m_paths.size() ? m_paths[row] : QString(); }
    Q_INVOKABLE int indexOf(const QString &path) const { return m_paths.indexOf(path); }
    Q_INVOKABLE QVariant get(int row, const QString &role) const;

Q_SIGNALS:
    void sourceChanged();
    void albumIdChanged();
    void countChanged();
    void libraryChanged();

private:
    void sync();
    QStringList computePaths() const;

    QString m_source = QStringLiteral("all");
    QString m_albumId;
    QStringList m_paths;
    QPointer<Library> m_lib;
};
