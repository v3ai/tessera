// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QDateTime>
#include <QObject>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

// Bookmarks, history, reading list and the download log of the browser, kept in one small JSON
// file ($XDG_DATA_HOME/tessera-browser/browser.json). Private tabs never reach recordVisit().
// Without a storage path (mock mode, tests) everything lives in memory.
class BrowserStore : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QString storagePath READ storagePath WRITE setStoragePath NOTIFY storagePathChanged)
    Q_PROPERTY(QVariantList bookmarks READ bookmarks NOTIFY bookmarksChanged)
    Q_PROPERTY(QVariantList readingList READ readingList NOTIFY readingListChanged)
    Q_PROPERTY(QVariantList downloads READ downloads NOTIFY downloadsChanged)
    Q_PROPERTY(int historyCount READ historyCount NOTIFY historyChanged)
    Q_PROPERTY(int historyLimit READ historyLimit WRITE setHistoryLimit NOTIFY historyLimitChanged)
    // Bumps on every setting change: bind to it to re-read setting() in QML.
    Q_PROPERTY(int settingsRevision READ settingsRevision NOTIFY settingsChanged)

public:
    explicit BrowserStore(QObject *parent = nullptr);

    QString storagePath() const { return m_path; }
    // Loads the file when it exists; later changes are written back.
    void setStoragePath(const QString &path);
    QVariantList bookmarks() const { return m_bookmarks; }
    QVariantList readingList() const { return m_reading; }
    QVariantList downloads() const { return m_downloads; }
    int historyCount() const { return m_history.size(); }
    int historyLimit() const { return m_historyLimit; }
    int settingsRevision() const { return m_settingsRevision; }
    void setHistoryLimit(int n);

    // Fixed clock for tests and mock mode (ms since epoch); 0 = real time.
    Q_INVOKABLE void setNow(qint64 ms) { m_now = ms; }

    // ---- bookmarks
    Q_INVOKABLE bool isBookmarked(const QString &url) const;
    Q_INVOKABLE bool addBookmark(const QString &url, const QString &title);
    Q_INVOKABLE void removeBookmark(const QString &url);
    Q_INVOKABLE bool toggleBookmark(const QString &url, const QString &title);   // returns the new state

    // ---- history
    // One entry per URL (fragment ignored) per local day: a revisit the same day bumps visits,
    // refreshes the title and time and moves it to the top. Entries older than
    // HistoryMaxAgeDays are pruned, and at most historyLimit are kept.
    Q_INVOKABLE void recordVisit(const QString &url, const QString &title);
    // Newest first; `filter` matches title or URL. Each entry carries a `section` label
    // ("Today", "Yesterday", a weekday name or a date) and `timeText` (local short time).
    Q_INVOKABLE QVariantList historyEntries(const QString &filter = QString()) const;
    // Removes the entry of `url` visited at `time` (ms), or every entry of `url` when time < 0.
    Q_INVOKABLE void removeHistory(const QString &url, qint64 time = -1);
    Q_INVOKABLE void clearHistory();
    // "hour" (the last hour), "today", "yesterday" (today and yesterday) or "all"; returns how
    // many entries went.
    Q_INVOKABLE int clearRecentHistory(const QString &range);
    static constexpr int DefaultHistoryLimit = 5000;
    static constexpr int HistoryMaxAgeDays = 90;

    // ---- reading list
    Q_INVOKABLE bool isInReadingList(const QString &url) const;
    Q_INVOKABLE bool addToReadingList(const QString &url, const QString &title);
    Q_INVOKABLE void removeFromReadingList(const QString &url);
    Q_INVOKABLE void setRead(const QString &url, bool read);

    // ---- downloads
    Q_INVOKABLE void addDownload(const QString &name, const QString &path, qint64 size);
    Q_INVOKABLE void removeDownload(const QString &path);
    Q_INVOKABLE void clearDownloads();

    // ---- address bar suggestions: bookmarks first, then history, best match first.
    // Entries: {title, url, kind: "bookmark" | "history"}.
    Q_INVOKABLE QVariantList suggest(const QString &query, int limit = 6) const;

    // ---- site permissions: "allow" / "deny" remembered per host and kind ("location",
    // "camera", "microphone", "camera-microphone", "notifications"); "" = ask.
    Q_INVOKABLE QString permission(const QString &host, const QString &kind) const;
    Q_INVOKABLE void setPermission(const QString &host, const QString &kind, const QString &decision);
    Q_INVOKABLE void clearPermissions();

    // ---- browser settings (`browser.*` keys: reader size/font/theme, bar layout, ...)
    Q_INVOKABLE QVariant setting(const QString &key, const QVariant &fallback = QVariant()) const;
    Q_INVOKABLE void setSetting(const QString &key, const QVariant &value);

    // ---- open tabs (spec 5.5): [{url, title}] of the normal tabs ("" url = start page) and the
    // index of the current one; restored at the next start. Private tabs are never passed in.
    Q_INVOKABLE void setTabs(const QVariantList &tabs, int current);
    Q_INVOKABLE QVariantList savedTabs() const { return m_tabs; }
    Q_INVOKABLE int savedCurrentTab() const { return m_currentTab; }

    // Fills the store with deterministic sample data (mock mode, screenshots).
    Q_INVOKABLE void seedMock();

Q_SIGNALS:
    void settingsChanged();
    void permissionsChanged();
    void storagePathChanged();
    void bookmarksChanged();
    void readingListChanged();
    void downloadsChanged();
    void historyChanged();
    void historyLimitChanged();

private:
    qint64 now() const;
    static int indexOfUrl(const QVariantList &list, const QString &url);
    bool pruneHistory();         // age and count limits; true if anything went
    void load();
    void save() const;

    QString m_path;
    QVariantList m_bookmarks;
    QVariantList m_history;      // newest first
    QVariantList m_reading;
    QVariantList m_downloads;    // newest first
    QVariantMap m_permissions;   // "host kind" -> "allow" | "deny"
    QVariantMap m_settings;
    QVariantList m_tabs;
    int m_currentTab = 0;
    int m_settingsRevision = 0;
    int m_historyLimit = DefaultHistoryLimit;
    qint64 m_now = 0;
    bool m_loading = false;
};
