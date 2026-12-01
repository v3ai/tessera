// SPDX-License-Identifier: GPL-3.0-or-later
#include "musiclibrary.h"
#include "kitcollation.h"

#include "tagreader.h"

#include <QCryptographicHash>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QStandardPaths>
#include <QUrl>
#include <QtConcurrent>
#include <algorithm>

namespace {

QString hashOf(const QString &s)
{
    return QString::fromLatin1(QCryptographicHash::hash(s.toUtf8(), QCryptographicHash::Sha1).toHex().left(16));
}

QString albumKeyOf(const QString &albumArtist, const QString &album)
{
    return hashOf(albumArtist.toLower() + QLatin1Char('|') + album.toLower());
}

QString sortKey(const QString &s)
{
    QString k = s.trimmed().toLower();
    if (k.startsWith(QLatin1String("the ")))
        k = k.mid(4);
    return k;
}

QString initialOf(const QString &name)
{
    const QString k = sortKey(name);
    if (k.isEmpty() || !k[0].isLetter())
        return QStringLiteral("#");
    return k.left(1).toUpper();
}

// Natural order without ICU (KitCollation): "Track 2" before "Track 10" also under C.UTF-8.
int compareText(const QString &a, const QString &b)
{
    return KitCollation::naturalCompare(sortKey(a), sortKey(b));
}

QString artFileFor(const QString &artDir, const QString &albumId)
{
    for (const char *ext : {"jpg", "png"}) {
        const QString p = artDir + QLatin1Char('/') + albumId + QLatin1Char('.') + QLatin1String(ext);
        if (QFileInfo::exists(p))
            return p;
    }
    return {};
}

} // namespace

MusicLibrary::MusicLibrary(QObject *parent)
    : QObject(parent)
{
    const QString env = qEnvironmentVariable("TESSERA_MOCK");
    m_mock = env == QLatin1String("1") || qEnvironmentVariableIsSet("TESSERA_APP_SHOT");
    m_root = QStandardPaths::writableLocation(QStandardPaths::MusicLocation);
    m_dataDir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    connect(&m_watcher, &QFutureWatcher<ScanResult>::finished, this, [this] {
        const ScanResult r = m_watcher.result();
        m_entries = r.entries;
        applyEntries(m_entries);
        saveCache();
        finishScan();
    });
}

MusicLibrary::~MusicLibrary()
{
    m_watcher.waitForFinished();
}

void MusicLibrary::setMock(bool on)
{
    if (m_mock == on)
        return;
    m_mock = on;
    m_loaded = false;
    Q_EMIT changed();
}

void MusicLibrary::setRootPath(const QString &p)
{
    if (m_root == p)
        return;
    m_root = p;
    Q_EMIT rootPathChanged();
}

void MusicLibrary::setDataDir(const QString &p)
{
    if (m_dataDir == p)
        return;
    m_dataDir = p;
    Q_EMIT changed();
}

QString MusicLibrary::artDir() const
{
    return m_dataDir + QStringLiteral("/art");
}

// ------------------------------------------------------------------ loading / scanning

void MusicLibrary::load()
{
    if (m_loaded)
        return;
    m_loaded = true;
    if (m_mock) {
        buildMock();
        return;
    }
    loadPlaylists();
    loadCache();
    if (!m_entries.isEmpty())
        applyEntries(m_entries);
    rescan();
}

void MusicLibrary::rescan()
{
    ++m_rescanRequests;
    emit rescanRequested();
    if (m_mock || m_scanning)
        return;
    if (!QFileInfo(m_root).isDir()) {
        // Nothing to scan: keep whatever the cache says (or empty).
        return;
    }
    m_scanning = true;
    Q_EMIT scanningChanged();
    m_watcher.setFuture(QtConcurrent::run(&MusicLibrary::scanDir, m_root, m_dataDir, m_entries));
}

void MusicLibrary::scanNow()
{
    if (m_mock) {
        buildMock();
        return;
    }
    m_watcher.waitForFinished();
    const ScanResult r = scanDir(m_root, m_dataDir, m_entries);
    m_entries = r.entries;
    applyEntries(m_entries);
    saveCache();
}

void MusicLibrary::finishScan()
{
    m_scanning = false;
    Q_EMIT scanningChanged();
}

MusicLibrary::ScanResult MusicLibrary::scanDir(const QString &root, const QString &dataDir, const QVariantList &cached)
{
    ScanResult res;
    QHash<QString, QVariantMap> old;
    for (const QVariant &v : cached) {
        const QVariantMap m = v.toMap();
        old.insert(m.value(QStringLiteral("path")).toString(), m);
    }
    const QString artDir = dataDir + QStringLiteral("/art");
    QDir().mkpath(artDir);

    QStringList files;
    QDirIterator it(root, QDir::Files | QDir::Readable, QDirIterator::Subdirectories | QDirIterator::FollowSymlinks);
    while (it.hasNext()) {
        const QString p = it.next();
        if (TagReader::isAudioFile(p))
            files << p;
    }
    files.sort();
    for (const QString &p : std::as_const(files)) {
        const QFileInfo fi(p);
        const auto o = old.constFind(p);
        if (o != old.constEnd() && o->value(QStringLiteral("size")).toLongLong() == fi.size()
            && o->value(QStringLiteral("mtime")).toLongLong() == fi.lastModified().toSecsSinceEpoch()) {
            res.entries << *o;
            continue;
        }
        TagInfo t = TagReader::read(p);
        const QString albumArtist = t.albumArtist.isEmpty() ? t.artist : t.albumArtist;
        const QString albumId = albumKeyOf(albumArtist, t.album);
        if (!t.cover.isEmpty() && artFileFor(artDir, albumId).isEmpty()) {
            const bool png = t.coverMime.contains(QLatin1String("png"));
            QSaveFile out(artDir + QLatin1Char('/') + albumId + (png ? QStringLiteral(".png") : QStringLiteral(".jpg")));
            if (out.open(QIODevice::WriteOnly)) {
                out.write(t.cover);
                out.commit();
            }
        }
        QVariantMap e;
        e[QStringLiteral("path")] = p;
        e[QStringLiteral("size")] = fi.size();
        e[QStringLiteral("mtime")] = fi.lastModified().toSecsSinceEpoch();
        e[QStringLiteral("title")] = t.title;
        e[QStringLiteral("artist")] = t.artist;
        e[QStringLiteral("album")] = t.album;
        e[QStringLiteral("albumArtist")] = t.albumArtist;
        e[QStringLiteral("track")] = t.track;
        e[QStringLiteral("disc")] = t.disc;
        e[QStringLiteral("year")] = t.year;
        e[QStringLiteral("duration")] = t.durationMs;
        res.entries << e;
    }
    return res;
}

void MusicLibrary::loadCache()
{
    QFile f(m_dataDir + QStringLiteral("/index.json"));
    if (!f.open(QIODevice::ReadOnly))
        return;
    const QJsonObject o = QJsonDocument::fromJson(f.readAll()).object();
    if (o.value(QStringLiteral("version")).toInt() != 1)
        return;
    m_entries = o.value(QStringLiteral("files")).toArray().toVariantList();
}

void MusicLibrary::saveCache() const
{
    QDir().mkpath(m_dataDir);
    QSaveFile f(m_dataDir + QStringLiteral("/index.json"));
    if (!f.open(QIODevice::WriteOnly))
        return;
    QJsonObject o;
    o[QStringLiteral("version")] = 1;
    o[QStringLiteral("files")] = QJsonArray::fromVariantList(m_entries);
    f.write(QJsonDocument(o).toJson(QJsonDocument::Compact));
    f.commit();
}

// ------------------------------------------------------------------ model building

void MusicLibrary::applyEntries(const QVariantList &entries)
{
    QList<QVariantMap> tracks;
    tracks.reserve(entries.size());
    for (const QVariant &v : entries) {
        const QVariantMap e = v.toMap();
        const QString path = e.value(QStringLiteral("path")).toString();
        if (!m_mock && !QFileInfo::exists(path))
            continue;
        const QString artist = e.value(QStringLiteral("artist")).toString();
        const QString album = e.value(QStringLiteral("album")).toString();
        QString albumArtist = e.value(QStringLiteral("albumArtist")).toString();
        if (albumArtist.isEmpty())
            albumArtist = artist;
        const QString albumId = albumKeyOf(albumArtist, album);
        const QString art = m_mock ? QString() : artFileFor(artDir(), albumId);
        QVariantMap t;
        t[QStringLiteral("id")] = hashOf(path);
        t[QStringLiteral("path")] = path;
        t[QStringLiteral("url")] = m_mock ? QString() : QUrl::fromLocalFile(path).toString();
        t[QStringLiteral("title")] = e.value(QStringLiteral("title"));
        t[QStringLiteral("artist")] = artist;
        t[QStringLiteral("album")] = album;
        t[QStringLiteral("albumArtist")] = albumArtist;
        t[QStringLiteral("albumId")] = albumId;
        t[QStringLiteral("track")] = e.value(QStringLiteral("track"));
        t[QStringLiteral("disc")] = e.value(QStringLiteral("disc"));
        t[QStringLiteral("year")] = e.value(QStringLiteral("year"));
        t[QStringLiteral("duration")] = e.value(QStringLiteral("duration"));
        t[QStringLiteral("art")] = art.isEmpty() ? QString() : QUrl::fromLocalFile(art).toString();
        t[QStringLiteral("seed")] = albumId;
        tracks << t;
    }
    // Songs: title order.
    std::stable_sort(tracks.begin(), tracks.end(), [](const QVariantMap &a, const QVariantMap &b) {
        return compareText(a.value(QStringLiteral("title")).toString(), b.value(QStringLiteral("title")).toString()) < 0;
    });
    m_tracks.clear();
    m_trackIndex.clear();
    for (const QVariantMap &t : std::as_const(tracks)) {
        QVariantMap s = t;
        s[QStringLiteral("initial")] = initialOf(t.value(QStringLiteral("title")).toString());
        m_trackIndex.insert(s.value(QStringLiteral("id")).toString(), m_tracks.size());
        m_tracks << s;
    }

    // Albums.
    QHash<QString, QVariantList> byAlbum;
    QStringList albumOrder;
    for (const QVariant &v : std::as_const(m_tracks)) {
        const QVariantMap t = v.toMap();
        const QString id = t.value(QStringLiteral("albumId")).toString();
        if (!byAlbum.contains(id))
            albumOrder << id;
        byAlbum[id] << t;
    }
    QList<QVariantMap> albums;
    for (const QString &id : std::as_const(albumOrder)) {
        QVariantList ts = byAlbum.value(id);
        std::stable_sort(ts.begin(), ts.end(), [](const QVariant &a, const QVariant &b) {
            const QVariantMap x = a.toMap(), y = b.toMap();
            const int dx = x.value(QStringLiteral("disc")).toInt(), dy = y.value(QStringLiteral("disc")).toInt();
            if (dx != dy)
                return dx < dy;
            const int tx = x.value(QStringLiteral("track")).toInt(), ty = y.value(QStringLiteral("track")).toInt();
            if (tx != ty)
                return tx < ty;
            return compareText(x.value(QStringLiteral("title")).toString(), y.value(QStringLiteral("title")).toString()) < 0;
        });
        const QVariantMap first = ts.first().toMap();
        qint64 dur = 0;
        int year = 0;
        QString art;
        for (const QVariant &v : std::as_const(ts)) {
            const QVariantMap t = v.toMap();
            dur += t.value(QStringLiteral("duration")).toLongLong();
            year = std::max(year, t.value(QStringLiteral("year")).toInt());
            if (art.isEmpty())
                art = t.value(QStringLiteral("art")).toString();
        }
        QVariantMap a;
        a[QStringLiteral("id")] = id;
        a[QStringLiteral("title")] = first.value(QStringLiteral("album"));
        a[QStringLiteral("artist")] = first.value(QStringLiteral("albumArtist"));
        a[QStringLiteral("year")] = year;
        a[QStringLiteral("art")] = art;
        a[QStringLiteral("seed")] = id;
        a[QStringLiteral("trackCount")] = ts.size();
        a[QStringLiteral("duration")] = dur;
        a[QStringLiteral("initial")] = initialOf(first.value(QStringLiteral("album")).toString());
        a[QStringLiteral("tracks")] = ts;
        albums << a;
    }
    std::stable_sort(albums.begin(), albums.end(), [](const QVariantMap &a, const QVariantMap &b) {
        return compareText(a.value(QStringLiteral("title")).toString(), b.value(QStringLiteral("title")).toString()) < 0;
    });
    m_albums.clear();
    m_albumIndex.clear();
    for (const QVariantMap &a : std::as_const(albums)) {
        m_albumIndex.insert(a.value(QStringLiteral("id")).toString(), m_albums.size());
        m_albums << a;
    }

    // Artists (by album artist).
    QHash<QString, QVariantList> albumsByArtist;
    QStringList artistNames;
    for (const QVariantMap &a : std::as_const(albums)) {
        const QString n = a.value(QStringLiteral("artist")).toString();
        if (!albumsByArtist.contains(n))
            artistNames << n;
        albumsByArtist[n] << a;
    }
    std::stable_sort(artistNames.begin(), artistNames.end(), [](const QString &a, const QString &b) { return compareText(a, b) < 0; });
    m_artists.clear();
    m_artistIndex.clear();
    for (const QString &n : std::as_const(artistNames)) {
        const QVariantList al = albumsByArtist.value(n);
        QVariantList ids;
        int count = 0;
        QString art, seed;
        for (const QVariant &v : al) {
            const QVariantMap a = v.toMap();
            ids << a.value(QStringLiteral("id"));
            count += a.value(QStringLiteral("trackCount")).toInt();
            if (art.isEmpty())
                art = a.value(QStringLiteral("art")).toString();
            if (seed.isEmpty())
                seed = a.value(QStringLiteral("seed")).toString();
        }
        QVariantMap ar;
        ar[QStringLiteral("id")] = n;
        ar[QStringLiteral("name")] = n;
        ar[QStringLiteral("initial")] = initialOf(n);
        ar[QStringLiteral("art")] = art;
        ar[QStringLiteral("seed")] = seed;
        ar[QStringLiteral("albumCount")] = al.size();
        ar[QStringLiteral("trackCount")] = count;
        ar[QStringLiteral("albums")] = ids;
        m_artistIndex.insert(n, m_artists.size());
        m_artists << ar;
    }
    for (int i = 0; i < m_playlists.size(); ++i) {
        QVariantMap p = m_playlists[i].toMap();
        updatePlaylist(p);
        m_playlists[i] = p;
    }
    Q_EMIT changed();
    Q_EMIT playlistsChanged();
}

// ------------------------------------------------------------------ lookups

QVariantMap MusicLibrary::trackById(const QString &id) const
{
    const auto it = m_trackIndex.constFind(id);
    return it == m_trackIndex.constEnd() ? QVariantMap() : m_tracks.at(*it).toMap();
}

QVariantMap MusicLibrary::albumById(const QString &id) const
{
    const auto it = m_albumIndex.constFind(id);
    return it == m_albumIndex.constEnd() ? QVariantMap() : m_albums.at(*it).toMap();
}

QVariantMap MusicLibrary::artistById(const QString &id) const
{
    const auto it = m_artistIndex.constFind(id);
    return it == m_artistIndex.constEnd() ? QVariantMap() : m_artists.at(*it).toMap();
}

QVariantList MusicLibrary::albumsOfArtist(const QString &artistId) const
{
    QVariantList out;
    const QVariantList ids = artistById(artistId).value(QStringLiteral("albums")).toList();
    for (const QVariant &id : ids)
        out << albumById(id.toString());
    std::stable_sort(out.begin(), out.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value(QStringLiteral("year")).toInt() > b.toMap().value(QStringLiteral("year")).toInt();
    });
    return out;
}

QVariantList MusicLibrary::tracksOfArtist(const QString &artistId) const
{
    QVariantList out;
    for (const QVariant &a : albumsOfArtist(artistId))
        out += a.toMap().value(QStringLiteral("tracks")).toList();
    return out;
}

QVariantMap MusicLibrary::search(const QString &query) const
{
    QVariantMap res;
    QVariantList artists, albums, songs;
    const QString q = query.trimmed();
    if (!q.isEmpty()) {
        auto has = [&q](const QVariantMap &m, std::initializer_list<const char *> keys) {
            for (const char *k : keys)
                if (m.value(QLatin1String(k)).toString().contains(q, Qt::CaseInsensitive))
                    return true;
            return false;
        };
        for (const QVariant &v : m_artists)
            if (has(v.toMap(), {"name"}))
                artists << v;
        for (const QVariant &v : m_albums)
            if (has(v.toMap(), {"title", "artist"}))
                albums << v;
        for (const QVariant &v : m_tracks) {
            if (has(v.toMap(), {"title", "artist", "album"}))
                songs << v;
            if (songs.size() >= 200)
                break;
        }
    }
    res[QStringLiteral("artists")] = artists;
    res[QStringLiteral("albums")] = albums;
    res[QStringLiteral("songs")] = songs;
    return res;
}

// ------------------------------------------------------------------ playlists

void MusicLibrary::updatePlaylist(QVariantMap &p) const
{
    QVariantList ids;
    qint64 dur = 0;
    for (const QVariant &id : p.value(QStringLiteral("trackIds")).toList()) {
        const QVariantMap t = trackById(id.toString());
        if (t.isEmpty())
            continue;
        ids << id;
        dur += t.value(QStringLiteral("duration")).toLongLong();
    }
    // keep ids of tracks that vanished only while the library is empty (not loaded yet)
    if (!m_tracks.isEmpty())
        p[QStringLiteral("trackIds")] = ids;
    p[QStringLiteral("count")] = p.value(QStringLiteral("trackIds")).toList().size();
    p[QStringLiteral("duration")] = dur;
}

void MusicLibrary::loadPlaylists()
{
    QFile f(m_dataDir + QStringLiteral("/playlists.json"));
    if (!f.open(QIODevice::ReadOnly))
        return;
    m_playlists = QJsonDocument::fromJson(f.readAll()).object().value(QStringLiteral("playlists")).toArray().toVariantList();
    for (int i = 0; i < m_playlists.size(); ++i) {
        QVariantMap p = m_playlists[i].toMap();
        updatePlaylist(p);
        m_playlists[i] = p;
    }
    Q_EMIT playlistsChanged();
}

void MusicLibrary::savePlaylists() const
{
    if (m_mock)
        return;
    QDir().mkpath(m_dataDir);
    QSaveFile f(m_dataDir + QStringLiteral("/playlists.json"));
    if (!f.open(QIODevice::WriteOnly))
        return;
    QJsonArray arr;
    for (const QVariant &v : m_playlists) {
        const QVariantMap p = v.toMap();
        QJsonObject o;
        o[QStringLiteral("id")] = p.value(QStringLiteral("id")).toString();
        o[QStringLiteral("name")] = p.value(QStringLiteral("name")).toString();
        o[QStringLiteral("trackIds")] = QJsonArray::fromVariantList(p.value(QStringLiteral("trackIds")).toList());
        arr << o;
    }
    QJsonObject root;
    root[QStringLiteral("playlists")] = arr;
    f.write(QJsonDocument(root).toJson(QJsonDocument::Compact));
    f.commit();
}

QString MusicLibrary::createPlaylist(const QString &name, const QVariantList &trackIds)
{
    QString n = name.trimmed();
    if (n.isEmpty())
        n = QStringLiteral("New Playlist");
    QVariantMap p;
    const QString id = hashOf(n + QString::number(m_mock ? 0 : QDateTime::currentMSecsSinceEpoch()) + QString::number(m_playlists.size()));
    p[QStringLiteral("id")] = id;
    p[QStringLiteral("name")] = n;
    p[QStringLiteral("trackIds")] = trackIds;
    updatePlaylist(p);
    m_playlists << p;
    savePlaylists();
    Q_EMIT playlistsChanged();
    return id;
}

QVariantMap MusicLibrary::playlistById(const QString &id) const
{
    for (const QVariant &v : m_playlists)
        if (v.toMap().value(QStringLiteral("id")).toString() == id)
            return v.toMap();
    return {};
}

namespace {
int playlistIndex(const QVariantList &l, const QString &id)
{
    for (int i = 0; i < l.size(); ++i)
        if (l[i].toMap().value(QStringLiteral("id")).toString() == id)
            return i;
    return -1;
}
}

void MusicLibrary::renamePlaylist(const QString &id, const QString &name)
{
    const int i = playlistIndex(m_playlists, id);
    if (i < 0 || name.trimmed().isEmpty())
        return;
    QVariantMap p = m_playlists[i].toMap();
    p[QStringLiteral("name")] = name.trimmed();
    m_playlists[i] = p;
    savePlaylists();
    Q_EMIT playlistsChanged();
}

void MusicLibrary::deletePlaylist(const QString &id)
{
    const int i = playlistIndex(m_playlists, id);
    if (i < 0)
        return;
    m_playlists.removeAt(i);
    savePlaylists();
    Q_EMIT playlistsChanged();
}

void MusicLibrary::addToPlaylist(const QString &id, const QString &trackId)
{
    const int i = playlistIndex(m_playlists, id);
    if (i < 0 || trackById(trackId).isEmpty())
        return;
    QVariantMap p = m_playlists[i].toMap();
    QVariantList ids = p.value(QStringLiteral("trackIds")).toList();
    ids << trackId;
    p[QStringLiteral("trackIds")] = ids;
    updatePlaylist(p);
    m_playlists[i] = p;
    savePlaylists();
    Q_EMIT playlistsChanged();
}

void MusicLibrary::removeFromPlaylist(const QString &id, int index)
{
    const int i = playlistIndex(m_playlists, id);
    if (i < 0)
        return;
    QVariantMap p = m_playlists[i].toMap();
    QVariantList ids = p.value(QStringLiteral("trackIds")).toList();
    if (index < 0 || index >= ids.size())
        return;
    ids.removeAt(index);
    p[QStringLiteral("trackIds")] = ids;
    updatePlaylist(p);
    m_playlists[i] = p;
    savePlaylists();
    Q_EMIT playlistsChanged();
}

void MusicLibrary::moveInPlaylist(const QString &id, int from, int to)
{
    const int i = playlistIndex(m_playlists, id);
    if (i < 0)
        return;
    QVariantMap p = m_playlists[i].toMap();
    QVariantList ids = p.value(QStringLiteral("trackIds")).toList();
    if (from < 0 || from >= ids.size() || to < 0 || to >= ids.size())
        return;
    ids.move(from, to);
    p[QStringLiteral("trackIds")] = ids;
    m_playlists[i] = p;
    savePlaylists();
    Q_EMIT playlistsChanged();
}

QVariantList MusicLibrary::playlistTracks(const QString &id) const
{
    QVariantList out;
    for (const QVariant &tid : playlistById(id).value(QStringLiteral("trackIds")).toList()) {
        const QVariantMap t = trackById(tid.toString());
        if (!t.isEmpty())
            out << t;
    }
    return out;
}

// ------------------------------------------------------------------ formatting

QString MusicLibrary::formatDuration(qint64 ms)
{
    const qint64 s = std::max<qint64>(0, ms) / 1000;
    const qint64 h = s / 3600, m = (s / 60) % 60, sec = s % 60;
    if (h > 0)
        return QStringLiteral("%1:%2:%3").arg(h).arg(m, 2, 10, QLatin1Char('0')).arg(sec, 2, 10, QLatin1Char('0'));
    return QStringLiteral("%1:%2").arg(m).arg(sec, 2, 10, QLatin1Char('0'));
}

QString MusicLibrary::formatTotal(qint64 ms)
{
    const qint64 mins = (std::max<qint64>(0, ms) + 30000) / 60000;
    if (mins >= 60)
        return mins % 60 == 0 ? QStringLiteral("%1 hr").arg(mins / 60) : QStringLiteral("%1 hr %2 min").arg(mins / 60).arg(mins % 60);
    return QStringLiteral("%1 min").arg(std::max<qint64>(1, mins));
}

// ------------------------------------------------------------------ mock data

void MusicLibrary::buildMock()
{
    struct Album {
        const char *artist;
        const char *title;
        int year;
        std::initializer_list<const char *> songs;
    };
    static const Album kAlbums[] = {
        {"Lumen Parade", "Night Transit", 2021, {"Platform Nine", "Neon Receipts", "Last Train Home", "Glass Corridor", "Velvet Signal", "Midnight Ticket", "Skyline Static", "Terminus"}},
        {"Lumen Parade", "Paper Satellites", 2023, {"Orbit Fold", "Origami Sky", "Static Lullaby", "Thin Atmosphere", "Signal Garden", "Glide Path"}},
        {"Okonkwo & Vale", "Harbor Lights", 2019, {"Tidewater", "Slack Rope", "Lantern Row", "Salt Wind", "The Long Quay", "Foghorn Waltz", "Morning Haul"}},
        {"Okonkwo & Vale", "Slow Weather", 2022, {"Low Pressure", "Rain Shadow", "Cloud Atlas", "Warm Front", "Clearing"}},
        {"The Quiet Meridian", "Field Recordings", 2018, {"Dry Creek", "Crows at Dusk", "Mile Marker", "Barn Light", "Gravel Road", "Wheat"}},
        {"Mira Solano", "Salt and Citrus", 2020, {"Lemon Season", "Coastal Drive", "Sunburn", "Open Windows", "Pomelo", "Late Lunch", "Tangerine Hour", "Siesta"}},
        {"Mira Solano", "Afterglow Sessions", 2024, {"Embers", "Golden Hour", "Amber Room", "Slow Fade", "Dusk Chorus"}},
        {"Static Garden", "Moss Theory", 2017, {"Fern Logic", "Root Network", "Lichen", "Understory", "Spore Print", "Canopy"}},
    };
    m_tracks.clear();
    m_trackIndex.clear();
    QVariantList entries;
    int albumNo = 0;
    // TESSERA_MOCK_SCALE=N (performance runs): the albums N times over ("Night Transit 2", ...).
    const int scale = std::max(1, qEnvironmentVariableIntValue("TESSERA_MOCK_SCALE"));
    for (int k = 1; k <= scale; ++k)
    for (const Album &al : kAlbums) {
        const QString albumTitle = k == 1 ? QString::fromLatin1(al.title) : QStringLiteral("%1 %2").arg(QLatin1String(al.title)).arg(k);
        const QString suffix = k == 1 ? QString() : QStringLiteral(" %1").arg(k);
        int n = 0;
        for (const char *song : al.songs) {
            ++n;
            QVariantMap e;
            const QString path = QStringLiteral("/mock/%1/%2/%3.flac").arg(QLatin1String(al.artist), albumTitle, QLatin1String(song));
            e[QStringLiteral("path")] = path;
            e[QStringLiteral("title")] = QString::fromLatin1(song) + suffix;
            e[QStringLiteral("artist")] = QLatin1String(al.artist);
            e[QStringLiteral("album")] = albumTitle;
            e[QStringLiteral("albumArtist")] = QLatin1String(al.artist);
            e[QStringLiteral("track")] = n;
            e[QStringLiteral("disc")] = 1;
            e[QStringLiteral("year")] = al.year;
            e[QStringLiteral("duration")] = qint64(140000 + ((n * 37 + albumNo * 53) % 150) * 1000);
            entries << e;
        }
        ++albumNo;
    }
    m_entries = entries;
    m_playlists.clear();
    applyEntries(entries);
    // Two starter playlists.
    auto pick = [this](std::initializer_list<const char *> titles) {
        QVariantList ids;
        for (const char *title : titles)
            for (const QVariant &v : std::as_const(m_tracks))
                if (v.toMap().value(QStringLiteral("title")).toString() == QLatin1String(title)) {
                    ids << v.toMap().value(QStringLiteral("id"));
                    break;
                }
        return ids;
    };
    createPlaylist(QStringLiteral("Morning Drive"), pick({"Coastal Drive", "Golden Hour", "Open Windows", "Gravel Road", "Lemon Season", "Warm Front"}));
    createPlaylist(QStringLiteral("Late Night"), pick({"Midnight Ticket", "Velvet Signal", "Static Lullaby", "Slow Fade", "Terminus"}));
    Q_EMIT changed();
}
