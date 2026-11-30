// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QString>
#include <QUrl>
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
    // Crops a saved image to its centred square in place. False on failure.
    Q_INVOKABLE bool cropToSquare(const QString &path);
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

private:
    QString uniquePath(const QString &dir, const QString &prefix, const QString &ext);
    static QString newest(const QString &dir, const QStringList &filters, qint64 *mtime);

    QString m_root;
    bool m_mock = false;
    QUrl m_latest;
    bool m_latestIsVideo = false;
    QUrl m_lastOpened;
};
