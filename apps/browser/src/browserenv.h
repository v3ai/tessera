// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QString>
#include <QtQml/qqmlregistration.h>

// What the process knows about its environment: mock mode, web engine availability,
// the downloads folder and a few tiny platform helpers.
class BrowserEnv : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool mock READ mock CONSTANT)
    Q_PROPERTY(bool engineAvailable READ engineAvailable CONSTANT)
    Q_PROPERTY(QString downloadsDir READ downloadsDir CONSTANT)
    Q_PROPERTY(QString dataDir READ dataDir CONSTANT)

public:
    explicit BrowserEnv(QObject *parent = nullptr);

    bool mock() const { return m_mock; }
    static bool engineAvailable();
    // ~/Downloads (created on demand); a throw-away temp folder in mock mode.
    QString downloadsDir() const { return m_downloads; }
    // $XDG_DATA_HOME/tessera/browser: bookmarks, history, reading list.
    QString dataDir() const;

    // "name.txt" -> "<dir>/name.txt", or "<dir>/name (1).txt" when it exists already.
    Q_INVOKABLE static QString uniquePath(const QString &dir, const QString &fileName);
    // Like uniquePath() but returns only the file name.
    Q_INVOKABLE static QString uniqueName(const QString &dir, const QString &fileName);
    // Strip path separators and control characters from a server-supplied file name.
    Q_INVOKABLE static QString sanitizedFileName(const QString &name);
    // Mock mode download: writes a small text file into downloadsDir, returns its path ("" on failure).
    Q_INVOKABLE QString writeMockDownload(const QString &fileName);
    Q_INVOKABLE void copyText(const QString &text);
    Q_INVOKABLE static QString humanSize(qint64 bytes);

private:
    bool m_mock = false;
    QString m_downloads;
};
