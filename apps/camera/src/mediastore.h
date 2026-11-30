// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QSet>
#include <QTemporaryDir>
#include <memory>
#include <QString>
#include <QUrl>
#include <QFileInfo>
#include <QtQml/qqmlregistration.h>

// Where the Camera app keeps what it captures, plus the few file operations the QML side needs.
//   photos  $XDG_PICTURES_DIR/Camera/IMG_20260101_120000.jpg
//   videos  $XDG_VIDEOS_DIR/Camera/VID_20260101_120000.mp4
// In mock mode (TESSERA_MOCK=1 / screenshot mode) everything lives in a temp dir instead, so tests
// and screenshots never touch the user's real library. `rootDir` (or TESSERA_CAMERA_ROOT)
// overrides both folders: <root>/Pictures/Camera and <root>/Videos/Camera.
class MediaStore : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QString rootDir READ rootDir WRITE setRootDir NOTIFY rootDirChanged)
    Q_PROPERTY(QString photoDir READ photoDir NOTIFY rootDirChanged)
    Q_PROPERTY(QString videoDir READ videoDir NOTIFY rootDirChanged)
    Q_PROPERTY(bool mock READ mock CONSTANT)
    // Mock mode shows the animated test pattern; TESSERA_CAMERA_REAL=1 forces the QtMultimedia backend anyway.
    Q_PROPERTY(bool useMockCamera READ useMockCamera CONSTANT)
    // Newest capture (photo or video) as a file URL; empty when the library is empty.
    Q_PROPERTY(QUrl latest READ latest NOTIFY latestChanged)
    Q_PROPERTY(bool latestIsVideo READ latestIsVideo NOTIFY latestChanged)
    // Mock mode records what openInPhotos() would have launched.
    Q_PROPERTY(QUrl lastOpened READ lastOpened NOTIFY lastOpenedChanged)

public:
    explicit MediaStore(QObject *parent = nullptr);

    QString rootDir() const { return m_root; }
    void setRootDir(const QString &dir);
    QString photoDir() const;
    QString videoDir() const;
    bool mock() const { return m_mock; }
    bool useMockCamera() const { return m_mock && qEnvironmentVariable("TESSERA_CAMERA_REAL") != QLatin1String("1"); }
    QUrl latest() const { return m_latest; }
    bool latestIsVideo() const { return m_latestIsVideo; }
    QUrl lastOpened() const { return m_lastOpened; }

    // Creates the folder and returns a unique, time-stamped path ("" if the folder cannot be made).
    Q_INVOKABLE QString newPhotoPath(const QString &extension = QStringLiteral("jpg"));
    Q_INVOKABLE QString newVideoPath(const QString &extension = QStringLiteral("mp4"));
    // Re-scan the folders for the newest capture.
    Q_INVOKABLE void refresh();
    // Crops a saved image to its centred square in place (synchronous; see processCapture). False on failure.
    Q_INVOKABLE bool cropToSquare(const QString &path);
    // Post-processes a freshly captured photo on a worker thread: bakes the EXIF orientation into the
    // pixels, applies the digital zoom (centred crop by 1/zoom) and the square crop, and replaces the
    // file atomically (temp file + rename). Emits captureProcessed(path, ok) on the GUI thread when
    // done; a photo that needs nothing is left untouched.
    Q_INVOKABLE void processCapture(const QString &path, bool square, qreal digitalZoom = 1.0);
    // Gives a reserved name back (failed capture): removes an empty placeholder file, if any.
    Q_INVOKABLE void release(const QString &path);
    // Uses a private temporary folder as rootDir (removed with this object): tests.
    Q_INVOKABLE void useTemporaryRoot();
    // File names (not paths) in the photo / video folder, sorted.
    Q_INVOKABLE QStringList photos() const;
    Q_INVOKABLE QStringList videos() const;
    // Plain helpers so QML never builds file URLs by string concatenation.
    Q_INVOKABLE QUrl fileUrl(const QString &path) const { return QUrl::fromLocalFile(path); }
    Q_INVOKABLE QString localPath(const QUrl &url) const { return url.toLocalFile(); }
    Q_INVOKABLE qint64 fileSize(const QString &path) const { return QFileInfo(path).size(); }
    // Runs the event loop for up to `ms` (used to let a recording finalise while the app quits).
    Q_INVOKABLE void pump(int ms) const;
    // Mock recordings: writes a small placeholder so the library has an entry.
    Q_INVOKABLE bool writePlaceholder(const QString &path);
    // Opens the capture (or the folder) in the default viewer, normally Photos.
    Q_INVOKABLE void openInPhotos(const QUrl &file = QUrl());
    // "0:07" / "1:02:03" for the recording timer.
    Q_INVOKABLE QString formatDuration(int seconds) const;

signals:
    void rootDirChanged();
    void latestChanged();
    void lastOpenedChanged();
    void captureProcessed(const QString &path, bool ok);

private:
    QString uniquePath(const QString &dir, const QString &prefix, const QString &ext);
    static QString newest(const QString &dir, const QStringList &filters, qint64 *mtime);

    static bool processImage(const QString &path, bool square, qreal zoom);

    QString m_root;
    QSet<QString> m_reserved;           // names handed out, whether or not the backend wrote them yet
    std::unique_ptr<QTemporaryDir> m_tmp;
    bool m_mock = false;
    QUrl m_latest;
    bool m_latestIsVideo = false;
    QUrl m_lastOpened;
};
