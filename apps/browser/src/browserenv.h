// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QString>
#include <QStringList>
#include <QtQml/qqmlregistration.h>

// What the process knows about its environment: mock mode, web engine availability, the
// downloads folder, the URLs it was started with, and a few tiny platform helpers.
//
// Single instance: the .desktop file declares the http(s) scheme handlers with `Exec ... %u`. A
// second process started with URLs hands them to the running one over the session bus
// (org.tessera.Browser, method Open) and exits; the running one opens each in a new tab
// (`openRequested`). Mock mode skips the bus unless TESSERA_BROWSER_DBUS=1.
class BrowserEnv : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_CLASSINFO("D-Bus Interface", "org.tessera.Browser")
    Q_PROPERTY(bool mock READ mock CONSTANT)
    Q_PROPERTY(bool engineAvailable READ engineAvailable CONSTANT)
    Q_PROPERTY(QString downloadsDir READ downloadsDir CONSTANT)
    Q_PROPERTY(QString dataDir READ dataDir CONSTANT)
    Q_PROPERTY(QStringList startUrls READ startUrls CONSTANT)

public:
    explicit BrowserEnv(QObject *parent = nullptr);

    bool mock() const { return m_mock; }
    static bool engineAvailable();
    // ~/Downloads (created on demand); a throw-away temp folder in mock mode.
    QString downloadsDir() const { return m_downloads; }
    // $XDG_DATA_HOME/tessera/browser: bookmarks, history, reading list.
    QString dataDir() const;
    // URLs given on the command line (`%u`), already resolved.
    QStringList startUrls() const { return m_startUrls; }

    // ---- web engine setup (pure, unit tested)
    // Chromium switches a phone needs: honour <meta name=viewport>, touch events, pinch zoom,
    // overlay scrollbars.
    static QStringList mobileChromiumSwitches();
    // `existing` (a user-set QTWEBENGINE_CHROMIUM_FLAGS) plus every switch of `add` it does not
    // set itself; `--enable-features` lists are merged. The user's values always win.
    static QString mergedChromiumFlags(const QString &existing, const QStringList &add = mobileChromiumSwitches());
    // Switches this machine needs: --disable-dev-shm-usage when `shmDir` is not a writable
    // directory (build chroots, some containers). Chromium otherwise aborts at start with
    // "Creating shared memory in /dev/shm/... failed: Permission denied"; with the switch it
    // keeps its shared memory in the temp dir.
    static QStringList environmentChromiumSwitches(const QString &shmDir = QStringLiteral("/dev/shm"));
    // The engine's default (desktop) user agent turned into a phone one: the platform token
    // becomes "(Linux <arch>; Mobile)" and "Mobile" goes before the last product token.
    Q_INVOKABLE static QString mobileUserAgent(const QString &engineDefault);

    // ---- URLs from outside
    // Web addresses among `args` (skips argv[0] and options), resolved with UrlUtil, in order.
    static QStringList urlsFromArguments(const QStringList &args);
    // Schemes that belong to another app (tel:, mailto:, sms:, tessera-settings:, ...).
    Q_INVOKABLE static bool isExternalScheme(const QString &url);
    // "Phone", "Settings", ... for the "Opening <app>" toast.
    Q_INVOKABLE static QString externalAppName(const QString &url);
    // Hands the URL to the desktop (xdg-open). Never in mock mode (returns true there).
    Q_INVOKABLE bool openExternally(const QString &url);
    // Same as a forwarded launch: emits openRequested(url) for an address.
    Q_INVOKABLE void request(const QString &url);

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

    static bool busEnabled();

public Q_SLOTS:
    Q_SCRIPTABLE void Open(const QString &url);

Q_SIGNALS:
    void openRequested(const QString &url);

private:
    bool m_mock = false;
    QString m_downloads;
    QStringList m_startUrls;
};
