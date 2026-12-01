// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QSet>
#include <QTemporaryDir>
#include <memory>
#include <QString>
#include <QUrl>
#include <QImage>
#include <QVariant>
#include <QFileInfo>
#include <QDateTime>
#include <QtQml/qqmlregistration.h>

// Where the Camera app keeps what it captures, plus the few file operations the QML side needs.
//   photos  $XDG_PICTURES_DIR/Camera/IMG_20260101_120000.jpg
//   videos  $XDG_VIDEOS_DIR/Camera/VID_20260101_120000.mp4
// In mock mode (TESSERA_MOCK=1 / screenshot mode) everything lives in a private QTemporaryDir owned
// by this object (removed at exit), so tests, screenshots and consecutive runs never see each
// other's captures nor touch the user's real library. `rootDir` (or TESSERA_CAMERA_ROOT)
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
    // The image the thumbnail shows: the newest photo, or the poster frame of the newest video.
    Q_PROPERTY(QUrl latestPreview READ latestPreview NOTIFY latestChanged)
    // Bumped whenever the set of captures changes (new capture, removal): the review re-reads captures().
    Q_PROPERTY(int revision READ revision NOTIFY latestChanged)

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
    QUrl latestPreview() const { return previewFor(m_latest); }
    int revision() const { return m_revision; }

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
    // `aspect` (portrait height / width, e.g. 16/9; 0 = keep) crops to that frame shape; square is aspect 1.
    // `rotation` (0 / 90 / 180 / 270, clockwise) turns a sensor mounted sideways upright first.
    Q_INVOKABLE void processCapture(const QString &path, bool square, qreal digitalZoom = 1.0, qreal aspect = 0,
                                    int rotation = 0);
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
    // Every capture (photos and videos) as file URLs, newest first: the capture review pages these.
    Q_INVOKABLE QList<QUrl> captures() const;
    Q_INVOKABLE bool isVideo(const QUrl &file) const;
    Q_INVOKABLE QDateTime capturedAt(const QUrl &file) const { return QFileInfo(file.toLocalFile()).lastModified(); }
    // Poster frame of a video capture: <videoDir>/.posters/<name>.png. posterPathFor() is where it
    // is written (CameraScreen grabs the last viewfinder frame when a recording stops); posterFor()
    // is its URL, or an empty URL when there is none yet.
    Q_INVOKABLE QString posterPathFor(const QString &videoPath) const;
    Q_INVOKABLE QUrl posterFor(const QUrl &video) const;
    // The image to show for a capture: the photo itself, or a video's poster (empty if none).
    Q_INVOKABLE QUrl previewFor(const QUrl &file) const;
    // Writes the poster frame of a video (a grab of the last viewfinder frame) and re-scans.
    Q_INVOKABLE bool savePoster(const QString &videoPath, const QImage &image);
    // Camera settings (aspect, grid, timer, flash) in $XDG_CONFIG_HOME/tessera/camera.conf; in mock
    // mode in a file private to this process, so tests and screenshots never persist anything.
    Q_INVOKABLE QVariant setting(const QString &key, const QVariant &fallback = QVariant()) const;
    Q_INVOKABLE void setSetting(const QString &key, const QVariant &value);
    Q_INVOKABLE void clearSettings();
    // Removes a capture (and its poster) for good. False when the file could not be removed.
    Q_INVOKABLE bool remove(const QUrl &file);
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
    QString settingsPath() const;
    QString uniquePath(const QString &dir, const QString &prefix, const QString &ext);
    static QString newest(const QString &dir, const QStringList &filters, qint64 *mtime);

    static bool processImage(const QString &path, bool square, qreal zoom, qreal aspect = 0, int rotation = 0);

    QString m_root;
    QSet<QString> m_reserved;           // names handed out, whether or not the backend wrote them yet
    std::unique_ptr<QTemporaryDir> m_tmp;
    bool m_mock = false;
    QUrl m_latest;
    bool m_latestIsVideo = false;
    QUrl m_lastOpened;
    int m_revision = 0;
    qsizetype m_count = 0;
    bool m_latestPoster = false;
};
