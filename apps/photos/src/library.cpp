// SPDX-License-Identifier: GPL-3.0-or-later
#include "library.h"

#include "mockdata.h"
#include "photoimageprovider.h"

#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QFileSystemWatcher>
#include <QImageReader>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QPointer>
#include <QQmlEngine>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSettings>
#include <QStandardPaths>
#include <QThreadPool>
#include <algorithm>

namespace {

constexpr int kTrashDays = 30;

bool wantMock()
{
    const QString v = qEnvironmentVariable("TESSERA_MOCK");
    if (v == QLatin1String("0"))
        return false;     // explicit opt-out (screenshots of a real folder: TESSERA_MOCK=0 TESSERA_PHOTOS_DIRS=...)
    return v == QLatin1String("1") || qEnvironmentVariableIsSet("TESSERA_APP_SHOT");
}

QStringList imageFilters()
{
    QStringList f;
    for (const QByteArray &fmt : QImageReader::supportedImageFormats()) {
        // Skip formats nobody photographs with (and that are slow to probe).
        if (fmt == "svg" || fmt == "svgz" || fmt == "ico" || fmt == "icns" || fmt == "xpm" || fmt == "xbm" || fmt == "pbm" || fmt == "pgm"
            || fmt == "ppm" || fmt == "cur" || fmt == "wbmp" || fmt == "tga")
            continue;
        f << QStringLiteral("*.") + QString::fromLatin1(fmt);
    }
    return f;
}

QDateTime dateFromName(const QString &name)
{
    static const QRegularExpression re(QStringLiteral("(20\\d{2}|19\\d{2})[-_]?(\\d{2})[-_]?(\\d{2})[-_ T]?(\\d{2})[-_.:]?(\\d{2})[-_.:]?(\\d{2})"));
    const auto m = re.match(name);
    if (m.hasMatch()) {
        const QDateTime d(QDate(m.captured(1).toInt(), m.captured(2).toInt(), m.captured(3).toInt()),
                          QTime(m.captured(4).toInt(), m.captured(5).toInt(), m.captured(6).toInt()));
        if (d.isValid())
            return d;
    }
    return {};
}

bool lessPhoto(const Photo &a, const Photo &b)
{
    return a.date != b.date ? a.date < b.date : a.path < b.path;
}

bool moveFile(const QString &from, const QString &to)
{
    QDir().mkpath(QFileInfo(to).absolutePath());
    if (QFile::rename(from, to))
        return true;
    if (!QFile::copy(from, to)) {
        QFile::remove(to); // never leave a half-written destination
        return false;
    }
    if (!QFile::remove(from)) {
        QFile::remove(to); // source stays authoritative; avoid a duplicate
        return false;
    }
    return true;
}

} // namespace

Library::Library(QObject *parent) : QObject(parent)
{
    m_rescan.setSingleShot(true);
    m_rescan.setInterval(900);
    connect(&m_rescan, &QTimer::timeout, this, &Library::rescan);
}

Library::~Library() = default;

Library *Library::create(QQmlEngine *engine, QJSEngine *)
{
    auto *lib = new Library(nullptr);
    if (engine && !engine->imageProvider(QStringLiteral("photos")))
        engine->addImageProvider(QStringLiteral("photos"), new PhotoImageProvider);
    lib->start();
    return lib;
}

QDateTime Library::now() const
{
    return m_mock ? MockData::now() : QDateTime::currentDateTime();
}

void Library::configure(bool mock, const QStringList &roots, const QString &statePath, const QString &trashDir, const QString &cameraDir)
{
    m_mock = mock;
    m_roots = roots;
    m_statePath = statePath;
    m_trashDir = trashDir;
    m_cameraDir = cameraDir;
    m_configured = true;
    emit configured();
}

void Library::start()
{
    if (m_started)
        return;
    m_started = true;
    if (!m_configured) {
        const bool mock = wantMock();
        QStringList roots;
        const QString pictures = QStandardPaths::writableLocation(QStandardPaths::PicturesLocation);
        const QString home = QDir::homePath();
        const QString override = qEnvironmentVariable("TESSERA_PHOTOS_DIRS");
        if (!override.isEmpty()) {
            roots = override.split(QLatin1Char(':'), Qt::SkipEmptyParts);
        } else {
            roots << pictures << home + QStringLiteral("/Pictures") << home + QStringLiteral("/DCIM");
        }
        QStringList clean;
        for (const QString &r : std::as_const(roots)) {
            const QString c = QFileInfo(r).canonicalFilePath();
            if (!c.isEmpty() && c != home && !clean.contains(c))
                clean << c;
        }
        const QString data = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
        // The Camera app saves into <Pictures>/Camera (see the README).
        configure(mock, clean, mock ? QString() : data + QStringLiteral("/photos.json"), data + QStringLiteral("/RecentlyDeleted"),
                  pictures + QStringLiteral("/Camera"));
    }
    if (!m_mock) {
        m_watcher = new QFileSystemWatcher(this);
        syncWatches();
        connect(m_watcher, &QFileSystemWatcher::directoryChanged, this, [this] { m_rescan.start(); });
    }
    loadState();
    if (!m_mock)
        purgeExpired();
    rescan();
}

// A watcher sees only the direct children of a folder, and only of folders that existed when it was
// added. Photos are scanned recursively and Camera's folder may appear later (the first picture ever
// taken), so after every scan watch the roots, Camera's folder and every folder a photo lives in.
void Library::syncWatches()
{
    if (!m_watcher)
        return;
    QSet<QString> want;
    auto add = [&](const QString &dir) {
        if (!dir.isEmpty() && QFileInfo(dir).isDir())
            want.insert(QFileInfo(dir).absoluteFilePath());
    };
    for (const QString &r : std::as_const(m_roots))
        add(r);
    add(m_cameraDir);
    for (const Photo &p : std::as_const(m_photos))
        if (!p.path.startsWith(QLatin1String("mock:")))
            add(QFileInfo(p.path).absolutePath());
    constexpr int kMaxWatched = 512; // well below the default inotify limits
    const QStringList have = m_watcher->directories();
    QStringList stale;
    for (const QString &d : have)
        if (!want.contains(d))
            stale << d;
    if (!stale.isEmpty())
        m_watcher->removePaths(stale);
    int n = int(m_watcher->directories().size());
    for (const QString &d : std::as_const(want)) {
        if (n >= kMaxWatched)
            break;
        if (!have.contains(d)) {
            m_watcher->addPath(d);
            ++n;
        }
    }
}

void Library::refresh()
{
    rescan();
}

void Library::reset()
{
    m_mockSettings.clear();
    loadState();
    rescan();
}

QVector<Photo> Library::scanFolders(const QStringList &roots, const QString &cameraDir, const QString &skipDir)
{
    QVector<Photo> out;
    QSet<QString> seen;
    const QStringList filters = imageFilters();
    const QString camera = QFileInfo(cameraDir).canonicalFilePath();
    for (const QString &root : roots) {
        QDirIterator it(root, filters, QDir::Files | QDir::Readable, QDirIterator::Subdirectories | QDirIterator::FollowSymlinks);
        while (it.hasNext()) {
            const QString path = it.next();
            if (!skipDir.isEmpty() && path.startsWith(skipDir + QLatin1Char('/')))
                continue;
            // Hidden folders (.thumbnails, .cache, ...) are never photos.
            if (path.mid(root.size()).contains(QStringLiteral("/.")))
                continue;
            const QString canon = QFileInfo(path).canonicalFilePath();
            if (seen.contains(canon))
                continue;
            seen.insert(canon);
            const QFileInfo fi(canon);
            Photo p;
            p.path = canon;
            p.name = fi.fileName();
            p.bytes = fi.size();
            p.date = dateFromName(p.name);
            if (!p.date.isValid()) {
                p.date = fi.birthTime();
                if (!p.date.isValid() || p.date > fi.lastModified())
                    p.date = fi.lastModified();
            }
            p.size = QImageReader(canon).size();
            p.camera = (!camera.isEmpty() && canon.startsWith(camera + QLatin1Char('/'))) || canon.contains(QStringLiteral("/DCIM/"));
            out.push_back(p);
        }
    }
    std::sort(out.begin(), out.end(), lessPhoto);
    return out;
}

void Library::rescan()
{
    if (m_mock) {
        QVector<Photo> list;
        for (int i = 0; i < MockData::kLiveCount; ++i) {
            Photo p;
            p.path = MockData::pathOf(i);
            p.date = MockData::dateOf(i);
            p.name = QStringLiteral("PTS_%1_%2.jpg").arg(p.date.toString(QStringLiteral("yyyyMMdd"))).arg(i, 4, 10, QLatin1Char('0'));
            p.size = MockData::nativeSize(i);
            p.bytes = qint64(p.size.width()) * p.size.height() / 5;
            p.camera = MockData::isCamera(i);
            list.push_back(p);
        }
        std::sort(list.begin(), list.end(), lessPhoto);
        m_photos = list;
        m_ready = true;
        touch();
        return;
    }
    m_scanning = true;
    emit scanningChanged();
    const int gen = ++m_generation;
    const QStringList roots = m_roots;
    const QString camera = m_cameraDir, skip = m_trashDir;
    QPointer<Library> self(this);
    QThreadPool::globalInstance()->start([self, gen, roots, camera, skip] {
        const QVector<Photo> found = Library::scanFolders(roots, camera, skip);
        if (!self)
            return;
        QMetaObject::invokeMethod(self.data(), [self, gen, found] {
            if (self)
                self->applyScan(gen, found);
        }, Qt::QueuedConnection);
    });
}

void Library::scanSync()
{
    m_started = true;
    loadState();
    if (m_mock) {
        rescan();
        return;
    }
    applyScan(++m_generation, scanFolders(m_roots, m_cameraDir, m_trashDir));
}

void Library::applyScan(int generation, const QVector<Photo> &photos)
{
    if (generation != m_generation)
        return;
    m_scanning = false;
    emit scanningChanged();
    m_photos = photos;
    m_ready = true;
    if (!m_mock)
        pruneMissing();
    syncWatches();
    touch();
}

const Photo *Library::find(const QString &path) const
{
    const auto it = m_index.constFind(path);
    return it == m_index.constEnd() ? nullptr : &m_photos[it.value()];
}

const Photo *Library::findDeleted(const QString &path) const
{
    for (const Photo &p : m_deleted)
        if (p.path == path)
            return &p;
    return nullptr;
}

PhotoEdit Library::editOf(const QString &path) const
{
    auto it = m_edits.constFind(path);
    if (it != m_edits.constEnd())
        return it.value();
    if (const Photo *d = findDeleted(path)) {
        it = m_edits.constFind(d->origPath);
        if (it != m_edits.constEnd())
            return it.value();
    }
    return {};
}

QString Library::editSpec(const QString &path) const
{
    return editOf(path).toSpec();
}

QStringList Library::albumPaths(const QString &albumId) const
{
    for (const Album &a : m_albums)
        if (a.id == albumId)
            return a.paths;
    return {};
}

QString Library::albumName(const QString &id) const
{
    for (const Album &a : m_albums)
        if (a.id == id)
            return a.name;
    return {};
}

int Library::favoritesCount() const
{
    int n = 0;
    for (const Photo &p : m_photos)
        if (m_fav.contains(p.path))
            ++n;
    return n;
}

int Library::cameraCount() const
{
    int n = 0;
    for (const Photo &p : m_photos)
        if (p.camera)
            ++n;
    return n;
}

QString Library::thumbUrl(const QString &path) const
{
    return QStringLiteral("image://photos/") + PhotoImageProvider::makeId(QStringLiteral("t"), editSpec(path), path);
}

QString Library::imageUrl(const QString &path, bool forEditor) const
{
    PhotoEdit e = editOf(path);
    if (forEditor)
        e = e.withoutCrop();
    return QStringLiteral("image://photos/") + PhotoImageProvider::makeId(QStringLiteral("f"), e.toSpec(), path);
}

QString Library::previewUrl(const QString &path, int rotation, bool enhance) const
{
    PhotoEdit e;
    e.rotation = ((rotation % 4) + 4) % 4;
    e.enhance = enhance;
    return QStringLiteral("image://photos/") + PhotoImageProvider::makeId(QStringLiteral("f"), e.toSpec(), path);
}

QString Library::sizeText(qint64 bytes) const
{
    if (bytes < 1024 * 1024)
        return QStringLiteral("%1 KB").arg(std::max<qint64>(1, bytes / 1024));
    return QStringLiteral("%1 MB").arg(QLocale::c().toString(bytes / 1048576.0, 'f', 1));
}

QString Library::dayLabel(const QDateTime &when) const
{
    const QDate today = now().date();
    if (when.date() == today)
        return QStringLiteral("Today");
    if (when.date() == today.addDays(-1))
        return QStringLiteral("Yesterday");
    return QLocale::c().toString(when.date(), QStringLiteral("d MMMM yyyy"));
}

QString Library::timeLabel(const QDateTime &when) const
{
    return QLocale::c().toString(when.time(), QStringLiteral("HH:mm"));
}

int Library::daysLeft(const QString &deletedPath) const
{
    const Photo *p = findDeleted(deletedPath);
    if (!p)
        return 0;
    return std::max<qint64>(0, kTrashDays - p->deletedAt.daysTo(now()));
}

QVariantMap Library::info(const QString &path) const
{
    const Photo *p = find(path);
    if (!p)
        p = findDeleted(path);
    QVariantMap m;
    if (!p)
        return m;
    const PhotoEdit e = editOf(path);
    const QSize shown = e.resultSize(p->size);
    m[QStringLiteral("name")] = p->name;
    m[QStringLiteral("date")] = p->date;
    m[QStringLiteral("width")] = shown.width();
    m[QStringLiteral("height")] = shown.height();
    m[QStringLiteral("nativeWidth")] = p->size.width();
    m[QStringLiteral("nativeHeight")] = p->size.height();
    m[QStringLiteral("megapixels")] = QLocale::c().toString(shown.width() * double(shown.height()) / 1e6, 'f', 1);
    m[QStringLiteral("bytes")] = p->bytes;
    m[QStringLiteral("sizeText")] = sizeText(p->bytes);
    m[QStringLiteral("folder")] = p->origPath.isEmpty() ? (m_mock ? QStringLiteral("Pictures") : QFileInfo(p->path).absolutePath())
                                                         : QFileInfo(p->origPath).absolutePath();
    m[QStringLiteral("camera")] = p->camera;
    m[QStringLiteral("favorite")] = m_fav.contains(path);
    m[QStringLiteral("edited")] = !e.isIdentity();
    return m;
}

// ----------------------------------------------------------------- mutations

void Library::touch()
{
    rebuild();
    saveState();
    ++m_revision;
    emit changed();
}

void Library::rebuild()
{
    m_index.clear();
    for (int i = 0; i < m_photos.size(); ++i)
        m_index.insert(m_photos[i].path, i);

    m_years.clear();
    m_months.clear();
    int curYear = -1, curMonth = -1, yearStart = 0, monthStart = 0;
    const auto flushYear = [&](int endExclusive) {
        if (curYear < 0 || endExclusive <= yearStart)
            return;
        QVariantMap m;
        m[QStringLiteral("key")] = QString::number(curYear);
        m[QStringLiteral("title")] = QString::number(curYear);
        m[QStringLiteral("year")] = curYear;
        m[QStringLiteral("count")] = endExclusive - yearStart;
        m[QStringLiteral("firstPath")] = m_photos[yearStart].path;
        // Cover: a favourite when the year has one, else the middle shot.
        int cover = yearStart + (endExclusive - yearStart) / 2;
        for (int i = yearStart; i < endExclusive; ++i)
            if (m_fav.contains(m_photos[i].path)) {
                cover = i;
                break;
            }
        m[QStringLiteral("cover")] = thumbUrl(m_photos[cover].path);
        QStringList mosaic;
        for (int k = 0; k < 3; ++k)
            mosaic << thumbUrl(m_photos[yearStart + (endExclusive - yearStart - 1) * (k + 1) / 4].path);
        m[QStringLiteral("mosaic")] = mosaic;
        m_years.push_back(m);
    };
    const auto flushMonth = [&](int endExclusive) {
        if (curMonth < 0 || endExclusive <= monthStart)
            return;
        QVariantMap m;
        const QDate d(m_photos[monthStart].date.date().year(), m_photos[monthStart].date.date().month(), 1);
        m[QStringLiteral("key")] = d.toString(QStringLiteral("yyyy-MM"));
        m[QStringLiteral("title")] = QLocale::c().toString(d, QStringLiteral("MMMM yyyy"));
        m[QStringLiteral("name")] = QLocale::c().toString(d, QStringLiteral("MMMM"));
        m[QStringLiteral("year")] = d.year();
        m[QStringLiteral("count")] = endExclusive - monthStart;
        m[QStringLiteral("firstPath")] = m_photos[monthStart].path;
        int cover = monthStart + (endExclusive - monthStart) / 2;
        for (int i = monthStart; i < endExclusive; ++i)
            if (m_fav.contains(m_photos[i].path)) {
                cover = i;
                break;
            }
        m[QStringLiteral("cover")] = thumbUrl(m_photos[cover].path);
        m_months.push_back(m);
    };
    for (int i = 0; i < m_photos.size(); ++i) {
        const QDate d = m_photos[i].date.date();
        if (d.year() != curYear) {
            flushYear(i);
            flushMonth(i);
            curYear = d.year();
            curMonth = d.month();
            yearStart = monthStart = i;
        } else if (d.month() != curMonth) {
            flushMonth(i);
            curMonth = d.month();
            monthStart = i;
        }
    }
    flushYear(m_photos.size());
    flushMonth(m_photos.size());

    m_albumList.clear();
    for (const Album &a : std::as_const(m_albums)) {
        QVariantMap m;
        int n = 0;
        QString cover;
        for (const QString &p : a.paths)
            if (m_index.contains(p)) {
                ++n;
                cover = p;
            }
        m[QStringLiteral("id")] = a.id;
        m[QStringLiteral("name")] = a.name;
        m[QStringLiteral("count")] = n;
        m[QStringLiteral("cover")] = cover.isEmpty() ? QString() : thumbUrl(cover);
        m_albumList.push_back(m);
    }
}

void Library::setFavorite(const QString &path, bool on)
{
    setFavorites({path}, on);
}

void Library::setFavorites(const QStringList &paths, bool on)
{
    bool any = false;
    for (const QString &p : paths) {
        if (on && !m_fav.contains(p)) {
            m_fav.insert(p);
            any = true;
        } else if (!on && m_fav.remove(p)) {
            any = true;
        }
    }
    if (any)
        touch();
}

QString Library::createAlbum(const QString &name, const QStringList &paths)
{
    int next = 1;
    for (const Album &a : std::as_const(m_albums))
        next = std::max(next, a.id.mid(1).toInt() + 1);
    Album a;
    a.id = QStringLiteral("a%1").arg(next);
    a.name = name.trimmed().isEmpty() ? QStringLiteral("Untitled album") : name.trimmed();
    a.paths = paths;
    m_albums.push_back(a);
    touch();
    return a.id;
}

void Library::renameAlbum(const QString &id, const QString &name)
{
    for (Album &a : m_albums)
        if (a.id == id && !name.trimmed().isEmpty()) {
            a.name = name.trimmed();
            touch();
            return;
        }
}

void Library::deleteAlbum(const QString &id)
{
    for (int i = 0; i < m_albums.size(); ++i)
        if (m_albums[i].id == id) {
            m_albums.removeAt(i);
            touch();
            return;
        }
}

void Library::addToAlbum(const QString &id, const QStringList &paths)
{
    for (Album &a : m_albums)
        if (a.id == id) {
            bool any = false;
            for (const QString &p : paths)
                if (!a.paths.contains(p)) {
                    a.paths << p;
                    any = true;
                }
            if (any)
                touch();
            return;
        }
}

void Library::removeFromAlbum(const QString &id, const QStringList &paths)
{
    for (Album &a : m_albums)
        if (a.id == id) {
            bool any = false;
            for (const QString &p : paths)
                any |= a.paths.removeAll(p) > 0;
            if (any)
                touch();
            return;
        }
}

QString Library::uniqueIn(const QString &dir, const QString &name) const
{
    QString candidate = dir + QLatin1Char('/') + name;
    if (!QFileInfo::exists(candidate))
        return candidate;
    const QFileInfo fi(name);
    for (int i = 1; i < 10000; ++i) {
        candidate = QStringLiteral("%1/%2 (%3)%4").arg(dir, fi.completeBaseName()).arg(i).arg(fi.suffix().isEmpty() ? QString() : QLatin1Char('.') + fi.suffix());
        if (!QFileInfo::exists(candidate))
            return candidate;
    }
    return dir + QLatin1Char('/') + name;
}

int Library::trash(const QStringList &paths)
{
    int n = 0, failed = 0;
    QSet<QString> gone;
    for (const QString &path : paths) {
        const auto it = m_index.constFind(path);
        if (it == m_index.constEnd())
            continue;
        Photo p = m_photos[it.value()];
        p.origPath = p.path;
        p.deletedAt = now();
        if (!m_mock) {
            const QString dest = uniqueIn(m_trashDir, p.name);
            if (!moveFile(p.path, dest)) {
                ++failed;
                continue;
            }
            p.path = dest;
        }
        gone.insert(p.origPath);
        m_deleted.push_back(p);
        ++n;
    }
    if (failed)
        emit operationFailed(failed == 1 ? QStringLiteral("Couldn't move the photo to Recently Deleted")
                                         : QStringLiteral("Couldn't move %1 photos to Recently Deleted").arg(failed));
    if (n) {
        m_photos.erase(std::remove_if(m_photos.begin(), m_photos.end(), [&](const Photo &p) { return gone.contains(p.path); }), m_photos.end());
        touch();
    }
    return n;
}

int Library::restore(const QStringList &paths)
{
    int n = 0;
    for (const QString &path : paths) {
        for (int i = 0; i < m_deleted.size(); ++i) {
            if (m_deleted[i].path != path)
                continue;
            Photo p = m_deleted[i];
            if (!m_mock) {
                QString dest = p.origPath;
                if (QFileInfo::exists(dest))
                    dest = uniqueIn(QFileInfo(dest).absolutePath(), p.name);
                if (!moveFile(p.path, dest)) {
                    emit operationFailed(QStringLiteral("Couldn't recover the photo"));
                    break;
                }
                p.path = dest;
            }
            p.origPath.clear();
            p.deletedAt = QDateTime();
            m_photos.push_back(p);
            m_deleted.removeAt(i);
            ++n;
            break;
        }
    }
    if (n) {
        std::sort(m_photos.begin(), m_photos.end(), lessPhoto);
        touch();
    }
    return n;
}

void Library::pruneMissing()
{
    // Drop favourites/edits/album refs whose files vanished (not those held in Recently Deleted).
    QSet<QString> known;
    for (const Photo &p : std::as_const(m_photos))
        known.insert(p.path);
    for (const Photo &d : std::as_const(m_deleted))
        known.insert(d.origPath);
    const auto stale = [&](const QString &path) { return !known.contains(path) && !QFileInfo::exists(path); };
    for (const QString &f : QStringList(m_fav.begin(), m_fav.end()))
        if (stale(f))
            m_fav.remove(f);
    for (const QString &k : m_edits.keys())
        if (stale(k))
            m_edits.remove(k);
    for (Album &a : m_albums)
        a.paths.removeIf(stale);
}

void Library::forget(const QString &path)
{
    m_fav.remove(path);
    m_edits.remove(path);
    for (Album &a : m_albums)
        a.paths.removeAll(path);
}

int Library::purge(const QStringList &paths)
{
    int n = 0;
    for (const QString &path : paths) {
        for (int i = 0; i < m_deleted.size(); ++i) {
            if (m_deleted[i].path != path)
                continue;
            if (!m_mock)
                QFile::remove(m_deleted[i].path);
            forget(m_deleted[i].origPath);
            m_deleted.removeAt(i);
            ++n;
            break;
        }
    }
    if (n)
        touch();
    return n;
}

void Library::emptyTrash()
{
    QStringList all;
    for (const Photo &p : std::as_const(m_deleted))
        all << p.path;
    purge(all);
}

int Library::purgeExpired()
{
    QStringList old;
    for (const Photo &p : std::as_const(m_deleted))
        if (p.deletedAt.daysTo(now()) >= kTrashDays)
            old << p.path;
    return purge(old);
}

QVariantMap Library::edit(const QString &path) const
{
    const PhotoEdit e = editOf(path);
    QVariantMap m;
    m[QStringLiteral("rotation")] = e.rotation;
    m[QStringLiteral("x")] = e.crop.x();
    m[QStringLiteral("y")] = e.crop.y();
    m[QStringLiteral("w")] = e.crop.width();
    m[QStringLiteral("h")] = e.crop.height();
    m[QStringLiteral("enhance")] = e.enhance;
    m[QStringLiteral("edited")] = !e.isIdentity();
    m[QStringLiteral("straighten")] = e.straighten;
    m[QStringLiteral("flip")] = e.flipH;
    QVariantMap adj;
    for (auto it = e.adjust.cbegin(); it != e.adjust.cend(); ++it)
        adj.insert(it.key(), it.value());
    m[QStringLiteral("adjust")] = adj;
    m[QStringLiteral("filter")] = e.filter;
    m[QStringLiteral("filterAmount")] = e.filterAmount;
    m[QStringLiteral("spec")] = e.toSpec();
    return m;
}

void Library::setEditSpec(const QString &path, const QString &spec)
{
    PhotoEdit e = PhotoEdit::fromSpec(spec);
    if (e.crop.width() < 0.02 || e.crop.height() < 0.02)
        e.crop = QRectF(0, 0, 1, 1);
    if (e.isIdentity())
        m_edits.remove(path);
    else
        m_edits.insert(path, e);
    touch();
}

QString Library::normalizeSpec(const QString &spec) const
{
    return PhotoEdit::fromSpec(spec).toSpec();
}

QString Library::editThumbUrl(const QString &path, const QString &spec) const
{
    return QStringLiteral("image://photos/") + PhotoImageProvider::makeId(QStringLiteral("t"), normalizeSpec(spec), path);
}

QString Library::editUrl(const QString &path, const QString &spec) const
{
    return QStringLiteral("image://photos/") + PhotoImageProvider::makeId(QStringLiteral("f"), normalizeSpec(spec), path);
}

void Library::setEdit(const QString &path, int rotation, qreal x, qreal y, qreal w, qreal h, bool enhance)
{
    PhotoEdit e;
    e.rotation = ((rotation % 4) + 4) % 4;
    e.crop = QRectF(x, y, w, h).intersected(QRectF(0, 0, 1, 1));
    if (e.crop.width() < 0.02 || e.crop.height() < 0.02)
        e.crop = QRectF(0, 0, 1, 1);
    e.enhance = enhance;
    if (e.isIdentity())
        m_edits.remove(path);
    else
        m_edits.insert(path, e);
    touch();
}

void Library::revertEdit(const QString &path)
{
    if (m_edits.remove(path))
        touch();
}

// -------------------------------------------------------------------- state

void Library::loadState()
{
    m_fav.clear();
    m_albums.clear();
    m_edits.clear();
    m_deleted.clear();
    if (m_mock) {
        for (int i = 0; i < MockData::kLiveCount; ++i)
            if (MockData::isFavorite(i))
                m_fav.insert(MockData::pathOf(i));
        const auto album = [&](const QString &id, const QString &name, auto pred) {
            Album a;
            a.id = id;
            a.name = name;
            for (int i = 0; i < MockData::kLiveCount; ++i)
                if (pred(i))
                    a.paths << MockData::pathOf(i);
            m_albums.push_back(a);
        };
        album(QStringLiteral("a1"), QStringLiteral("Coast weekends"), [](int i) { return i % 9 == 2; });
        album(QStringLiteral("a2"), QStringLiteral("High country"), [](int i) { return i >= 60 && i < 92; });
        album(QStringLiteral("a3"), QStringLiteral("Long tables"), [](int i) { return i % 13 == 5; });
        album(QStringLiteral("a4"), QStringLiteral("Garden"), [](int i) { return i >= 150 && i < 160; });
        // One edited photo so the edited look shows up.
        PhotoEdit e;
        e.enhance = true;
        m_edits.insert(MockData::pathOf(40), e);
        for (int k = 0; k < MockData::kDeletedCount; ++k) {
            const int id = MockData::kDeletedFirst + k;
            Photo p;
            p.path = p.origPath = MockData::pathOf(id);
            p.date = MockData::dateOf(id);
            p.name = QStringLiteral("PTS_%1_%2.jpg").arg(p.date.toString(QStringLiteral("yyyyMMdd"))).arg(id, 4, 10, QLatin1Char('0'));
            p.size = MockData::nativeSize(id);
            p.bytes = qint64(p.size.width()) * p.size.height() / 5;
            p.deletedAt = MockData::deletedAt(id);
            m_deleted.push_back(p);
        }
        return;
    }
    if (m_statePath.isEmpty())
        return;
    QFile f(m_statePath);
    if (!f.open(QIODevice::ReadOnly))
        return;
    const QJsonObject o = QJsonDocument::fromJson(f.readAll()).object();
    for (const QJsonValue &v : o.value(QLatin1String("favorites")).toArray())
        m_fav.insert(v.toString());
    for (const QJsonValue &v : o.value(QLatin1String("albums")).toArray()) {
        const QJsonObject a = v.toObject();
        Album al;
        al.id = a.value(QLatin1String("id")).toString();
        al.name = a.value(QLatin1String("name")).toString();
        for (const QJsonValue &p : a.value(QLatin1String("paths")).toArray())
            al.paths << p.toString();
        if (!al.id.isEmpty())
            m_albums.push_back(al);
    }
    const QJsonObject edits = o.value(QLatin1String("edits")).toObject();
    for (auto it = edits.begin(); it != edits.end(); ++it)
        m_edits.insert(it.key(), PhotoEdit::fromSpec(it.value().toString()));
    for (const QJsonValue &v : o.value(QLatin1String("deleted")).toArray()) {
        const QJsonObject d = v.toObject();
        Photo p = makePhoto(d.value(QLatin1String("trash")).toString());
        if (p.path.isEmpty()) {
            forget(d.value(QLatin1String("orig")).toString());
            continue;
        }
        p.origPath = d.value(QLatin1String("orig")).toString();
        p.deletedAt = QDateTime::fromString(d.value(QLatin1String("when")).toString(), Qt::ISODate);
        m_deleted.push_back(p);
    }
}

Photo Library::makePhoto(const QString &path) const
{
    const QFileInfo fi(path);
    Photo p;
    if (!fi.isFile())
        return p;
    p.path = path;
    p.name = fi.fileName();
    p.bytes = fi.size();
    p.date = dateFromName(p.name);
    if (!p.date.isValid())
        p.date = fi.birthTime().isValid() ? fi.birthTime() : fi.lastModified();
    p.size = QImageReader(path).size();
    return p;
}

void Library::saveState()
{
    if (m_mock || m_statePath.isEmpty())
        return;
    QJsonObject o;
    QJsonArray fav;
    QStringList sorted = m_fav.values();
    sorted.sort();
    for (const QString &p : sorted)
        fav.append(p);
    o[QLatin1String("favorites")] = fav;
    QJsonArray albums;
    for (const Album &a : std::as_const(m_albums)) {
        QJsonObject ao;
        ao[QLatin1String("id")] = a.id;
        ao[QLatin1String("name")] = a.name;
        ao[QLatin1String("paths")] = QJsonArray::fromStringList(a.paths);
        albums.append(ao);
    }
    o[QLatin1String("albums")] = albums;
    QJsonObject edits;
    for (auto it = m_edits.begin(); it != m_edits.end(); ++it)
        edits[it.key()] = it.value().toSpec();
    o[QLatin1String("edits")] = edits;
    QJsonArray del;
    for (const Photo &p : std::as_const(m_deleted)) {
        QJsonObject d;
        d[QLatin1String("trash")] = p.path;
        d[QLatin1String("orig")] = p.origPath;
        d[QLatin1String("when")] = p.deletedAt.toString(Qt::ISODate);
        del.append(d);
    }
    o[QLatin1String("deleted")] = del;
    QDir().mkpath(QFileInfo(m_statePath).absolutePath());
    QSaveFile f(m_statePath);
    if (f.open(QIODevice::WriteOnly)) {
        f.write(QJsonDocument(o).toJson(QJsonDocument::Compact));
        f.commit();
    }
}

QString Library::settingsPath() const
{
    const QString env = qEnvironmentVariable("TESSERA_PHOTOS_SETTINGS");
    if (!env.isEmpty())
        return env;
    return QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + QStringLiteral("/tessera/photos.conf");
}

QVariant Library::setting(const QString &key, const QVariant &fallback) const
{
    if (m_mock)
        return m_mockSettings.value(key, fallback);
    QSettings s(settingsPath(), QSettings::IniFormat);
    return s.value(key, fallback);
}

void Library::setSetting(const QString &key, const QVariant &value)
{
    if (m_mock) {
        m_mockSettings.insert(key, value);
        return;
    }
    QSettings s(settingsPath(), QSettings::IniFormat);
    s.setValue(key, value);
}
