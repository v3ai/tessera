// SPDX-License-Identifier: GPL-3.0-or-later
#include "mediastore.h"

#include <QDateTime>
#include <algorithm>
#include <QDesktopServices>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QEventLoop>
#include <QImage>
#include <QImageReader>
#include <QLibraryInfo>
#include <QPointer>
#include <QSaveFile>
#include <QSettings>
#include <QThreadPool>
#include <QTimer>
#include <QTransform>
#include <QCoreApplication>
#include <QStandardPaths>

// Qt Multimedia defaults to FFmpeg, which only sees plain V4L2 nodes. On the phone the cameras are
// behind libcamera, reached through GStreamer (or PipeWire), so prefer the GStreamer plugin whenever it
// is installed. Never overrides QT_MEDIA_BACKEND, and does nothing when the plugin is absent (no
// "backend not found" warnings on machines without it). Runs before the first QtMultimedia import.
static void preferGStreamerBackend()
{
    if (qEnvironmentVariableIsSet("QT_MEDIA_BACKEND"))
        return;
    const QStringList dirs = QCoreApplication::libraryPaths();
    for (const QString &d : dirs) {
        const QDir md(d + QStringLiteral("/multimedia"));
        if (!md.entryList({QStringLiteral("*gstreamer*")}, QDir::Files).isEmpty()) {
            qputenv("QT_MEDIA_BACKEND", "gstreamer");
            return;
        }
    }
}

MediaStore::MediaStore(QObject *parent)
    : QObject(parent)
{
    preferGStreamerBackend();
    m_mock = qEnvironmentVariable("TESSERA_MOCK") == QLatin1String("1") || qEnvironmentVariableIsSet("TESSERA_APP_SHOT");
    m_root = qEnvironmentVariable("TESSERA_CAMERA_ROOT");
    if (m_root.isEmpty() && m_mock) {
        // Per process (per store): a shared folder would leak captures between runs and tests.
        m_tmp = std::make_unique<QTemporaryDir>(QDir::tempPath() + QStringLiteral("/tessera-camera-mock-XXXXXX"));
        if (m_tmp->isValid())
            m_root = m_tmp->path();
    }
    refresh();
}

void MediaStore::setRootDir(const QString &dir)
{
    if (dir == m_root)
        return;
    m_root = dir;
    emit rootDirChanged();
    refresh();
}

QString MediaStore::photoDir() const
{
    if (!m_root.isEmpty())
        return m_root + QStringLiteral("/Pictures/Camera");
    QString base = QStandardPaths::writableLocation(QStandardPaths::PicturesLocation);
    if (base.isEmpty())
        base = QDir::homePath() + QStringLiteral("/Pictures");
    return base + QStringLiteral("/Camera");
}

QString MediaStore::videoDir() const
{
    if (!m_root.isEmpty())
        return m_root + QStringLiteral("/Videos/Camera");
    QString base = QStandardPaths::writableLocation(QStandardPaths::MoviesLocation);
    if (base.isEmpty())
        base = QDir::homePath() + QStringLiteral("/Videos");
    return base + QStringLiteral("/Camera");
}

QString MediaStore::uniquePath(const QString &dir, const QString &prefix, const QString &ext)
{
    if (!QDir().mkpath(dir))
        return {};
    // The backend writes the file later, so a name is also taken while it is only reserved here.
    const QString stamp = QDateTime::currentDateTime().toString(QStringLiteral("yyyyMMdd_HHmmss"));
    QString path = QStringLiteral("%1/%2_%3.%4").arg(dir, prefix, stamp, ext);
    for (int n = 1; QFileInfo::exists(path) || m_reserved.contains(path); ++n)
        path = QStringLiteral("%1/%2_%3_%4.%5").arg(dir, prefix, stamp, QString::number(n), ext);
    m_reserved.insert(path);
    return path;
}

QString MediaStore::newPhotoPath(const QString &extension)
{
    return uniquePath(photoDir(), QStringLiteral("IMG"), extension);
}

QString MediaStore::newVideoPath(const QString &extension)
{
    return uniquePath(videoDir(), QStringLiteral("VID"), extension);
}

QString MediaStore::newest(const QString &dir, const QStringList &filters, qint64 *mtime)
{
    const QFileInfoList list = QDir(dir).entryInfoList(filters, QDir::Files, QDir::Time);
    for (const QFileInfo &fi : list) {
        if (fi.size() <= 0 || fi.fileName().startsWith(QLatin1Char('.')))
            continue;       // half-written or placeholder files are not captures yet
        *mtime = fi.lastModified().toMSecsSinceEpoch();
        return fi.absoluteFilePath();
    }
    return {};
}

void MediaStore::refresh()
{
    qint64 pt = 0, vt = 0;
    const QString p = newest(photoDir(), {QStringLiteral("*.jpg"), QStringLiteral("*.jpeg"), QStringLiteral("*.png")}, &pt);
    const QString v = newest(videoDir(), {QStringLiteral("*.mp4"), QStringLiteral("*.mkv"), QStringLiteral("*.webm")}, &vt);
    QUrl url;
    bool video = false;
    if (!v.isEmpty() && (p.isEmpty() || vt > pt)) {
        url = QUrl::fromLocalFile(v);
        video = true;
    } else if (!p.isEmpty()) {
        url = QUrl::fromLocalFile(p);
    }
    // A poster written for the same video, or a deletion further back, changes what the thumbnail
    // and the review show even when the newest file stays the same: compare a small signature too.
    const qsizetype count = captures().size();
    const bool poster = video && !posterFor(url).isEmpty();
    if (url == m_latest && video == m_latestIsVideo && count == m_count && poster == m_latestPoster)
        return;
    m_latest = url;
    m_latestIsVideo = video;
    m_count = count;
    m_latestPoster = poster;
    ++m_revision;
    emit latestChanged();
}

static const QStringList kPhotoFilters = {QStringLiteral("*.jpg"), QStringLiteral("*.jpeg"), QStringLiteral("*.png")};
static const QStringList kVideoFilters = {QStringLiteral("*.mp4"), QStringLiteral("*.mkv"), QStringLiteral("*.webm")};

QList<QUrl> MediaStore::captures() const
{
    QFileInfoList all = QDir(photoDir()).entryInfoList(kPhotoFilters, QDir::Files);
    all += QDir(videoDir()).entryInfoList(kVideoFilters, QDir::Files);
    std::stable_sort(all.begin(), all.end(), [](const QFileInfo &a, const QFileInfo &b) {
        const qint64 ta = a.lastModified().toMSecsSinceEpoch(), tb = b.lastModified().toMSecsSinceEpoch();
        if (ta != tb)
            return ta > tb;
        return a.fileName() > b.fileName();    // same second: the later name (IMG_..._2) first
    });
    QList<QUrl> out;
    for (const QFileInfo &fi : std::as_const(all)) {
        if (fi.size() > 0 && !fi.fileName().startsWith(QLatin1Char('.')))
            out.append(QUrl::fromLocalFile(fi.absoluteFilePath()));
    }
    return out;
}

bool MediaStore::isVideo(const QUrl &file) const
{
    const QString suffix = QFileInfo(file.toLocalFile()).suffix().toLower();
    return suffix == QLatin1String("mp4") || suffix == QLatin1String("mkv") || suffix == QLatin1String("webm");
}

QString MediaStore::posterPathFor(const QString &videoPath) const
{
    const QFileInfo fi(videoPath);
    return fi.absolutePath() + QStringLiteral("/.posters/") + fi.completeBaseName() + QStringLiteral(".png");
}

QUrl MediaStore::posterFor(const QUrl &video) const
{
    if (video.isEmpty())
        return {};
    const QString p = posterPathFor(video.toLocalFile());
    if (!QFileInfo::exists(p))
        return {};
    return QUrl::fromLocalFile(p);
}

QUrl MediaStore::previewFor(const QUrl &file) const
{
    if (file.isEmpty())
        return {};
    return isVideo(file) ? posterFor(file) : file;
}

bool MediaStore::savePoster(const QString &videoPath, const QImage &image)
{
    if (videoPath.isEmpty() || image.isNull())
        return false;
    const QString p = posterPathFor(videoPath);
    if (!QDir().mkpath(QFileInfo(p).absolutePath()))
        return false;
    // Posters are small: the thumbnail and the review show them at screen size at most.
    const QImage scaled = image.width() > 1080 ? image.scaledToWidth(1080, Qt::SmoothTransformation) : image;
    QSaveFile f(p);
    if (!f.open(QIODevice::WriteOnly) || !scaled.save(&f, "PNG") || !f.commit())
        return false;
    refresh();
    return true;
}

QString MediaStore::settingsPath() const
{
    if (m_mock || qEnvironmentVariableIsSet("TESSERA_CAMERA_SETTINGS")) {
        const QString env = qEnvironmentVariable("TESSERA_CAMERA_SETTINGS");
        if (!env.isEmpty())
            return env;
        // One file per process: re-created screens (tests) see it, the next run does not.
        static QTemporaryDir dir(QDir::tempPath() + QStringLiteral("/tessera-camera-conf-XXXXXX"));
        return dir.path() + QStringLiteral("/camera.conf");
    }
    QString base = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation);
    if (base.isEmpty())
        base = QDir::homePath() + QStringLiteral("/.config");
    return base + QStringLiteral("/tessera/camera.conf");
}

QVariant MediaStore::setting(const QString &key, const QVariant &fallback) const
{
    QSettings s(settingsPath(), QSettings::IniFormat);
    return s.value(key, fallback);
}

void MediaStore::setSetting(const QString &key, const QVariant &value)
{
    QSettings s(settingsPath(), QSettings::IniFormat);
    s.setValue(key, value);
}

void MediaStore::clearSettings()
{
    QSettings s(settingsPath(), QSettings::IniFormat);
    s.clear();
}

bool MediaStore::remove(const QUrl &file)
{
    const QString path = file.toLocalFile();
    if (path.isEmpty() || !QFileInfo::exists(path))
        return false;
    if (!QFile::remove(path))
        return false;
    if (isVideo(file))
        QFile::remove(posterPathFor(path));
    refresh();
    return true;
}

// Orientation baked in, digital zoom + square crop applied, written next to the original and renamed
// over it, so a crash never leaves a truncated photo. (Qt cannot write EXIF, so the other tags go; the
// orientation is applied to the pixels instead of being lost.)
bool MediaStore::processImage(const QString &path, bool square, qreal zoom, qreal aspect, int rotation)
{
    QImageReader reader(path);
    reader.setAutoTransform(true);
    const QByteArray fmt = reader.format();
    rotation = ((rotation % 360) + 360) % 360 / 90 * 90;
    const bool rotated = reader.transformation() != QImageIOHandler::TransformationNone || rotation != 0;
    const bool zoomed = zoom > 1.01;
    if (!reader.canRead())
        return false;
    QImage img = reader.read();
    if (img.isNull())
        return false;
    if (rotation != 0)
        img = img.transformed(QTransform().rotate(rotation));
    QRect r(QPoint(0, 0), img.size());
    if (zoomed) {
        const int w = qMax(1, qRound(r.width() / zoom)), h = qMax(1, qRound(r.height() / zoom));
        r = QRect(r.x() + (r.width() - w) / 2, r.y() + (r.height() - h) / 2, w, h);
    }
    if (square)
        aspect = 1.0;
    if (aspect > 0 && !square) {
        // Portrait frame shape h / w: trim whichever side is too long, centred.
        const qreal hw = qreal(r.height()) / qMax(1, r.width());
        if (hw < aspect - 0.01) {
            const int w = qMax(1, qRound(r.height() / aspect));
            r = QRect(r.x() + (r.width() - w) / 2, r.y(), w, r.height());
        } else if (hw > aspect + 0.01) {
            const int h = qMax(1, qRound(r.width() * aspect));
            r = QRect(r.x(), r.y() + (r.height() - h) / 2, r.width(), h);
        }
    }
    if (square && r.width() != r.height()) {
        const int s = qMin(r.width(), r.height());
        r = QRect(r.x() + (r.width() - s) / 2, r.y() + (r.height() - s) / 2, s, s);
    }
    if (r.size() == img.size() && !rotated)
        return true;                       // nothing to do
    const QImage out = r.size() == img.size() ? img : img.copy(r);
    QSaveFile f(path);
    if (!f.open(QIODevice::WriteOnly))
        return false;
    if (!out.save(&f, fmt.isEmpty() ? "JPEG" : fmt.constData(), 92))
        return false;
    return f.commit();
}

bool MediaStore::cropToSquare(const QString &path)
{
    return processImage(path, true, 1.0);
}

void MediaStore::processCapture(const QString &path, bool square, qreal digitalZoom, qreal aspect, int rotation)
{
    QPointer<MediaStore> self(this);
    QThreadPool::globalInstance()->start([self, path, square, digitalZoom, aspect, rotation] {
        const bool ok = processImage(path, square, digitalZoom, aspect, rotation);
        if (self)
            QMetaObject::invokeMethod(self.data(), [self, path, ok] {
                if (!self)
                    return;
                self->m_reserved.remove(path);
                emit self->captureProcessed(path, ok);
            }, Qt::QueuedConnection);
    });
}

void MediaStore::release(const QString &path)
{
    m_reserved.remove(path);
    const QFileInfo fi(path);
    if (fi.exists() && fi.size() == 0)
        QFile::remove(path);
}

void MediaStore::useTemporaryRoot()
{
    m_tmp = std::make_unique<QTemporaryDir>();
    if (m_tmp->isValid())
        setRootDir(m_tmp->path());
}

QStringList MediaStore::photos() const
{
    return QDir(photoDir()).entryList({QStringLiteral("*.jpg"), QStringLiteral("*.jpeg"), QStringLiteral("*.png")}, QDir::Files, QDir::Name);
}

QStringList MediaStore::videos() const
{
    return QDir(videoDir()).entryList({QStringLiteral("*.mp4"), QStringLiteral("*.mkv"), QStringLiteral("*.webm")}, QDir::Files, QDir::Name);
}

void MediaStore::pump(int ms) const
{
    QEventLoop loop;
    QTimer::singleShot(ms, &loop, &QEventLoop::quit);
    loop.exec();
}

bool MediaStore::writePlaceholder(const QString &path)
{
    QFile f(path);
    if (!f.open(QIODevice::WriteOnly))
        return false;
    f.write("tessera camera mock recording\n");
    f.close();
    refresh();
    return true;
}

void MediaStore::openInPhotos(const QUrl &file)
{
    const QUrl target = file.isEmpty() ? (m_latest.isEmpty() ? QUrl::fromLocalFile(photoDir()) : m_latest) : file;
    m_lastOpened = target;
    emit lastOpenedChanged();
    if (m_mock)
        return;
    QDesktopServices::openUrl(target);
}

QString MediaStore::formatDuration(int seconds) const
{
    seconds = qMax(0, seconds);
    const int h = seconds / 3600, m = (seconds / 60) % 60, s = seconds % 60;
    if (h > 0)
        return QStringLiteral("%1:%2:%3").arg(h).arg(m, 2, 10, QLatin1Char('0')).arg(s, 2, 10, QLatin1Char('0'));
    return QStringLiteral("%1:%2").arg(m).arg(s, 2, 10, QLatin1Char('0'));
}
