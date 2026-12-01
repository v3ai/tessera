// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "photoedit.h"

#include <QDateTime>
#include <QHash>
#include <QObject>
#include <QSet>
#include <QSize>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class QFileSystemWatcher;
class QJSEngine;
class QQmlEngine;

struct Photo {
    QString path;      // absolute file path, or "mock:<n>"
    QString name;
    QDateTime date;
    QSize size;        // as stored (before EXIF rotation)
    qint64 bytes = 0;
    bool camera = false;
    QString origPath;  // deleted photos: where it came from
    QDateTime deletedAt;
};

struct Album {
    QString id;
    QString name;
    QStringList paths;
};

// The photo library: scans the picture folders, owns the small state file (favourites, albums,
// edits, Recently Deleted bookkeeping) and hands out image URLs. One instance per process
// (QML singleton `Library`); PhotoModel instances are filtered views onto it.
//
// Sources: $XDG_PICTURES_DIR (+ its Camera folder, where the Camera app saves), ~/Pictures, ~/DCIM.
// TESSERA_MOCK=1 swaps them for a deterministic painted library that never touches the disk.
class Library : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool mock READ mock NOTIFY configured)
    Q_PROPERTY(bool scanning READ scanning NOTIFY scanningChanged)
    Q_PROPERTY(bool ready READ ready NOTIFY changed)
    Q_PROPERTY(int count READ count NOTIFY changed)
    Q_PROPERTY(int favoritesCount READ favoritesCount NOTIFY changed)
    Q_PROPERTY(int deletedCount READ deletedCount NOTIFY changed)
    Q_PROPERTY(int cameraCount READ cameraCount NOTIFY changed)
    Q_PROPERTY(QVariantList years READ years NOTIFY changed)
    Q_PROPERTY(QVariantList months READ months NOTIFY changed)
    Q_PROPERTY(QVariantList albums READ albums NOTIFY changed)
    Q_PROPERTY(QStringList roots READ roots NOTIFY configured)
    Q_PROPERTY(QString cameraDir READ cameraDir NOTIFY configured)
    Q_PROPERTY(int revision READ revision NOTIFY changed)

public:
    ~Library() override;
    // QML gets its instance from create() (it registers the image provider and starts scanning);
    // the constructor is private so the engine cannot pick it instead. Tests use make().
    static Library *create(QQmlEngine *engine, QJSEngine *);
    static Library *make(QObject *parent = nullptr) { return new Library(parent); }

    // Replace the configuration (tests). Does not scan; call scanSync() or start().
    void configure(bool mock, const QStringList &roots, const QString &statePath, const QString &trashDir, const QString &cameraDir);
    // Normal startup: default configuration from the environment, state file, watcher, async scan.
    Q_INVOKABLE void start();
    Q_INVOKABLE void refresh();
    // Reload favourites, albums, edits and Recently Deleted from their source (the mock library
    // returns to its pristine state), then rescan.
    Q_INVOKABLE void reset();
    void scanSync(); // blocking scan + state load (tests)

    bool mock() const { return m_mock; }
    bool scanning() const { return m_scanning; }
    bool ready() const { return m_ready; }
    int count() const { return m_photos.size(); }
    int favoritesCount() const;
    int deletedCount() const { return m_deleted.size(); }
    int cameraCount() const;
    QVariantList years() const { return m_years; }
    QVariantList months() const { return m_months; }
    QVariantList albums() const { return m_albumList; }
    QStringList roots() const { return m_roots; }
    QString cameraDir() const { return m_cameraDir; }
    int revision() const { return m_revision; }

    // --- data for the models
    const QVector<Photo> &photos() const { return m_photos; }
    const QVector<Photo> &deleted() const { return m_deleted; }
    const Photo *find(const QString &path) const;
    const Photo *findDeleted(const QString &path) const;
    QStringList albumPaths(const QString &albumId) const;
    PhotoEdit editOf(const QString &path) const;

    Q_INVOKABLE bool isFavorite(const QString &path) const { return m_fav.contains(path); }
    Q_INVOKABLE QString thumbUrl(const QString &path) const;
    // Full picture (fits 2048 px when given as sourceSize); `forEditor` leaves the crop out.
    Q_INVOKABLE QString imageUrl(const QString &path, bool forEditor = false) const;
    Q_INVOKABLE QString previewUrl(const QString &path, int rotation, bool enhance) const;
    Q_INVOKABLE QVariantMap info(const QString &path) const;
    Q_INVOKABLE QString dayLabel(const QDateTime &when) const; // "Today", "Yesterday", "3 March 2024"
    Q_INVOKABLE QString timeLabel(const QDateTime &when) const;
    Q_INVOKABLE QString sizeText(qint64 bytes) const;
    Q_INVOKABLE int daysLeft(const QString &deletedPath) const; // days until Recently Deleted drops it

    // --- favourites
    Q_INVOKABLE void setFavorite(const QString &path, bool on);
    Q_INVOKABLE void setFavorites(const QStringList &paths, bool on);
    // --- albums
    Q_INVOKABLE QString createAlbum(const QString &name, const QStringList &paths = {});
    Q_INVOKABLE void renameAlbum(const QString &id, const QString &name);
    Q_INVOKABLE void deleteAlbum(const QString &id);
    Q_INVOKABLE void addToAlbum(const QString &id, const QStringList &paths);
    Q_INVOKABLE void removeFromAlbum(const QString &id, const QStringList &paths);
    Q_INVOKABLE QString albumName(const QString &id) const;
    // --- delete / recover
    Q_INVOKABLE int trash(const QStringList &paths);
    Q_INVOKABLE int restore(const QStringList &paths);
    Q_INVOKABLE int purge(const QStringList &paths);
    Q_INVOKABLE void emptyTrash();
    // Drops everything older than 30 days.
    Q_INVOKABLE int purgeExpired();
    // --- edits (non destructive)
    // Small UI preferences (grid columns, ...): QSettings in $XDG_CONFIG_HOME/tessera/photos.conf,
    // in memory only in mock mode (cleared by reset()).
    Q_INVOKABLE QVariant setting(const QString &key, const QVariant &fallback = {}) const;
    Q_INVOKABLE void setSetting(const QString &key, const QVariant &value);

    Q_INVOKABLE QVariantMap edit(const QString &path) const;
    Q_INVOKABLE void setEdit(const QString &path, int rotation, qreal x, qreal y, qreal w, qreal h, bool enhance);
    Q_INVOKABLE void revertEdit(const QString &path);
    Q_INVOKABLE QString editSpec(const QString &path) const;
    // The whole edit as a spec string (see photoedit.h); identity removes the edit.
    Q_INVOKABLE void setEditSpec(const QString &path, const QString &spec);
    Q_INVOKABLE QString normalizeSpec(const QString &spec) const;
    // Full-size image URL of `path` with the edit `spec` (editor previews).
    Q_INVOKABLE QString editUrl(const QString &path, const QString &spec) const;
    Q_INVOKABLE QString editThumbUrl(const QString &path, const QString &spec) const;

    QDateTime now() const;

Q_SIGNALS:
    void changed();          // anything the models show changed
    void configured();
    void scanningChanged();
    void operationFailed(const QString &message); // a move to/from Recently Deleted failed

private:
    explicit Library(QObject *parent);
    void rescan();
    void pruneMissing();
    void applyScan(int generation, const QVector<Photo> &photos);
    void loadState();
    void saveState();
    void rebuild();
    void touch();
    Photo makePhoto(const QString &path) const;
    QString uniqueIn(const QString &dir, const QString &name) const;
    void forget(const QString &path);
    static QVector<Photo> scanFolders(const QStringList &roots, const QString &cameraDir, const QString &skipDir);

    bool m_mock = false;
    bool m_configured = false;
    bool m_started = false;
    bool m_scanning = false;
    bool m_ready = false;
    int m_generation = 0;
    int m_revision = 0;
    QStringList m_roots;
    QString m_cameraDir;
    QString m_statePath;
    QString m_trashDir;
    QVector<Photo> m_photos;
    QHash<QString, int> m_index;
    QVector<Photo> m_deleted;
    QSet<QString> m_fav;
    QVector<Album> m_albums;
    QHash<QString, PhotoEdit> m_edits;
    QVariantMap m_mockSettings;
    QString settingsPath() const;
    QVariantList m_years, m_months, m_albumList;
    void syncWatches();
    QFileSystemWatcher *m_watcher = nullptr;
    QTimer m_rescan;
};
