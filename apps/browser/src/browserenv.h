// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QQuickItem>
#include <QString>
#include <QStringList>
#include <QtQml/qqmlregistration.h>

#include <memory>

class QLocalServer;
class QTimer;
class QTemporaryDir;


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
    Q_PROPERTY(bool tracing READ tracing CONSTANT)
    Q_PROPERTY(int traceLevel READ traceLevel CONSTANT)
    Q_PROPERTY(bool startHidden READ startHidden CONSTANT)
    Q_PROPERTY(bool keepAlive READ keepAlive CONSTANT)
    Q_PROPERTY(QString snapshotUrl READ snapshotUrl NOTIFY snapshotChanged)
    Q_PROPERTY(QString snapshotSource READ snapshotSource NOTIFY snapshotChanged)

public:
    explicit BrowserEnv(QObject *parent = nullptr);
    ~BrowserEnv() override;

    bool mock() const { return m_mock; }
    static bool engineAvailable();
    // ~/Downloads (created on demand); a throw-away temp folder of this process in mock mode.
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

    // ---- staying alive (see launcher/launcher.cpp)
    // Started with `--background`: everything is built, Chromium runs, but no window is mapped
    // until the launcher asks (activateRequested).
    bool startHidden() const { return m_startHidden; }
    // The control socket is ours: closing the window hides it and keeps the process (and one
    // frozen page) for the next launch. Off in mock mode and with TESSERA_BROWSER_KEEPALIVE=0.
    bool keepAlive() const { return m_server != nullptr; }
    // $TESSERA_BROWSER_SOCKET, else $XDG_RUNTIME_DIR/tessera-browser.sock ("" without either).
    static QString controlSocketPath();
    // The launcher's message: the addresses of its "open" lines, resolved like command line
    // arguments; `show` is false only for a lone "ping".
    static QStringList parseControl(const QByteArray &message, bool *show = nullptr);

    // ---- memory while there is no window
    // The engine without a window is the cheapest thing to give up. Every 15 s in the
    // background: when the system's available memory is below the limit the engine ends itself
    // (tabs and the page picture are saved when the window closes; the next launch is a cold
    // start), and after `pageKeepSeconds` the frozen page is dropped (dropPagesRequested), which
    // leaves only the engine itself.
    enum BackgroundStep { Keep, DropPages, Quit };
    Q_ENUM(BackgroundStep)
    static BackgroundStep backgroundStep(qint64 availableKb, qint64 limitKb, qint64 secondsInBackground,
                                         qint64 pageKeepSeconds);
    // The shell's own rule for closing background apps (shell/src/appsuspender.h):
    // TESSERA_APP_LOWMEM_KB, else 12 % of the memory, at least 256 MB. 0 = no limit.
    static qint64 lowMemoryLimitKb(qint64 totalKb);
    // TESSERA_BROWSER_PAGE_KEEP_S, default 600; 0 = keep the frozen page as long as the engine.
    static qint64 pageKeepSeconds();
    // Called by the window when it hides (true) and shows (false).
    Q_INVOKABLE void setInBackground(bool on);

    // ---- last page picture
    // A picture of the page the user last saw, shown at the next cold start while that page
    // loads again. `item` is grabbed as it is on screen (synchronously) and stored with its
    // address under the cache dir; private tabs never get here (the caller's job, and
    // saveSnapshot("") forgets the picture).
    Q_INVOKABLE bool saveSnapshot(QQuickItem *item, const QString &url);
    Q_INVOKABLE void clearSnapshot();
    QString snapshotUrl() const { return m_snapshotUrl; }
    // file: URL of the picture ("" when there is none).
    QString snapshotSource() const { return m_snapshotSource; }
    QString snapshotDir() const;

    // ---- start-up trace (TESSERA_BROWSER_TRACE=1)
    // One line per milestone on stderr: "browser-trace: <ms since exec> <event>". The C++ side
    // reports engine-init, app, first-frame and frame bursts ("frames n=.. p50=.. p95=.. max=..
    // over20=.." after every run of frames followed by 250 ms of rest: a scroll, a fling, an
    // animation); the QML side reports view, load and paint milestones. Used by
    // apps/browser/tools/browser-perf.sh and for checks on the phone.
    static bool tracing();
    static int traceLevel() { return qEnvironmentVariableIntValue("TESSERA_BROWSER_TRACE"); }
    Q_INVOKABLE static void trace(const QString &event);
    // Same, for an event that happened at `epochMs` (e.g. a paint time read from the page).
    Q_INVOKABLE static void traceAt(const QString &event, double epochMs);
    // TESSERA_BROWSER_TRACE_SCENARIO=scroll[,quit]: once the first page is painted, synthetic
    // fingers on `item` (the web view) fling three times, drag slowly for two seconds and
    // pinch out and in. Every step is announced ("scenario fling-1", ...) and followed by its
    // "frames" line; "scenario done" ends it (and the app, with ",quit").
    Q_INVOKABLE void traceScenario(QQuickItem *item);

public Q_SLOTS:
    Q_SCRIPTABLE void Open(const QString &url);

Q_SIGNALS:
    void openRequested(const QString &url);
    // The launcher ran again: show the window (after any openRequested of the same launch).
    void activateRequested();
    // `tessera-app-browser --close`: close the window as the shell would (the process stays).
    void closeRequested();
    void snapshotChanged();
    void dropPagesRequested();

private:
    void listen();
    void checkBackground();
    void loadSnapshot();

    bool m_mock = false;
    bool m_startHidden = false;
    QTimer *m_backgroundTimer = nullptr;
    qint64 m_backgroundSince = 0;
    bool m_pagesDropped = false;
    std::unique_ptr<QTemporaryDir> m_mockDir;
    QLocalServer *m_server = nullptr;
    QString m_snapshotUrl;
    QString m_snapshotSource;
    QString m_downloads;
    QStringList m_startUrls;
};
