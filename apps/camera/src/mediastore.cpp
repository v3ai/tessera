// SPDX-License-Identifier: GPL-3.0-or-later
#include "mediastore.h"

#include <QDateTime>
#include <QDesktopServices>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QImage>
#include <QStandardPaths>

MediaStore::MediaStore(QObject *parent)
    : QObject(parent)
{
    m_mock = qEnvironmentVariable("TESSERA_MOCK") == QLatin1String("1") || qEnvironmentVariableIsSet("TESSERA_APP_SHOT");
    m_root = qEnvironmentVariable("TESSERA_CAMERA_ROOT");
    if (m_root.isEmpty() && m_mock)
        m_root = QDir::tempPath() + QStringLiteral("/tessera-camera-mock");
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
    const QString stamp = QDateTime::currentDateTime().toString(QStringLiteral("yyyyMMdd_HHmmss"));
    QString path = QStringLiteral("%1/%2_%3.%4").arg(dir, prefix, stamp, ext);
    for (int n = 1; QFileInfo::exists(path); ++n)
        path = QStringLiteral("%1/%2_%3_%4.%5").arg(dir, prefix, stamp, QString::number(n), ext);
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
    if (list.isEmpty())
        return {};
    *mtime = list.first().lastModified().toMSecsSinceEpoch();
    return list.first().absoluteFilePath();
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
    if (url != m_latest || video != m_latestIsVideo) {
        m_latest = url;
        m_latestIsVideo = video;
        emit latestChanged();
    }
}

bool MediaStore::cropToSquare(const QString &path)
{
    QImage img(path);
    if (img.isNull())
        return false;
    if (img.width() == img.height())
        return true;
    const int s = qMin(img.width(), img.height());
    const QImage out = img.copy((img.width() - s) / 2, (img.height() - s) / 2, s, s);
    return out.save(path, nullptr, 92);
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
