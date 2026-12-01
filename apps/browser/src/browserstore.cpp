// SPDX-License-Identifier: GPL-3.0-or-later
#include "browserstore.h"

#include "urlutil.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QSaveFile>
#include <QSet>
#include <QTimeZone>
#include <algorithm>

namespace {
QVariantMap entry(const QString &url, const QString &title, qint64 time)
{
    QVariantMap m;
    m[QStringLiteral("url")] = url;
    m[QStringLiteral("title")] = title.isEmpty() ? UrlUtil::displayHost(url) : title;
    m[QStringLiteral("time")] = time;
    return m;
}

QString sectionFor(const QDateTime &when, const QDateTime &now)
{
    const qint64 days = when.date().daysTo(now.date());
    if (days <= 0)
        return QStringLiteral("Today");
    if (days == 1)
        return QStringLiteral("Yesterday");
    if (days < 7)
        return QLocale::c().dayName(when.date().dayOfWeek(), QLocale::LongFormat);
    return QLocale::c().toString(when.date(), QStringLiteral("MMMM d, yyyy"));
}

QJsonArray toJson(const QVariantList &l)
{
    return QJsonArray::fromVariantList(l);
}
}

BrowserStore::BrowserStore(QObject *parent)
    : QObject(parent)
{
}

qint64 BrowserStore::now() const
{
    return m_now ? m_now : QDateTime::currentMSecsSinceEpoch();
}

int BrowserStore::indexOfUrl(const QVariantList &list, const QString &url)
{
    const QString key = UrlUtil::normalized(url);
    for (int i = 0; i < list.size(); ++i)
        if (UrlUtil::normalized(list.at(i).toMap().value(QStringLiteral("url")).toString()) == key)
            return i;
    return -1;
}

void BrowserStore::setStoragePath(const QString &path)
{
    if (m_path == path)
        return;
    m_path = path;
    load();
    Q_EMIT storagePathChanged();
}

void BrowserStore::setHistoryLimit(int n)
{
    n = qMax(1, n);
    if (n == m_historyLimit)
        return;
    m_historyLimit = n;
    pruneHistory();
    Q_EMIT historyLimitChanged();
    Q_EMIT historyChanged();
    save();
}

void BrowserStore::load()
{
    m_loading = true;
    QFile f(m_path);
    if (!m_path.isEmpty() && f.open(QIODevice::ReadOnly)) {
        const QJsonObject o = QJsonDocument::fromJson(f.readAll()).object();
        m_bookmarks = o.value(QStringLiteral("bookmarks")).toArray().toVariantList();
        m_history = o.value(QStringLiteral("history")).toArray().toVariantList();
        pruneHistory();
        m_reading = o.value(QStringLiteral("reading")).toArray().toVariantList();
        m_downloads = o.value(QStringLiteral("downloads")).toArray().toVariantList();
        m_permissions = o.value(QStringLiteral("permissions")).toObject().toVariantMap();
        m_settings = o.value(QStringLiteral("settings")).toObject().toVariantMap();
        m_tabs = o.value(QStringLiteral("tabs")).toArray().toVariantList();
        m_currentTab = o.value(QStringLiteral("currentTab")).toInt();
        ++m_settingsRevision;
        Q_EMIT settingsChanged();
        Q_EMIT permissionsChanged();
        Q_EMIT bookmarksChanged();
        Q_EMIT historyChanged();
        Q_EMIT readingListChanged();
        Q_EMIT downloadsChanged();
    }
    m_loading = false;
}

void BrowserStore::save() const
{
    if (m_path.isEmpty() || m_loading)
        return;
    QDir().mkpath(QFileInfo(m_path).absolutePath());
    QSaveFile f(m_path);
    if (!f.open(QIODevice::WriteOnly))
        return;
    QJsonObject o;
    o[QStringLiteral("version")] = 1;
    o[QStringLiteral("bookmarks")] = toJson(m_bookmarks);
    o[QStringLiteral("history")] = toJson(m_history);
    o[QStringLiteral("reading")] = toJson(m_reading);
    o[QStringLiteral("downloads")] = toJson(m_downloads);
    o[QStringLiteral("permissions")] = QJsonObject::fromVariantMap(m_permissions);
    o[QStringLiteral("settings")] = QJsonObject::fromVariantMap(m_settings);
    o[QStringLiteral("tabs")] = toJson(m_tabs);
    o[QStringLiteral("currentTab")] = m_currentTab;
    f.write(QJsonDocument(o).toJson(QJsonDocument::Compact));
    f.commit();
}

// ----------------------------------------------------------------------- tabs

void BrowserStore::setTabs(const QVariantList &tabs, int current)
{
    QVariantList clean;
    for (const QVariant &v : tabs) {
        const QVariantMap in = v.toMap();
        if (in.value(QStringLiteral("private")).toBool())
            continue;
        QVariantMap t;
        t[QStringLiteral("url")] = in.value(QStringLiteral("url")).toString();
        t[QStringLiteral("title")] = in.value(QStringLiteral("title")).toString();
        clean.append(t);
    }
    const int cur = clean.isEmpty() ? 0 : qBound(0, current, int(clean.size()) - 1);
    if (clean == m_tabs && cur == m_currentTab)
        return;
    m_tabs = clean;
    m_currentTab = cur;
    save();
}

// ------------------------------------------------------------------ bookmarks

bool BrowserStore::isBookmarked(const QString &url) const
{
    return indexOfUrl(m_bookmarks, url) >= 0;
}

bool BrowserStore::addBookmark(const QString &url, const QString &title)
{
    if (UrlUtil::isStart(url) || isBookmarked(url))
        return false;
    m_bookmarks.prepend(entry(url, title, now()));
    Q_EMIT bookmarksChanged();
    save();
    return true;
}

void BrowserStore::removeBookmark(const QString &url)
{
    const int i = indexOfUrl(m_bookmarks, url);
    if (i < 0)
        return;
    m_bookmarks.removeAt(i);
    Q_EMIT bookmarksChanged();
    save();
}

bool BrowserStore::toggleBookmark(const QString &url, const QString &title)
{
    if (isBookmarked(url)) {
        removeBookmark(url);
        return false;
    }
    return addBookmark(url, title);
}

// -------------------------------------------------------------------- history

void BrowserStore::recordVisit(const QString &url, const QString &title)
{
    if (UrlUtil::isStart(url) || url.startsWith(QLatin1String("about:")))
        return;
    int visits = 1;
    QString t = title;
    const QString key = UrlUtil::normalized(url);
    const QDate today = QDateTime::fromMSecsSinceEpoch(now()).date();
    for (int i = 0; i < m_history.size(); ++i) {
        const QVariantMap old = m_history.at(i).toMap();
        const QDate day = QDateTime::fromMSecsSinceEpoch(old.value(QStringLiteral("time")).toLongLong()).date();
        if (day != today)
            break;                 // newest first: everything below is from an earlier day
        if (UrlUtil::normalized(old.value(QStringLiteral("url")).toString()) != key)
            continue;
        visits = old.value(QStringLiteral("visits")).toInt() + 1;
        if (t.isEmpty())
            t = old.value(QStringLiteral("title")).toString();
        m_history.removeAt(i);
        break;
    }
    QVariantMap e = entry(url, t, now());
    e[QStringLiteral("visits")] = visits;
    m_history.prepend(e);
    pruneHistory();
    Q_EMIT historyChanged();
    save();
}

bool BrowserStore::pruneHistory()
{
    const int before = m_history.size();
    const qint64 oldest = now() - qint64(HistoryMaxAgeDays) * 24 * 3600 * 1000;
    m_history.erase(std::remove_if(m_history.begin(), m_history.end(), [oldest](const QVariant &v) {
        return v.toMap().value(QStringLiteral("time")).toLongLong() < oldest;
    }), m_history.end());
    while (m_history.size() > m_historyLimit)
        m_history.removeLast();
    return m_history.size() != before;
}

QVariantList BrowserStore::historyEntries(const QString &filter) const
{
    const QDateTime nowDt = QDateTime::fromMSecsSinceEpoch(now());
    const QString f = filter.trimmed();
    QVariantList out;
    for (const QVariant &v : m_history) {
        QVariantMap m = v.toMap();
        if (!f.isEmpty() && !m.value(QStringLiteral("title")).toString().contains(f, Qt::CaseInsensitive)
            && !m.value(QStringLiteral("url")).toString().contains(f, Qt::CaseInsensitive))
            continue;
        m[QStringLiteral("section")] = sectionFor(QDateTime::fromMSecsSinceEpoch(m.value(QStringLiteral("time")).toLongLong()), nowDt);
        m[QStringLiteral("subtitle")] = UrlUtil::shortUrl(m.value(QStringLiteral("url")).toString());
        m[QStringLiteral("timeText")] = QLocale().toString(QDateTime::fromMSecsSinceEpoch(m.value(QStringLiteral("time")).toLongLong()).time(), QLocale::ShortFormat);
        out.append(m);
    }
    return out;
}

void BrowserStore::removeHistory(const QString &url, qint64 time)
{
    const QString key = UrlUtil::normalized(url);
    const int before = m_history.size();
    m_history.erase(std::remove_if(m_history.begin(), m_history.end(), [&](const QVariant &v) {
        const QVariantMap m = v.toMap();
        return UrlUtil::normalized(m.value(QStringLiteral("url")).toString()) == key
            && (time < 0 || m.value(QStringLiteral("time")).toLongLong() == time);
    }), m_history.end());
    if (m_history.size() == before)
        return;
    Q_EMIT historyChanged();
    save();
}

int BrowserStore::clearRecentHistory(const QString &range)
{
    const QDateTime nowDt = QDateTime::fromMSecsSinceEpoch(now());
    qint64 since = 0;
    if (range == QLatin1String("hour"))
        since = now() - 3600 * 1000;
    else if (range == QLatin1String("today"))
        since = QDateTime(nowDt.date(), QTime(0, 0)).toMSecsSinceEpoch();
    else if (range == QLatin1String("yesterday"))
        since = QDateTime(nowDt.date().addDays(-1), QTime(0, 0)).toMSecsSinceEpoch();
    else if (range != QLatin1String("all"))
        return 0;
    const int before = m_history.size();
    m_history.erase(std::remove_if(m_history.begin(), m_history.end(), [since](const QVariant &v) {
        return v.toMap().value(QStringLiteral("time")).toLongLong() >= since;
    }), m_history.end());
    const int removed = before - m_history.size();
    if (removed > 0) {
        Q_EMIT historyChanged();
        save();
    }
    return removed;
}

void BrowserStore::clearHistory()
{
    if (m_history.isEmpty())
        return;
    m_history.clear();
    Q_EMIT historyChanged();
    save();
}

// --------------------------------------------------------------- reading list

bool BrowserStore::isInReadingList(const QString &url) const
{
    return indexOfUrl(m_reading, url) >= 0;
}

bool BrowserStore::addToReadingList(const QString &url, const QString &title)
{
    if (UrlUtil::isStart(url) || isInReadingList(url))
        return false;
    QVariantMap e = entry(url, title, now());
    e[QStringLiteral("read")] = false;
    m_reading.prepend(e);
    Q_EMIT readingListChanged();
    save();
    return true;
}

void BrowserStore::removeFromReadingList(const QString &url)
{
    const int i = indexOfUrl(m_reading, url);
    if (i < 0)
        return;
    m_reading.removeAt(i);
    Q_EMIT readingListChanged();
    save();
}

void BrowserStore::setRead(const QString &url, bool read)
{
    const int i = indexOfUrl(m_reading, url);
    if (i < 0)
        return;
    QVariantMap e = m_reading.at(i).toMap();
    e[QStringLiteral("read")] = read;
    m_reading[i] = e;
    Q_EMIT readingListChanged();
    save();
}

// ------------------------------------------------------------------ downloads

void BrowserStore::addDownload(const QString &name, const QString &path, qint64 size)
{
    QVariantMap e;
    e[QStringLiteral("name")] = name;
    e[QStringLiteral("path")] = path;
    e[QStringLiteral("size")] = size;
    e[QStringLiteral("time")] = now();
    m_downloads.prepend(e);
    while (m_downloads.size() > 100)
        m_downloads.removeLast();
    Q_EMIT downloadsChanged();
    save();
}

void BrowserStore::removeDownload(const QString &path)
{
    for (int i = 0; i < m_downloads.size(); ++i) {
        if (m_downloads.at(i).toMap().value(QStringLiteral("path")).toString() == path) {
            m_downloads.removeAt(i);
            Q_EMIT downloadsChanged();
            save();
            return;
        }
    }
}

void BrowserStore::clearDownloads()
{
    if (m_downloads.isEmpty())
        return;
    m_downloads.clear();
    Q_EMIT downloadsChanged();
    save();
}

// ---------------------------------------------------------------- suggestions

QVariantList BrowserStore::suggest(const QString &query, int limit) const
{
    const QString q = query.trimmed().toLower();
    if (q.isEmpty() || limit <= 0)
        return {};
    struct Hit { int score; QVariantMap e; };
    QList<Hit> hits;
    QSet<QString> seen;

    auto scoreOf = [&q](const QVariantMap &m, bool bookmark, int visits) {
        const QString url = m.value(QStringLiteral("url")).toString();
        const QString host = UrlUtil::displayHost(url).toLower();
        const QString title = m.value(QStringLiteral("title")).toString().toLower();
        int s = 0;
        if (host.startsWith(q))
            s = 100;
        else if (host.contains(q))
            s = 60;
        if (title.startsWith(q))
            s = qMax(s, 70);
        else if (title.contains(q))
            s = qMax(s, 40);
        if (s == 0 && url.toLower().contains(q))
            s = 20;
        if (s == 0)
            return 0;
        return s + (bookmark ? 30 : 0) + qMin(visits, 10);
    };

    for (const QVariant &v : m_bookmarks) {
        QVariantMap m = v.toMap();
        const int s = scoreOf(m, true, 0);
        if (!s)
            continue;
        m[QStringLiteral("kind")] = QStringLiteral("bookmark");
        seen.insert(UrlUtil::normalized(m.value(QStringLiteral("url")).toString()));
        hits.append({ s, m });
    }
    int rank = 0;
    for (const QVariant &v : m_history) {
        QVariantMap m = v.toMap();
        const QString key = UrlUtil::normalized(m.value(QStringLiteral("url")).toString());
        ++rank;
        if (seen.contains(key))
            continue;
        const int s = scoreOf(m, false, m.value(QStringLiteral("visits")).toInt());
        if (!s)
            continue;
        m[QStringLiteral("kind")] = QStringLiteral("history");
        seen.insert(key);                        // older days' entries of the same page
        hits.append({ s * 1000 - rank, m });      // recency breaks ties
    }
    // bookmarks scored below the x1000 scale: normalise
    for (Hit &h : hits)
        if (h.e.value(QStringLiteral("kind")).toString() == QLatin1String("bookmark"))
            h.score *= 1000;
    std::stable_sort(hits.begin(), hits.end(), [](const Hit &a, const Hit &b) { return a.score > b.score; });
    QVariantList out;
    for (const Hit &h : std::as_const(hits)) {
        QVariantMap m = h.e;
        m[QStringLiteral("subtitle")] = UrlUtil::shortUrl(m.value(QStringLiteral("url")).toString());
        out.append(m);
        if (out.size() >= limit)
            break;
    }
    return out;
}

// ---------------------------------------------------------------- permissions

QString BrowserStore::permission(const QString &host, const QString &kind) const
{
    return m_permissions.value(host.toLower() + QLatin1Char(' ') + kind).toString();
}

void BrowserStore::setPermission(const QString &host, const QString &kind, const QString &decision)
{
    const QString key = host.toLower() + QLatin1Char(' ') + kind;
    if (decision != QLatin1String("allow") && decision != QLatin1String("deny")) {
        if (!m_permissions.remove(key))
            return;
    } else {
        if (m_permissions.value(key).toString() == decision)
            return;
        m_permissions[key] = decision;
    }
    Q_EMIT permissionsChanged();
    save();
}

void BrowserStore::clearPermissions()
{
    if (m_permissions.isEmpty())
        return;
    m_permissions.clear();
    Q_EMIT permissionsChanged();
    save();
}

// ------------------------------------------------------------------- settings

QVariant BrowserStore::setting(const QString &key, const QVariant &fallback) const
{
    return m_settings.value(key, fallback);
}

void BrowserStore::setSetting(const QString &key, const QVariant &value)
{
    if (m_settings.value(key) == value)
        return;
    m_settings[key] = value;
    ++m_settingsRevision;
    Q_EMIT settingsChanged();
    save();
}

// ----------------------------------------------------------------------- mock

void BrowserStore::seedMock()
{
    // 2026-03-14 12:00 UTC: stable "Today" / "Yesterday" labels in screenshots.
    const qint64 base = QDateTime(QDate(2026, 3, 14), QTime(12, 0), QTimeZone::utc()).toMSecsSinceEpoch();
    m_now = base;
    m_loading = true;
    m_bookmarks.clear();
    m_history.clear();
    m_reading.clear();
    m_downloads.clear();
    const qint64 h = 3600 * 1000;
    const struct { const char *url; const char *title; } marks[] = {
        { "https://orchard.example/", "Orchard - field notes" },
        { "https://kiln.example/", "Kiln Weekly" },
        { "https://harbor.example/tides", "Harbor tide tables" },
        { "https://lumen.example/", "Lumen Maps" },
        { "https://pebble.example/", "Pebble Recipes" },
        { "https://atlas.example/", "Atlas of small things" },
    };
    int i = 0;
    for (const auto &m : marks)
        m_bookmarks.append(entry(QString::fromLatin1(m.url), QString::fromLatin1(m.title), base - (i++) * 24 * h));
    const struct { const char *url; const char *title; int ago; int visits; } hist[] = {
        { "https://orchard.example/", "Orchard - field notes", 1, 6 },
        { "https://orchard.example/pruning-in-march", "Pruning in March - Orchard", 2, 2 },
        { "https://kiln.example/issue-41", "Kiln Weekly, issue 41", 3, 1 },
        { "https://harbor.example/tides", "Harbor tide tables", 20, 3 },
        { "https://pebble.example/lentil-soup", "Lentil soup - Pebble Recipes", 27, 1 },
        { "https://lumen.example/route/12", "Route 12 - Lumen Maps", 52, 1 },
        { "https://atlas.example/", "Atlas of small things", 80, 2 },
        { "https://orchard.example/grafting", "Grafting basics - Orchard", 120, 1 },
    };
    for (const auto &e : hist) {
        QVariantMap m = entry(QString::fromLatin1(e.url), QString::fromLatin1(e.title), base - e.ago * h);
        m[QStringLiteral("visits")] = e.visits;
        m_history.append(m);
    }
    {
        QVariantMap a = entry(QStringLiteral("https://kiln.example/essays/slow-software"), QStringLiteral("In praise of slow software"), base - 30 * h);
        a[QStringLiteral("read")] = false;
        QVariantMap b = entry(QStringLiteral("https://atlas.example/moss"), QStringLiteral("A field guide to moss"), base - 50 * h);
        b[QStringLiteral("read")] = true;
        m_reading << a << b;
    }
    {
        QVariantMap d;
        d[QStringLiteral("name")] = QStringLiteral("tide-tables-2026.pdf");
        d[QStringLiteral("path")] = QStringLiteral("/mock/Downloads/tide-tables-2026.pdf");
        d[QStringLiteral("size")] = 482113;
        d[QStringLiteral("time")] = base - 5 * h;
        m_downloads << d;
    }
    m_loading = false;
    Q_EMIT bookmarksChanged();
    Q_EMIT historyChanged();
    Q_EMIT readingListChanged();
    Q_EMIT downloadsChanged();
}
