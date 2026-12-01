// SPDX-License-Identifier: GPL-3.0-or-later
#include "appmodel.h"

#include "appwindowmodel.h"
#include "imageprovider.h"
#include "session.h"
#include "settingsstore.h"

#include <QCollator>
#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QFileInfo>
#include <QFileSystemWatcher>
#include <QJSEngine>
#include <QProcess>
#include <QProcessEnvironment>
#include <QStandardPaths>
#include <algorithm>

namespace {
struct MockApp {
    const char *id, *name, *generic, *color, *glyph, *categories, *keywords;
};
// Generic, original placeholder apps for TESSERA_MOCK (no real product names).
const MockApp kMockApps[] = {
    {"phone", "Phone", "Dialer", "#34C26A", "call-start-symbolic", "Telephony", "call;dial"},
    {"messages", "Messages", "SMS", "#38D06A", "mail-send-symbolic", "Telephony", "sms;chat;text"},
    {"camera", "Camera", "Camera", "#6B6F78", "camera-photo-symbolic", "Graphics", "photo;video"},
    {"photos", "Photos", "Image Viewer", "#F2A93B", "image-x-generic-symbolic", "Graphics", "gallery;pictures"},
    {"settings", "Settings", "System Settings", "#8A8F98", "preferences-system-symbolic", "Settings", "preferences;config"},
    {"clock", "Clock", "Alarms", "#2B2D33", "alarm-symbolic", "Utility", "alarm;timer;stopwatch"},
    {"calendar", "Calendar", "Calendar", "#F0544F", "x-office-calendar-symbolic", "Office", "events;agenda"},
    {"weather", "Weather", "Forecast", "#3C8DF0", "weather-few-clouds-symbolic", "Utility", "forecast;rain"},
    {"maps", "Maps", "Maps", "#4FB477", "find-location-symbolic", "Utility", "navigation;directions"},
    {"music", "Music", "Music Player", "#F05A78", "audio-x-generic-symbolic", "AudioVideo", "songs;player"},
    {"notes", "Notes", "Notes", "#F5C542", "document-edit-symbolic", "Office", "memo;text"},
    {"calculator", "Calculator", "Calculator", "#FF9F2E", "accessories-calculator-symbolic", "Utility", "math"},
    {"files", "Files", "File Manager", "#4A90E2", "folder-symbolic", "System", "documents;folders"},
    {"browser", "Browser", "Web Browser", "#2F7BF6", "web-browser-symbolic", "Network", "web;internet"},
    {"mail", "Mail", "Email", "#3A7BF7", "mail-unread-symbolic", "Network", "email;inbox"},
    {"contacts", "Contacts", "Address Book", "#9AA0A8", "x-office-address-book-symbolic", "Office", "people;address"},
    {"terminal", "Terminal", "Terminal", "#1F2024", "utilities-terminal-symbolic", "System", "shell;console"},
    {"podcasts", "Podcasts", "Podcasts", "#9B5DE5", "media-playback-start-symbolic", "AudioVideo", "audio;episodes"},
    {"games", "Games", "Games", "#E0567A", "applications-games-symbolic", "Game", "play"},
    {"store", "Software", "Software Center", "#3E8BFF", "starred-symbolic", "System", "apps;install"},
    {"wallpapers", "Wallpapers", "Backgrounds", "#5BC0BE", "preferences-desktop-wallpaper-symbolic", "Settings", "background"},
    {"editor", "Text Editor", "Editor", "#5D6D7E", "accessories-text-editor-symbolic", "Utility", "text;code"},
};
// Quick actions of the mock apps: app id, then {id, name, icon} triples (1-3 per app).
struct MockAction {
    const char *app, *id, *name, *icon;
};
const MockAction kMockActions[] = {
    {"phone", "recents", "Recent Calls", "document-open-recent-symbolic"},
    {"phone", "new-contact", "New Contact", "contact-new-symbolic"},
    {"messages", "new-message", "New Message", "mail-message-new-symbolic"},
    {"camera", "selfie", "Take Selfie", "camera-photo-symbolic"},
    {"camera", "video", "Record Video", "camera-video-symbolic"},
    {"camera", "portrait", "Take Portrait", "avatar-default-symbolic"},
    {"photos", "recent", "Most Recent", "document-open-recent-symbolic"},
    {"photos", "favourites", "Favourites", "starred-symbolic"},
    {"settings", "wifi", "Wi-Fi", "network-wireless-symbolic"},
    {"settings", "bluetooth", "Bluetooth", "bluetooth-active-symbolic"},
    {"settings", "battery", "Battery", "battery-good-symbolic"},
    {"clock", "new-alarm", "Create Alarm", "alarm-symbolic"},
    {"clock", "timer", "Start Timer", "timer-symbolic"},
    {"clock", "stopwatch", "Start Stopwatch", "media-playback-start-symbolic"},
    {"calendar", "new-event", "New Event", "list-add-symbolic"},
    {"weather", "current", "Current Location", "find-location-symbolic"},
    {"maps", "home", "Directions Home", "go-home-symbolic"},
    {"maps", "pin", "Mark My Location", "find-location-symbolic"},
    {"music", "search", "Search", "edit-find-symbolic"},
    {"music", "shuffle", "Shuffle All", "media-playlist-shuffle-symbolic"},
    {"notes", "new-note", "New Note", "document-new-symbolic"},
    {"notes", "new-checklist", "New Checklist", "view-list-symbolic"},
    {"calculator", "copy-result", "Copy Last Result", "edit-copy-symbolic"},
    {"files", "recents", "Recents", "document-open-recent-symbolic"},
    {"files", "downloads", "Downloads", "folder-download-symbolic"},
    {"browser", "new-tab", "New Tab", "tab-new-symbolic"},
    {"browser", "private-tab", "New Private Tab", "security-high-symbolic"},
    {"mail", "new-message", "New Message", "mail-message-new-symbolic"},
    {"mail", "inbox", "Inbox", "mail-unread-symbolic"},
    {"contacts", "new-contact", "New Contact", "contact-new-symbolic"},
    {"terminal", "new-window", "New Window", "window-new-symbolic"},
    {"podcasts", "resume", "Resume", "media-playback-start-symbolic"},
    {"games", "continue", "Continue Playing", "media-playback-start-symbolic"},
    {"store", "updates", "Updates", "software-update-available-symbolic"},
    {"store", "search", "Search", "edit-find-symbolic"},
    {"wallpapers", "new-wallpaper", "Add Wallpaper", "list-add-symbolic"},
    {"editor", "new-document", "New Document", "document-new-symbolic"},
};
} // namespace

AppModel *AppModel::instance()
{
    static AppModel *m = new AppModel;
    return m;
}

AppModel *AppModel::create(QQmlEngine *, QJSEngine *)
{
    auto *m = instance();
    QJSEngine::setObjectOwnership(m, QJSEngine::CppOwnership);
    return m;
}

AppModel::AppModel(QObject *parent)
    : QAbstractListModel(parent)
    , m_mock(Session::instance()->mock() && qEnvironmentVariableIsEmpty("TESSERA_APPLICATIONS_DIRS"))
{
    m_reloadTimer.setSingleShot(true);
    m_reloadTimer.setInterval(500);
    connect(&m_reloadTimer, &QTimer::timeout, this, &AppModel::reload);
    loadUsage();
    // Settings > Home Screen > Reset Launch History removes `usage` from the store: follow it (and any
    // other external edit). Our own writes leave the store equal to m_usage, so they change nothing here.
    connect(SettingsStore::instance(), &SettingsStore::changed, this, [this](const QString &key) {
        if (!key.isEmpty() && key != QLatin1String("usage"))
            return;
        const QHash<QString, Usage> before = m_usage;
        loadUsage();
        bool same = before.size() == m_usage.size();
        for (auto it = before.cbegin(); same && it != before.cend(); ++it) {
            const auto o = m_usage.constFind(it.key());
            same = o != m_usage.cend() && o->count == it->count && o->last == it->last;
        }
        if (!same && !m_apps.isEmpty())
            Q_EMIT dataChanged(index(0), index(int(m_apps.size()) - 1), {LastLaunchedRole, LaunchCountRole});
    });
    reload();
}

int AppModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_apps.size());
}

QHash<int, QByteArray> AppModel::roleNames() const
{
    return {
        {AppIdRole, "appId"},
        {NameRole, "name"},
        {GenericNameRole, "genericName"},
        {CommentRole, "comment"},
        {IconRole, "icon"},
        {IconSourceRole, "iconSource"},
        {CategoriesRole, "categories"},
        {KeywordsRole, "keywords"},
        {DesktopFileRole, "desktopFile"},
        {TerminalRole, "terminal"},
        {ColorRole, "color"},
        {GlyphRole, "glyph"},
        {AddedAtRole, "addedAt"},
        {LastLaunchedRole, "lastLaunched"},
        {LaunchCountRole, "launchCount"},
        {ActionsRole, "actions"},
    };
}

QVariant AppModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_apps.size())
        return {};
    const App &a = m_apps.at(index.row());
    switch (role) {
    case Qt::DisplayRole:
    case NameRole: return a.entry.name;
    case AppIdRole: return a.entry.id;
    case GenericNameRole: return a.entry.genericName;
    case CommentRole: return a.entry.comment;
    case IconRole: return a.entry.icon;
    case IconSourceRole:
        return TesseraImageProvider::appIconUrl(a.entry.id, a.entry.icon, a.color, a.glyph, a.entry.name);
    case CategoriesRole: return a.entry.categories;
    case KeywordsRole: return a.entry.keywords;
    case DesktopFileRole: return a.entry.path;
    case TerminalRole: return a.entry.terminal;
    case ColorRole: return a.color;
    case GlyphRole: return a.glyph;
    case AddedAtRole: return a.addedAt;
    case LastLaunchedRole: return lastLaunched(a.entry.id);
    case LaunchCountRole: return launchCount(a.entry.id);
    case ActionsRole: return actions(a.entry.id);
    default: return {};
    }
}

QVariantMap AppModel::get(int row) const
{
    QVariantMap m;
    if (row < 0 || row >= m_apps.size())
        return m;
    const auto roles = roleNames();
    for (auto it = roles.cbegin(); it != roles.cend(); ++it)
        m.insert(QString::fromUtf8(it.value()), data(index(row), it.key()));
    return m;
}

QVariantMap AppModel::app(const QString &appId) const
{
    return get(indexOf(appId));
}

int AppModel::indexOf(const QString &appId) const
{
    for (int i = 0; i < m_apps.size(); ++i)
        if (m_apps.at(i).entry.id == appId)
            return i;
    return -1;
}

const AppModel::App *AppModel::find(const QString &appId) const
{
    const int i = indexOf(appId);
    return i < 0 ? nullptr : &m_apps.at(i);
}

QVariantList AppModel::search(const QString &query, int limit) const
{
    const QString q = query.trimmed();
    QList<QPair<int, int>> scored; // score, row
    for (int i = 0; i < m_apps.size(); ++i) {
        const DesktopEntry &e = m_apps.at(i).entry;
        int score = 0;
        if (q.isEmpty())
            score = 1;
        else if (e.name.startsWith(q, Qt::CaseInsensitive))
            score = 100;
        else if (e.name.contains(QLatin1Char(' ') + q, Qt::CaseInsensitive))
            score = 80;
        else if (e.name.contains(q, Qt::CaseInsensitive))
            score = 60;
        else if (e.genericName.contains(q, Qt::CaseInsensitive))
            score = 40;
        else if (std::any_of(e.keywords.cbegin(), e.keywords.cend(),
                             [&](const QString &k) { return k.startsWith(q, Qt::CaseInsensitive); }))
            score = 30;
        else if (e.id.contains(q, Qt::CaseInsensitive))
            score = 10;
        if (score > 0)
            scored.append({score, i});
    }
    std::stable_sort(scored.begin(), scored.end(), [](auto a, auto b) { return a.first > b.first; });
    QVariantList out;
    for (const auto &s : std::as_const(scored)) {
        if (limit > 0 && out.size() >= limit)
            break;
        QVariantMap m = get(s.second);
        m.insert(QStringLiteral("score"), s.first);
        out << m;
    }
    return out;
}

QStringList AppModel::applicationDirs() const
{
    if (!m_dirsOverride.isEmpty())
        return m_dirsOverride;
    const QString env = qEnvironmentVariable("TESSERA_APPLICATIONS_DIRS");
    if (!env.isEmpty())
        return env.split(QLatin1Char(':'), Qt::SkipEmptyParts);
    return QStandardPaths::standardLocations(QStandardPaths::ApplicationsLocation);
}

void AppModel::setApplicationDirs(const QStringList &dirs)
{
    m_dirsOverride = dirs;
    m_mock = false;
    reload();
}

void AppModel::reload()
{
    beginResetModel();
    m_apps.clear();
    if (m_mock)
        loadMock();
    else
        loadDesktopFiles();
    endResetModel();
    Q_EMIT countChanged();
}

void AppModel::loadMock()
{
    for (const MockApp &m : kMockApps) {
        App a;
        a.entry.id = QStringLiteral("org.tessera.mock.") + QLatin1String(m.id);
        a.entry.name = QString::fromUtf8(m.name);
        a.entry.genericName = QString::fromUtf8(m.generic);
        a.entry.type = QStringLiteral("Application");
        a.entry.exec = QStringLiteral("true");
        a.entry.categories = QString::fromUtf8(m.categories).split(QLatin1Char(';'));
        a.entry.keywords = QString::fromUtf8(m.keywords).split(QLatin1Char(';'));
        a.entry.valid = true;
        a.color = QString::fromUtf8(m.color);
        a.glyph = QString::fromUtf8(m.glyph);
        for (const MockAction &ma : kMockActions) {
            if (qstrcmp(ma.app, m.id) != 0)
                continue;
            a.entry.actions << DesktopEntry::Action{QString::fromUtf8(ma.id), QString::fromUtf8(ma.name),
                                                    QString::fromUtf8(ma.icon), QStringLiteral("true")};
        }
        m_apps << a;
    }
    // Mock list keeps its curated order (home screen layout), not alphabetical.
}

void AppModel::loadDesktopFiles()
{
    const QStringList dirs = applicationDirs();
    QHash<QString, bool> seen;
    const QStringList desktops = {QStringLiteral("Tessera")};

    if (!m_watcher) {
        m_watcher = new QFileSystemWatcher(this);
        connect(m_watcher, &QFileSystemWatcher::directoryChanged, this, [this] { m_reloadTimer.start(); });
    }
    if (!m_watcher->directories().isEmpty())
        m_watcher->removePaths(m_watcher->directories());

    for (const QString &dir : dirs) {
        if (!QFileInfo(dir).isDir())
            continue;
        m_watcher->addPath(dir);
        QDirIterator it(dir, {QStringLiteral("*.desktop")}, QDir::Files, QDirIterator::Subdirectories);
        while (it.hasNext()) {
            const QString path = it.next();
            // desktop file id: relative path with '/' -> '-', minus ".desktop"
            QString id = QDir(dir).relativeFilePath(path);
            id.chop(int(qstrlen(".desktop")));
            id.replace(QLatin1Char('/'), QLatin1Char('-'));
            if (seen.contains(id))
                continue; // earlier dirs take precedence (XDG_DATA_HOME first)
            seen.insert(id, true);
            DesktopEntry e = DesktopEntry::parse(path, id);
            if (!e.shouldShow(desktops))
                continue;
            const QFileInfo fi(path);
            const QDateTime born = fi.birthTime().isValid() ? fi.birthTime() : fi.lastModified();
            m_apps << App{e, QString(), QString(), born.isValid() ? born.toMSecsSinceEpoch() : 0};
        }
    }
    QCollator coll;
    coll.setCaseSensitivity(Qt::CaseInsensitive);
    std::sort(m_apps.begin(), m_apps.end(),
              [&](const App &a, const App &b) { return coll.compare(a.entry.name, b.entry.name) < 0; });
}

QStringList AppModel::childEnvironment()
{
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    for (const char *k : {"QT_SCALE_FACTOR", "QT_SCREEN_SCALE_FACTORS", "QT_SCALE_FACTOR_ROUNDING_POLICY",
                          "QT_QPA_EGLFS_INTEGRATION", "QT_QPA_EGLFS_KMS_CONFIG", "QT_QPA_EGLFS_HIDECURSOR",
                          "QT_QPA_EGLFS_ALWAYS_SET_MODE", "QT_QPA_GENERIC_PLUGINS", "QT_QUICK_BACKEND",
                          "QT_IM_MODULE", "QT_IM_MODULES", "QSG_RENDER_LOOP", "QT_WAYLAND_SHELL_INTEGRATION", "DISPLAY"})
        env.remove(QLatin1String(k));
    const QString socket = Session::instance()->socketName();
    if (!socket.isEmpty())
        env.insert(QStringLiteral("WAYLAND_DISPLAY"), socket);
    env.insert(QStringLiteral("XDG_SESSION_TYPE"), QStringLiteral("wayland"));
    env.insert(QStringLiteral("QT_QPA_PLATFORM"), QStringLiteral("wayland"));
    env.insert(QStringLiteral("GDK_BACKEND"), QStringLiteral("wayland"));
    env.insert(QStringLiteral("SDL_VIDEODRIVER"), QStringLiteral("wayland"));
    env.insert(QStringLiteral("MOZ_ENABLE_WAYLAND"), QStringLiteral("1"));
    env.insert(QStringLiteral("CLUTTER_BACKEND"), QStringLiteral("wayland"));
    // The shell draws the in-call screen; telephony apps only dial (apps-comm 3.7, S-1b).
    env.insert(QStringLiteral("TESSERA_SHELL_CALL_UI"), QStringLiteral("1"));
    if (!env.contains(QStringLiteral("XDG_CURRENT_DESKTOP")))
        env.insert(QStringLiteral("XDG_CURRENT_DESKTOP"), QStringLiteral("Tessera"));
    return env.toStringList();
}

bool AppModel::startProcess(const QStringList &argv, const QString &appId)
{
    if (argv.isEmpty())
        return false;
    QProcess p;
    p.setProgram(argv.first());
    p.setArguments(argv.mid(1));
    p.setEnvironment(childEnvironment());
    p.setWorkingDirectory(QDir::homePath());
    p.setStandardInputFile(QProcess::nullDevice());
    qint64 pid = 0;
    if (!p.startDetached(&pid)) {
        Q_EMIT launchFailed(appId, QStringLiteral("could not start %1").arg(argv.first()));
        return false;
    }
    if (!appId.isEmpty())
        m_pidToApp.insert(pid, appId);
    return true;
}

int AppModel::launchCount(const QString &appId) const
{
    return m_usage.value(appId).count;
}

qint64 AppModel::lastLaunched(const QString &appId) const
{
    return m_usage.value(appId).last;
}

QStringList AppModel::recentApps(int limit) const
{
    QList<QPair<qint64, QString>> items;
    for (auto it = m_usage.cbegin(); it != m_usage.cend(); ++it)
        if (it.value().last > 0 && indexOf(it.key()) >= 0)
            items.append({it.value().last, it.key()});
    std::sort(items.begin(), items.end(), [](const auto &a, const auto &b) {
        return a.first != b.first ? a.first > b.first : a.second < b.second;
    });
    QStringList out;
    for (const auto &p : std::as_const(items)) {
        if (limit > 0 && out.size() >= limit)
            break;
        out << p.second;
    }
    return out;
}

void AppModel::clearUsage()
{
    m_usage.clear();
    SettingsStore::instance()->remove(QStringLiteral("usage"));
    if (!m_apps.isEmpty())
        Q_EMIT dataChanged(index(0), index(int(m_apps.size()) - 1), {LastLaunchedRole, LaunchCountRole});
}

void AppModel::loadUsage()
{
    m_usage.clear();
    const QVariantMap u = SettingsStore::instance()->value(QStringLiteral("usage")).toMap();
    for (auto it = u.cbegin(); it != u.cend(); ++it) {
        const QVariantMap e = it.value().toMap();
        m_usage.insert(it.key(), {e.value(QStringLiteral("count")).toInt(), e.value(QStringLiteral("last")).toLongLong()});
    }
}

void AppModel::recordLaunch(const QString &appId)
{
    Usage &u = m_usage[appId];
    ++u.count;
    u.last = QDateTime::currentMSecsSinceEpoch();
    QVariantMap all;
    for (auto it = m_usage.cbegin(); it != m_usage.cend(); ++it)
        all.insert(it.key(), QVariantMap{{QStringLiteral("count"), it.value().count},
                                         {QStringLiteral("last"), it.value().last}});
    SettingsStore::instance()->setValue(QStringLiteral("usage"), all, true);
    const int row = indexOf(appId);
    if (row >= 0)
        Q_EMIT dataChanged(index(row), index(row), {LastLaunchedRole, LaunchCountRole});
    Q_EMIT launchCountChanged(appId);
}

bool AppModel::launch(const QString &appId)
{
    AppWindowModel *windows = AppWindowModel::instance();
    const int existing = windows->findByAppId(appId);
    if (existing >= 0) {
        windows->activate(existing);
        recordLaunch(appId);
        Q_EMIT launched(appId);
        return true;
    }
    const App *a = find(appId);
    if (!a) {
        Q_EMIT launchFailed(appId, QStringLiteral("unknown app"));
        return false;
    }
    if (m_mock) {
        windows->addMockWindow(appId, a->entry.name, a->color);
        recordLaunch(appId);
        Q_EMIT launched(appId);
        return true;
    }
    QStringList argv = a->entry.commandLine();
    if (a->entry.terminal) {
        const QString term = qEnvironmentVariable("TERMINAL", QStringLiteral("foot"));
        argv = QStringList{term, QStringLiteral("-e")} + argv;
    }
    if (!startProcess(argv, appId))
        return false;
    recordLaunch(appId);
    Q_EMIT launched(appId);
    return true;
}

QVariantList AppModel::actions(const QString &appId) const
{
    QVariantList out;
    const App *a = find(appId);
    if (!a)
        return out;
    for (const DesktopEntry::Action &act : a->entry.actions)
        out << QVariantMap{{QStringLiteral("id"), act.id}, {QStringLiteral("name"), act.name},
                           {QStringLiteral("icon"), act.icon}};
    return out;
}

bool AppModel::launchAction(const QString &appId, const QString &actionId)
{
    const App *a = find(appId);
    if (!a) {
        Q_EMIT launchFailed(appId, QStringLiteral("unknown app"));
        return false;
    }
    const bool known = std::any_of(a->entry.actions.cbegin(), a->entry.actions.cend(),
                                   [&](const DesktopEntry::Action &x) { return x.id == actionId; });
    if (!known) {
        Q_EMIT launchFailed(appId, QStringLiteral("unknown action %1").arg(actionId));
        return false;
    }
    if (m_mock) {
        if (!launch(appId))
            return false;
        Q_EMIT actionLaunched(appId, actionId);
        return true;
    }
    QStringList argv = a->entry.actionCommandLine(actionId);
    if (argv.isEmpty()) // an action without Exec is activated through D-Bus; start the app instead
        argv = a->entry.commandLine();
    if (a->entry.terminal) {
        const QString term = qEnvironmentVariable("TERMINAL", QStringLiteral("foot"));
        argv = QStringList{term, QStringLiteral("-e")} + argv;
    }
    const int existing = AppWindowModel::instance()->findByAppId(appId);
    if (existing >= 0)
        AppWindowModel::instance()->activate(existing);
    if (!startProcess(argv, appId))
        return false;
    recordLaunch(appId);
    Q_EMIT launched(appId);
    Q_EMIT actionLaunched(appId, actionId);
    return true;
}

QString AppModel::handlerFor(const QString &mimeType) const
{
    for (const App &a : m_apps)
        if (a.entry.mimeTypes.contains(mimeType, Qt::CaseInsensitive))
            return a.entry.id;
    return {};
}

bool AppModel::launchWithUrl(const QString &appId, const QString &url)
{
    const App *a = find(appId);
    if (!a) {
        Q_EMIT launchFailed(appId, QStringLiteral("unknown app"));
        return false;
    }
    if (m_mock)
        return launch(appId);
    QStringList argv = a->entry.commandLine({url});
    if (a->entry.terminal) {
        const QString term = qEnvironmentVariable("TERMINAL", QStringLiteral("foot"));
        argv = QStringList{term, QStringLiteral("-e")} + argv;
    }
    const int existing = AppWindowModel::instance()->findByAppId(appId);
    if (existing >= 0)
        AppWindowModel::instance()->activate(existing);
    // A running single-instance app forwards the URL itself; the new process exits quickly.
    if (!startProcess(argv, appId))
        return false;
    recordLaunch(appId);
    Q_EMIT launched(appId);
    return true;
}

bool AppModel::launchCommand(const QString &commandLine)
{
    return startProcess(QProcess::splitCommand(commandLine), QString());
}

QString AppModel::resolveAppId(qint64 pid, const QString &waylandAppId) const
{
    if (!waylandAppId.isEmpty()) {
        if (indexOf(waylandAppId) >= 0)
            return waylandAppId;
        for (const App &a : m_apps) {
            if (a.entry.startupWmClass.compare(waylandAppId, Qt::CaseInsensitive) == 0
                || a.entry.id.compare(waylandAppId, Qt::CaseInsensitive) == 0
                || a.entry.id.endsWith(QLatin1Char('.') + waylandAppId, Qt::CaseInsensitive))
                return a.entry.id;
        }
    }
    if (m_pidToApp.contains(pid))
        return m_pidToApp.value(pid);
    return waylandAppId;
}
