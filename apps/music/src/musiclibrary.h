// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QFutureWatcher>
#include <QHash>
#include <QObject>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

// The music library: a scan of ~/Music (tags via TagReader), cached as an index in the app's
// data dir, plus playlists. Exposed to QML as the singleton `Library`.
//
// Shapes (QVariantMaps):
//   track   {id, path, url, title, artist, album, albumArtist, albumId, track, disc, year,
//            duration (ms), art (file url or ""), seed}
//   album   {id, title, artist, year, art, seed, trackCount, duration, initial, tracks: [track]}
//   artist  {id, name, initial, art, seed, albumCount, trackCount, albums: [album ids]}
//   playlist{id, name, trackIds: [id], count, duration}
// With TESSERA_MOCK=1 (or screenshot mode) the library is a deterministic fake collection and
// nothing touches the disk.
class MusicLibrary : public QObject
{
    Q_OBJECT
    QML_NAMED_ELEMENT(Library)
    QML_SINGLETON

    Q_PROPERTY(bool mock READ mock WRITE setMock NOTIFY changed)
    Q_PROPERTY(QString rootPath READ rootPath WRITE setRootPath NOTIFY rootPathChanged)
    Q_PROPERTY(QString dataDir READ dataDir WRITE setDataDir NOTIFY changed)
    Q_PROPERTY(bool scanning READ scanning NOTIFY scanningChanged)
    Q_PROPERTY(QVariantList tracks READ tracks NOTIFY changed)
    Q_PROPERTY(QVariantList albums READ albums NOTIFY changed)
    Q_PROPERTY(QVariantList artists READ artists NOTIFY changed)
    Q_PROPERTY(QVariantList playlists READ playlists NOTIFY playlistsChanged)
    Q_PROPERTY(int trackCount READ trackCount NOTIFY changed)
    // How many times a rescan was asked for (pull to refresh, Scan Again); counts in mock mode too.
    Q_PROPERTY(int rescanRequests READ rescanRequests NOTIFY rescanRequested)

public:
    explicit MusicLibrary(QObject *parent = nullptr);
    ~MusicLibrary() override;

    bool mock() const { return m_mock; }
    void setMock(bool on);
    QString rootPath() const { return m_root; }
    void setRootPath(const QString &p);
    QString dataDir() const { return m_dataDir; }
    void setDataDir(const QString &p);
    bool scanning() const { return m_scanning; }
    QVariantList tracks() const { return m_tracks; }
    QVariantList albums() const { return m_albums; }
    QVariantList artists() const { return m_artists; }
    QVariantList playlists() const { return m_playlists; }
    int trackCount() const { return m_tracks.size(); }
    int rescanRequests() const { return m_rescanRequests; }

    // Load the cached index (if any), then rescan in the background. Mock: loads the fake data.
    Q_INVOKABLE void load();
    Q_INVOKABLE void rescan();
    // Synchronous scan, for tests and first run tools.
    Q_INVOKABLE void scanNow();

    Q_INVOKABLE QVariantMap trackById(const QString &id) const;
    Q_INVOKABLE QVariantMap albumById(const QString &id) const;
    Q_INVOKABLE QVariantMap artistById(const QString &id) const;
    Q_INVOKABLE QVariantList albumsOfArtist(const QString &artistId) const;
    Q_INVOKABLE QVariantList tracksOfArtist(const QString &artistId) const;
    // {artists: [...], albums: [...], songs: [...]}; matches title/artist/album, case-insensitive.
    Q_INVOKABLE QVariantMap search(const QString &query) const;

    // Playlists
    Q_INVOKABLE QString createPlaylist(const QString &name, const QVariantList &trackIds = {});
    Q_INVOKABLE void renamePlaylist(const QString &id, const QString &name);
    Q_INVOKABLE void deletePlaylist(const QString &id);
    Q_INVOKABLE void addToPlaylist(const QString &id, const QString &trackId);
    Q_INVOKABLE void removeFromPlaylist(const QString &id, int index);
    Q_INVOKABLE void moveInPlaylist(const QString &id, int from, int to);
    Q_INVOKABLE QVariantMap playlistById(const QString &id) const;
    Q_INVOKABLE QVariantList playlistTracks(const QString &id) const;

    // "3:07" / "1:02:09"
    Q_INVOKABLE static QString formatDuration(qint64 ms);
    // "42 min" / "1 hr 5 min" for album footers
    Q_INVOKABLE static QString formatTotal(qint64 ms);

Q_SIGNALS:
    void rescanRequested();
    void changed();
    void rootPathChanged();
    void scanningChanged();
    void playlistsChanged();

private:
    struct ScanResult {
        QVariantList entries;       // raw per-file entries (see scanDir)
        QString error;
    };
    static ScanResult scanDir(const QString &root, const QString &dataDir, const QVariantList &cached);
    void applyEntries(const QVariantList &entries);
    void buildMock();
    void loadCache();
    void saveCache() const;
    void loadPlaylists();
    void savePlaylists() const;
    void updatePlaylist(QVariantMap &p) const;
    QString artDir() const;
    void finishScan();

    bool m_mock = false;
    bool m_scanning = false;
    int m_rescanRequests = 0;
    bool m_loaded = false;
    QString m_root;
    QString m_dataDir;
    QVariantList m_entries;          // raw index
    QVariantList m_tracks, m_albums, m_artists, m_playlists;
    QHash<QString, int> m_trackIndex, m_albumIndex, m_artistIndex;
    QFutureWatcher<ScanResult> m_watcher;
};
