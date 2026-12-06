// SPDX-License-Identifier: GPL-3.0-or-later
#include "appmodel.h"

#include "appprewarmer.h"
#include "appwindowmodel.h"
#include "devicecapabilities.h"
#include "imageprovider.h"
#include "launchguard.h"
#include "launchsnapshots.h"
#include "session.h"
#include "settingsstore.h"

#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QFileInfo>
#include <QFileSystemWatcher>
#include <QFile>
#include <QJSEngine>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLoggingCategory>
#include <QProcess>
#include <QProcessEnvironment>
#include <QStandardPaths>
#include <algorithm>
#include <cerrno>
#include <cstring>
#include <csignal>
#include <fcntl.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

Q_LOGGING_CATEGORY(lcLaunch, "tessera.launch", QtInfoMsg)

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
    {"bash", "Bash", "Terminal", "#1F2024", "utilities-terminal-symbolic", "System", "shell;console;terminal"},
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
    {"bash", "new-window", "New Window", "window-new-symbolic"},
    {"podcasts", "resume", "Resume", "media-playback-start-symbolic"},
    {"games", "continue", "Continue Playing", "media-playback-start-symbolic"},
    {"store", "updates", "Updates", "software-update-available-symbolic"},
    {"store", "search", "Search", "edit-find-symbolic"},
    {"wallpapers", "new-wallpaper", "Add Wallpaper", "list-add-symbolic"},
    {"editor", "new-document", "New Document", "document-new-symbolic"},
};
// First-party apps whose artwork (apps/<dir>/assets/icon.svg) stands in for a mock app's tile.
const char *const kMockArtwork[] = {"phone", "messages", "camera", "photos", "settings", "clock", "calendar",
                                    "weather", "music", "notes", "calculator", "files", "browser", "contacts", "bash"};

// apps/<name>/assets/icon.svg of the source tree ($TESSERA_SOURCE_DIR, else the tree this was built
// from), "" when there is none (installed builds keep the generated tiles in mock mode).
QString mockArtwork(const char *name)
{
    if (std::none_of(std::begin(kMockArtwork), std::end(kMockArtwork),
                     [name](const char *n) { return qstrcmp(n, name) == 0; }))
        return {};
    QStringList roots;
    const QString env = qEnvironmentVariable("TESSERA_SOURCE_DIR");
    if (!env.isEmpty())
        roots << env;
#ifdef TESSERA_SOURCE_ROOT
    roots << QStringLiteral(TESSERA_SOURCE_ROOT);
#endif
    for (const QString &root : std::as_const(roots)) {
        const QString path = root + QStringLiteral("/apps/") + QLatin1String(name) + QStringLiteral("/assets/icon.svg");
        if (QFileInfo(path).isFile())
            return path;
    }
    return {};
}

// Apps whose icon shows today's date instead of their artwork.
QString dynamicIconOf(const DesktopEntry &e)
{
    if (!e.dynamicIcon.isEmpty())
        return e.dynamicIcon;
    if (e.id == QLatin1String("org.tessera.Calendar") || e.id == QLatin1String("org.tessera.mock.calendar"))
        return QStringLiteral("date");
    return {};
}

// Linux: a process that exists and is not a zombie.
bool processAlive(qint64 pid)
{
    if (pid <= 0)
        return false;
    if (::kill(pid_t(pid), 0) != 0 && errno == ESRCH)
        return false;
    QFile stat(QStringLiteral("/proc/%1/stat").arg(pid));
    if (stat.open(QIODevice::ReadOnly)) {
        const QByteArray s = stat.read(512);
        const qsizetype close = s.lastIndexOf(')');
        if (close > 0 && close + 2 < s.size() && s.at(close + 2) == 'Z')
            return false;
    }
    return true;
}

QString signature(const AppModel::App &a)
{
    const DesktopEntry &e = a.entry;
    QStringList parts{e.id, e.path, e.name, e.genericName, e.comment, e.icon, e.exec, e.startupWmClass,
                      e.categories.join(QLatin1Char(';')), e.keywords.join(QLatin1Char(';')),
                      e.mimeTypes.join(QLatin1Char(';')), e.terminal ? QStringLiteral("t") : QString(),
                      QString::number(a.addedAt), e.appImage, a.dynamicIcon,
                      e.tesseraApp ? QStringLiteral("k") : QString()};
    for (const DesktopEntry::Action &act : e.actions)
        parts << act.id << act.name << act.icon << act.exec;
    return parts.join(QChar(0x1f));
}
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
    AppPrewarmer *prewarmer = AppPrewarmer::instance();
    prewarmer->setProgramProvider([this] { return appHostProgram(); });
    // Every edge-to-edge app gets the same environment; "" asks for exactly that.
    prewarmer->setEnvironmentProvider([this] { return hostEnvironment(); });
}

QStringList AppModel::hostEnvironment() const
{
    QStringList env = childEnvironment();
    const QString insets = AppWindowModel::instance()->safeAreaInsets();
    if (!insets.isEmpty())
        env << QStringLiteral("TESSERA_SAFE_AREA=") + insets;
    return env;
}

QString AppModel::appHostProgram() const
{
    const QString name = QStringLiteral("tessera-apphost");
    const QString fromEnv = qEnvironmentVariable("TESSERA_APPHOST");
    if (!fromEnv.isEmpty())
        return fromEnv;
    for (const App &a : m_apps) {
        if (a.entry.tesseraModule.isEmpty())
            continue;
        const QStringList argv = a.entry.commandLine();
        if (argv.isEmpty())
            continue;
        QString exe = argv.first();
        if (!exe.contains(QLatin1Char('/')))
            exe = QStandardPaths::findExecutable(exe);
        const QString host = QFileInfo(exe).absolutePath() + QLatin1Char('/') + name;
        if (!exe.isEmpty() && QFileInfo(host).isExecutable())
            return host;
        break;
    }
    return QStandardPaths::findExecutable(name);
}

QJsonObject AppModel::hostMessage(const QString &appId, const QStringList &argv) const
{
    const App *a = appId.isEmpty() ? nullptr : find(appId);
    if (!a || a->entry.tesseraModule.isEmpty() || !a->entry.tesseraApp || a->entry.terminal || argv.isEmpty())
        return {};
    // Only the app's own executable (not a terminal or wrapper command line), and only a first
    // instance: a second process of a running app just forwards its arguments and exits.
    const QStringList own = a->entry.commandLine();
    if (own.isEmpty() || own.first() != argv.first() || windowFor(appId) >= 0)
        return {};
    return QJsonObject{{QStringLiteral("module"), a->entry.tesseraModule},
                       {QStringLiteral("desktopId"), a->entry.id},
                       {QStringLiteral("title"), a->entry.name},
                       {QStringLiteral("argv"), QJsonArray::fromStringList(argv)}};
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
        {IsAppImageRole, "isAppImage"},
        {AppImageIdRole, "appImageId"},
        {DynamicIconRole, "dynamicIcon"},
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
        // Artwork wins over the mock glyph; AppIcon adds appearance, tint and date.
        return TesseraImageProvider::appIconUrl(a.entry.id, a.entry.icon, a.color,
                                                a.entry.icon.isEmpty() ? a.glyph : QString(), a.entry.name,
                                                a.dynamicIcon);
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
    case IsAppImageRole: return !a.entry.appImage.isEmpty();
    case AppImageIdRole: return a.entry.appImage;
    case DynamicIconRole: return a.dynamicIcon;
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
    if (!m_mock) {
        QList<App> apps = scanDesktopFiles();
        // A watched directory changes for many reasons (editor temp files, unrelated installs): keep the
        // model (and every delegate) when the visible list is the same.
        if (!m_apps.isEmpty() && sameApps(apps, m_apps))
            return;
        beginResetModel();
        m_apps = std::move(apps);
        endResetModel();
        Q_EMIT countChanged();
        return;
    }
    beginResetModel();
    m_apps.clear();
    loadMock();
    endResetModel();
    Q_EMIT countChanged();
}

bool AppModel::sameApps(const QList<App> &a, const QList<App> &b) const
{
    if (a.size() != b.size())
        return false;
    for (qsizetype i = 0; i < a.size(); ++i)
        if (signature(a.at(i)) != signature(b.at(i)))
            return false;
    return true;
}

void AppModel::setPendingLaunchMs(int ms)
{
    if (ms == m_pendingLaunchMs)
        return;
    m_pendingLaunchMs = ms;
    Q_EMIT pendingLaunchMsChanged();
}

QStringList AppModel::currentDesktops()
{
    QStringList out;
    for (const QString &d : qEnvironmentVariable("XDG_CURRENT_DESKTOP").split(QLatin1Char(':'), Qt::SkipEmptyParts))
        if (!d.trimmed().isEmpty() && !out.contains(d.trimmed(), Qt::CaseInsensitive))
            out << d.trimmed();
    if (!out.contains(QStringLiteral("Tessera"), Qt::CaseInsensitive))
        out << QStringLiteral("Tessera");
    return out;
}

QStringList AppModel::watchedPaths() const
{
    if (!m_watcher)
        return {};
    return m_watcher->directories() + m_watcher->files();
}

void AppModel::watchDirectories(const QStringList &dirs)
{
    if (!m_watcher) {
        m_watcher = new QFileSystemWatcher(this);
        connect(m_watcher, &QFileSystemWatcher::directoryChanged, this, [this] { m_reloadTimer.start(); });
        connect(m_watcher, &QFileSystemWatcher::fileChanged, this, [this] { m_reloadTimer.start(); });
    }
    QStringList want;
    for (const QString &dir : dirs) {
        if (QFileInfo(dir).isDir()) {
            want << QDir::cleanPath(dir);
            QDirIterator sub(dir, QDir::Dirs | QDir::NoDotAndDotDot, QDirIterator::Subdirectories);
            while (sub.hasNext())
                want << QDir::cleanPath(sub.next());
            continue;
        }
        // Not there yet (no app ever wrote ~/.local/share/applications): watch the nearest existing
        // parent, so the directory appearing triggers a rescan (which then watches it).
        QString parent = QFileInfo(QDir::cleanPath(dir)).path();
        for (int i = 0; i < 8 && !QFileInfo(parent).isDir() && parent != QLatin1String("/"); ++i)
            parent = QFileInfo(parent).path();
        if (QFileInfo(parent).isDir() && parent != QLatin1String("/"))
            want << parent;
    }
    // Files of the user's own directory (the first one) too: installers rewrite entries in place.
    if (!dirs.isEmpty() && QFileInfo(dirs.first()).isDir()) {
        QDirIterator it(dirs.first(), {QStringLiteral("*.desktop")}, QDir::Files);
        while (it.hasNext())
            want << QDir::cleanPath(it.next());
    }
    want.removeDuplicates();
    const QStringList have = m_watcher->directories() + m_watcher->files();
    QStringList drop, add;
    for (const QString &p : have)
        if (!want.contains(p))
            drop << p;
    for (const QString &p : std::as_const(want))
        if (!have.contains(p))
            add << p;
    if (!drop.isEmpty())
        m_watcher->removePaths(drop);
    if (!add.isEmpty())
        m_watcher->addPaths(add);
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
        a.entry.icon = mockArtwork(m.id); // the real app's artwork when the source tree is there
        // The mock stand-ins of first-party Kit apps draw edge to edge like the real ones; the
        // others (bash runs foot; maps, mail, games, ...) stand for clients in the app area.
        a.entry.tesseraApp = qstrcmp(m.id, "bash") != 0
            && std::any_of(std::begin(kMockArtwork), std::end(kMockArtwork),
                           [&m](const char *n) { return qstrcmp(n, m.id) == 0; });
        a.dynamicIcon = dynamicIconOf(a.entry);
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

QList<AppModel::App> AppModel::scanDesktopFiles()
{
    const QStringList dirs = applicationDirs();
    QHash<QString, bool> seen;
    const QStringList desktops = currentDesktops();
    watchDirectories(dirs);

    QList<App> apps;
    for (const QString &dir : dirs) {
        if (!QFileInfo(dir).isDir())
            continue;
        QDirIterator it(dir, {QStringLiteral("*.desktop")}, QDir::Files, QDirIterator::Subdirectories);
        while (it.hasNext()) {
            const QString path = it.next();
            // desktop file id: relative path with '/' -> '-', minus ".desktop"
            QString id = QDir(dir).relativeFilePath(path);
            id.chop(int(qstrlen(".desktop")));
            id.replace(QLatin1Char('/'), QLatin1Char('-'));
            if (seen.contains(id))
                continue; // earlier dirs take precedence (XDG_DATA_HOME first); a Hidden entry masks later ones
            seen.insert(id, true);
            DesktopEntry e = DesktopEntry::parse(path, id);
            if (!e.shouldShow(desktops))
                continue;
            const QFileInfo fi(path);
            const QDateTime born = fi.birthTime().isValid() ? fi.birthTime() : fi.lastModified();
            App a{e, QString(), QString(), born.isValid() ? born.toMSecsSinceEpoch() : 0, QString()};
            a.dynamicIcon = dynamicIconOf(e);
            apps << a;
        }
    }
    // Case-insensitive, locale-aware. Not QCollator: built without ICU, Qt's POSIX collator
    // ignores case insensitivity and warns on every instance.
    std::sort(apps.begin(), apps.end(), [](const App &a, const App &b) {
        const int c = QString::localeAwareCompare(a.entry.name.toCaseFolded(), b.entry.name.toCaseFolded());
        return c != 0 ? c < 0 : a.entry.id < b.entry.id;
    });
    return apps;
}

bool AppModel::isAppImage(const QString &appId) const
{
    const App *a = find(appId);
    return a && !a->entry.appImage.isEmpty();
}

bool AppModel::uninstall(const QString &appId)
{
    const App *a = find(appId);
    if (!a || a->entry.appImage.isEmpty())
        return false;
    const QString imageId = a->entry.appImage;
    // Its windows go first: the files are about to disappear under the running app.
    if (const int w = windowFor(appId); w >= 0)
        AppWindowModel::instance()->close(w);
    const QString tool = qEnvironmentVariableIsEmpty("TESSERA_APPIMAGE_TOOL")
        ? QStringLiteral("tessera-appimage") : qEnvironmentVariable("TESSERA_APPIMAGE_TOOL");
    auto *proc = new QProcess(this);
    proc->setProcessChannelMode(QProcess::MergedChannels);
    connect(proc, &QProcess::finished, this, [this, proc, appId](int code, QProcess::ExitStatus status) {
        const bool ok = status == QProcess::NormalExit && code == 0;
        const QString out = QString::fromUtf8(proc->readAll()).trimmed();
        const QString message = ok ? QString() : out.section(QLatin1Char('\n'), -1);
        qCInfo(lcLaunch, "uninstall %s: %s", qPrintable(appId), ok ? "done" : qPrintable(message));
        proc->deleteLater();
        if (ok)
            LaunchSnapshots::instance()->remove(appId);
        reload();
        Q_EMIT uninstalled(appId, ok, message);
    });
    connect(proc, &QProcess::errorOccurred, this, [this, proc, appId, tool](QProcess::ProcessError e) {
        if (e != QProcess::FailedToStart)
            return;
        proc->deleteLater();
        Q_EMIT uninstalled(appId, false, tool + QStringLiteral(" is not installed"));
    });
    proc->start(tool, {QStringLiteral("remove"), imageId});
    return true;
}

QStringList AppModel::childEnvironment()
{
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    for (const char *k : {"QT_SCALE_FACTOR", "QT_SCREEN_SCALE_FACTORS", "QT_SCALE_FACTOR_ROUNDING_POLICY",
                          "QT_QPA_GENERIC_PLUGINS", "QT_QUICK_BACKEND", "QT_IM_MODULE", "QT_IM_MODULES",
                          "QSG_RENDER_LOOP", "QT_WAYLAND_SHELL_INTEGRATION", "DISPLAY", "TESSERA_SESSION",
                          "TESSERA_SOCKET", "TESSERA_SAFE_AREA"})
        env.remove(QLatin1String(k));
    // Every eglfs/KMS variable is the compositor's (apps given them try to drive DRM themselves).
    const QStringList keys = env.keys();
    for (const QString &k : keys)
        if (k.startsWith(QLatin1String("QT_QPA_EGLFS_")))
            env.remove(k);
    // X11 apps: the shell's own xwayland-satellite (TESSERA_X11_DISPLAY), else the display the
    // session's tessera-xwayland.service publishes. Without either, no DISPLAY (a nested run
    // must not reach the host X server).
    QString x11 = qEnvironmentVariable("TESSERA_X11_DISPLAY");
    if (x11.isEmpty()) {
        const QString runtime = qEnvironmentVariable("XDG_RUNTIME_DIR");
        QFile f(runtime + QStringLiteral("/tessera-xwayland-display"));
        if (!runtime.isEmpty() && f.open(QIODevice::ReadOnly))
            x11 = QString::fromLocal8Bit(f.readLine().trimmed());
    }
    if (x11.startsWith(QLatin1Char(':')))
        env.insert(QStringLiteral("DISPLAY"), x11);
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
    for (const QString &line : deviceEnvironment()) {
        const int eq = line.indexOf(QLatin1Char('='));
        env.insert(line.left(eq), line.mid(eq + 1));
    }
    return env.toStringList();
}

QStringList AppModel::deviceEnvironment()
{
    // What Tessera.Kit reads (KitDevice, tier defaults): the performance tier, the hardware flags and
    // the profile's product name (not for the derived "auto" profile, whose name is no product).
    DeviceCapabilities *caps = DeviceCapabilities::instance();
    QStringList out{QStringLiteral("TESSERA_TIER=") + caps->tier(), QStringLiteral("TESSERA_CAPS=") + caps->capsString()};
    Session *session = Session::instance();
    if (!session->autoDevice()) {
        const QString model = session->device().value(QStringLiteral("displayName")).toString();
        if (!model.isEmpty())
            out << QStringLiteral("TESSERA_DEVICE_MODEL=") + model;
    }
    // Facts for Settings > About > Device (a bug report names them): profile, why this tier, GPU, RAM, cores.
    QJsonObject info{{QStringLiteral("profile"), session->deviceName()},
                     {QStringLiteral("profileSource"), session->profileSource()},
                     {QStringLiteral("tierReason"), caps->tierReason()},
                     {QStringLiteral("gpu"), caps->gpuRenderer()},
                     {QStringLiteral("gpuClass"), caps->gpuClass()},
                     {QStringLiteral("ramMb"), caps->memoryMb()},
                     {QStringLiteral("cpus"), caps->cpuCount()}};
    QStringList big;
    for (const QVariant &c : caps->bigCoresVariant())
        big << QString::number(c.toInt());
    info.insert(QStringLiteral("bigCores"), big.join(QLatin1Char(',')));
    out << QStringLiteral("TESSERA_DEVICE_INFO=") + QString::fromUtf8(QJsonDocument(info).toJson(QJsonDocument::Compact));
    return out;
}

QStringList AppModel::environmentFor(const QString &appId) const
{
    QStringList env = childEnvironment();
    if (isEdgeToEdge(appId)) {
        const QString insets = AppWindowModel::instance()->safeAreaInsets();
        if (!insets.isEmpty())
            env << QStringLiteral("TESSERA_SAFE_AREA=") + insets;
    }
    return env;
}

bool AppModel::isEdgeToEdge(const QString &appId) const
{
    const App *a = appId.isEmpty() ? nullptr : find(appId);
    return a && a->entry.tesseraApp;
}

bool AppModel::keepsBackgroundProcess(const QString &appId) const
{
    const App *a = appId.isEmpty() ? nullptr : find(appId);
    return a && a->entry.prewarm;
}

int AppModel::startBackgroundApps()
{
    if (m_mock)
        return 0;
    int started = 0;
    for (const App &a : std::as_const(m_apps)) {
        if (!a.entry.prewarm || a.entry.terminal || windowFor(a.entry.id) >= 0)
            continue;
        QStringList argv = a.entry.commandLine();
        if (argv.isEmpty())
            continue;
        argv << QStringLiteral("--background");
        // No app id: this is not a launch (nothing is pending, no window will come). The app
        // asks the shell for its safe area when it maps one.
        if (startCommand(argv) > 0)
            ++started;
    }
    return started;
}

bool AppModel::startProcess(const QStringList &argv, const QString &appId)
{
    return startCommand(argv, appId) > 0;
}

// A stream to the systemd journal (what sd_journal_stream_fd() returns, without libsystemd):
// everything written to it becomes one journal entry per line, with a timestamp and
// SYSLOG_IDENTIFIER=<identifier>. -1 unless the shell's own output goes to the journal too
// (JOURNAL_STREAM is set: the session script, or systemd, arranged it), so OpenRC sessions, tests
// and nested runs keep the apps' output where the shell's is.
// TESSERA_JOURNAL_STDOUT names another socket (tests).
static int journalStreamFd(const QByteArray &identifier)
{
    const QByteArray path = qEnvironmentVariableIsSet("TESSERA_JOURNAL_STDOUT")
        ? qgetenv("TESSERA_JOURNAL_STDOUT") : QByteArrayLiteral("/run/systemd/journal/stdout");
    sockaddr_un addr{};
    if (qEnvironmentVariableIsEmpty("JOURNAL_STREAM") || path.isEmpty() || path.size() >= int(sizeof addr.sun_path))
        return -1;
    // Non-blocking while connecting and writing the header: this runs on the GUI thread, and a
    // journald that is stuck (or whose backlog is full) must cost the launch its log, not a freeze.
    const int fd = ::socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC | SOCK_NONBLOCK, 0);
    if (fd < 0)
        return -1;
    addr.sun_family = AF_UNIX;
    ::memcpy(addr.sun_path, path.constData(), size_t(path.size()));
    if (::connect(fd, reinterpret_cast<const sockaddr *>(&addr), sizeof addr) != 0) {
        ::close(fd);
        return -1;
    }
    // identifier, unit id, priority, level prefix, forward to syslog / kmsg / console
    const QByteArray header = identifier + "\n\n6\n0\n0\n0\n0\n";
    if (::write(fd, header.constData(), size_t(header.size())) != header.size()) {
        ::close(fd);
        return -1;
    }
    ::shutdown(fd, SHUT_RD);
    // The app writes to it as stdout/stderr: that must block (EAGAIN would lose output). A bigger
    // send buffer rides out a journald that is busy for a moment (the cap is net.core.wmem_max).
    const int flags = ::fcntl(fd, F_GETFL);
    if (flags < 0 || ::fcntl(fd, F_SETFL, flags & ~O_NONBLOCK) != 0) {
        ::close(fd);
        return -1;
    }
    const int sndbuf = 8 * 1024 * 1024;
    ::setsockopt(fd, SOL_SOCKET, SO_SNDBUF, &sndbuf, sizeof sndbuf);
    return fd;
}

qint64 AppModel::startCommand(const QStringList &argv, const QString &appId)
{
    const QString who = appId.isEmpty() ? QStringLiteral("(command)") : appId;
    if (argv.isEmpty() || argv.first().isEmpty()) {
        Q_EMIT launchFailed(appId, QStringLiteral("empty command"));
        return -1;
    }
    const QString power = LaunchGuard::powerCommand(argv);
    if (!power.isEmpty()) {
        qCWarning(lcLaunch, "tessera: refused to launch %s: \"%s\" would power off, reboot or suspend the device"
                            " (only the power slider may, through logind): %s",
                  qPrintable(who), qPrintable(power), qPrintable(LaunchGuard::quoteArgv(argv)));
        Q_EMIT launchRefused(appId, argv, power);
        Q_EMIT launchFailed(appId, QStringLiteral("refused: %1").arg(power));
        return -1;
    }
    // What a launch costs the shell's GUI thread (the tap's frame): the environment, the hand-over
    // to the host or the fork + exec. Logged below as "shell N.N ms".
    QElapsedTimer spawnClock;
    spawnClock.start();
    // The launch latency on the log counts from here, the process start included.
    if (!m_clock.isValid())
        m_clock.start();
    const qint64 requestedAt = m_clock.elapsed();
    double envMs = 0;
    qint64 pid = -1;
    bool prewarmed = false;
    if (AppPrewarmer *prewarmer = AppPrewarmer::instance(); prewarmer->ready() && (!m_starter || m_hostInTests)) {
        const QJsonObject message = hostMessage(appId, argv);
        if (!message.isEmpty())
            pid = prewarmer->launch(message);
        prewarmed = pid > 0;
    }
    if (prewarmed) {
        // the host is the app now
    } else if (m_starter) {
        pid = m_starter(argv);
    } else {
        QProcess p;
        p.setProgram(argv.first());
        p.setArguments(argv.mid(1));
        p.setEnvironment(environmentFor(appId));
        envMs = double(spawnClock.nsecsElapsed()) / 1e6;
        p.setWorkingDirectory(QDir::homePath());
        // vfork semantics (CLONE_VM | CLONE_VFORK): the child borrows the shell's address space
        // until it execs. A plain fork copies the page tables of the whole compositor (GL driver,
        // textures, QML engine) on the GUI thread: 9-17 ms per launch on a desktop host, several
        // frames of the launch zoom on a phone. The modifier below only makes system calls, so it
        // is safe in a vfork child. TESSERA_LAUNCH_VFORK=0 goes back to fork.
        static const bool useVfork = qEnvironmentVariable("TESSERA_LAUNCH_VFORK") != QLatin1String("0");
        if (useVfork) {
            QProcess::UnixProcessParameters params;
            params.flags = QProcess::UnixProcessFlag::UseVFork;
            p.setUnixProcessParameters(params);
        }
        p.setStandardInputFile(QProcess::nullDevice());
        // Apps go before the compositor when the kernel OOM killer has to choose: killing
        // tessera ends the whole session. Raising one's own score needs no privilege and the
        // app keeps it. Async-signal-safe calls only (this runs between fork and exec).
        // stdout and stderr go to the journal under the program's name (timestamped, filterable
        // with journalctl --user -t <name>) instead of whatever the session's log is.
        const int journalFd = journalStreamFd(QFileInfo(argv.first()).fileName().toUtf8());
        p.setChildProcessModifier([journalFd] {
            if (journalFd >= 0) {
                ::dup2(journalFd, STDOUT_FILENO);
                ::dup2(journalFd, STDERR_FILENO);
            }
            const int fd = ::open("/proc/self/oom_score_adj", O_WRONLY | O_CLOEXEC);
            if (fd >= 0) {
                [[maybe_unused]] const ssize_t n = ::write(fd, "200", 3);
                ::close(fd);
            }
        });
        if (!p.startDetached(&pid))
            pid = -1;
        if (journalFd >= 0)
            ::close(journalFd);
    }
    if (pid <= 0) {
        qCWarning(lcLaunch, "tessera: could not launch %s: %s", qPrintable(who), qPrintable(LaunchGuard::quoteArgv(argv)));
        Q_EMIT launchFailed(appId, QStringLiteral("could not start %1").arg(argv.first()));
        return -1;
    }
    const double spawnMs = double(spawnClock.nsecsElapsed()) / 1e6;
    qCInfo(lcLaunch, "tessera: launch %s pid %lld%s: %s", qPrintable(who), pid, prewarmed ? " (prewarmed host)" : "",
           qPrintable(LaunchGuard::quoteArgv(argv)));
    qCDebug(lcLaunch, "tessera: launch of pid %lld took %.2f ms on the shell's GUI thread (%s, environment %.2f ms)",
            pid, spawnMs, prewarmed ? "hand-over" : "process start", envMs);
    // Bounded: an entry goes at the first frame or when the pid is forgotten, but a process that
    // never maps a window would stay.
    if (m_startedAt.size() > 64)
        m_startedAt.clear();
    m_startedAt.insert(pid, requestedAt);
    if (!appId.isEmpty()) {
        m_launchRequestedAt.insert(appId, requestedAt);
        m_pidToApp.insert(pid, appId);
        m_pending.insert(appId, {pid, QDateTime::currentMSecsSinceEpoch()});
    }
    Q_EMIT processStarted(appId, argv, pid);
    return pid;
}

qint64 AppModel::msSinceStart(qint64 pid, bool take)
{
    const auto it = m_startedAt.constFind(pid);
    if (it == m_startedAt.cend())
        return -1;
    const qint64 ms = m_clock.elapsed() - *it;
    if (take)
        m_startedAt.erase(it);
    return ms;
}

qint64 AppModel::msSinceLaunchRequest(const QString &appId, bool take)
{
    const auto it = m_launchRequestedAt.constFind(appId);
    if (it == m_launchRequestedAt.cend())
        return -1;
    const qint64 ms = m_clock.elapsed() - *it;
    if (take)
        m_launchRequestedAt.erase(it);
    return ms;
}

bool AppModel::launchPending(const QString &appId)
{
    const auto it = m_pending.constFind(appId);
    if (it == m_pending.cend())
        return false;
    if (QDateTime::currentMSecsSinceEpoch() - it->startedAt >= m_pendingLaunchMs || !processAlive(it->pid)) {
        m_pending.remove(appId);
        return false;
    }
    return true;
}

int AppModel::windowFor(const QString &appId) const
{
    const AppWindowModel *windows = AppWindowModel::instance();
    const int direct = windows->findByAppId(appId);
    if (direct >= 0 || appId.isEmpty())
        return direct;
    const App *a = find(appId);
    if (!a)
        return -1;
    return windows->findRoot([this, a, &appId](const QString &, const QString &wl, qint64 pid) {
        if (wl.isEmpty())
            return false;
        if (wl.compare(a->entry.id, Qt::CaseInsensitive) == 0)
            return true;
        if (!a->entry.startupWmClass.isEmpty() && wl.compare(a->entry.startupWmClass, Qt::CaseInsensitive) == 0)
            return true;
        Q_UNUSED(pid)
        return false;
    });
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
    const int existing = windowFor(appId);
    if (existing >= 0) {
        // Single instance (device run: a second Calculator process next to the running one).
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
    if (launchPending(appId)) {
        // Tapped again while the first process is still starting: its window will come.
        qCInfo(lcLaunch, "tessera: %s is still starting (pid %lld), not starting it again", qPrintable(appId),
               m_pending.value(appId).pid);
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
    const int existing = windowFor(appId);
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
    const int existing = windowFor(appId);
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
    return startCommand(QProcess::splitCommand(commandLine)) > 0;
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
