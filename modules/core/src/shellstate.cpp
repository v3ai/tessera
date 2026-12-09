// SPDX-License-Identifier: GPL-3.0-or-later
#include "shellstate.h"

#include "appwindowmodel.h"
#include "session.h"

#include <QDir>
#include <QFileInfo>
#include <QFileSystemWatcher>
#include <QJSEngine>
#include <QMetaProperty>
#include <QSettings>

static const char *const kPersisted[] = {
    "darkMode", "appearanceMode", "doNotDisturb", "rotationLocked", "lowPowerMode", "reduceMotion", "setupComplete",
};

ShellState *ShellState::instance()
{
    static ShellState *s = new ShellState;
    return s;
}

ShellState *ShellState::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

ShellState::ShellState(QObject *parent)
    : QObject(parent)
{
    m_appearanceTimer = new QTimer(this);
    m_appearanceTimer->setInterval(60 * 1000);
    connect(m_appearanceTimer, &QTimer::timeout, this, &ShellState::evaluateAppearance);
    reset();
    // Every persisted property writes just itself when it changes (see persistKey).
    connect(this, &ShellState::darkModeChanged, this, [this] {
        // A direct darkMode write (Control Center tile) leaves the fixed modes in step, so Settings shows the truth.
        // "auto" keeps following the schedule; a loaded/reloaded value is not an edit made here.
        if (!m_loading && m_appearanceMode != QLatin1String("auto")) {
            const QString want = m_darkMode ? QStringLiteral("dark") : QStringLiteral("light");
            if (m_appearanceMode != want) {
                m_appearanceMode = want;
                Q_EMIT appearanceModeChanged();
            }
        }
        persistKey("darkMode");
    });
    connect(this, &ShellState::appearanceModeChanged, this, [this] {
        if (!m_reloading)
            persistKey("appearanceMode");
    });
    connect(this, &ShellState::doNotDisturbChanged, this, [this] { persistKey("doNotDisturb"); });
    connect(this, &ShellState::rotationLockedChanged, this, [this] { persistKey("rotationLocked"); });
    connect(this, &ShellState::lowPowerModeChanged, this, [this] { persistKey("lowPowerMode"); });
    connect(this, &ShellState::reduceMotionChanged, this, [this] { persistKey("reduceMotion"); });
    connect(this, &ShellState::setupCompleteChanged, this, [this] { persistKey("setupComplete"); });
    // lockAuthenticated only ever describes the current lock session on a lit screen.
    connect(this, &ShellState::lockedChanged, this, [this] {
        if (!m_locked)
            setLockAuthenticated(false);
    });
    connect(this, &ShellState::screenOnChanged, this, [this] {
        if (!m_screenOn)
            setLockAuthenticated(false);
    });
    m_reloadTimer = new QTimer(this);
    m_reloadTimer->setSingleShot(true);
    m_reloadTimer->setInterval(30);
    connect(m_reloadTimer, &QTimer::timeout, this, &ShellState::reloadPersisted);
    m_watcher = new QFileSystemWatcher(this);
    connect(m_watcher, &QFileSystemWatcher::fileChanged, this, &ShellState::onConfigFileChanged);
    connect(m_watcher, &QFileSystemWatcher::directoryChanged, this, &ShellState::onConfigFileChanged);
    if (!Session::instance()->ephemeral())
        setConfigFile(Session::instance()->configDir() + QStringLiteral("/shell.conf"));
}

void ShellState::setConfigFile(const QString &path)
{
    if (path == m_configPath)
        return;
    if (!m_watcher->files().isEmpty())
        m_watcher->removePaths(m_watcher->files());
    if (!m_watcher->directories().isEmpty())
        m_watcher->removePaths(m_watcher->directories());
    delete m_settings;
    m_settings = nullptr;
    m_configPath = path;
    if (path.isEmpty())
        return;
    QDir().mkpath(QFileInfo(path).absolutePath());
    m_settings = new QSettings(path, QSettings::IniFormat, this);
    rewatchConfig();
    m_loading = true;
    loadPersisted();
    m_loading = false;
    evaluateAppearance();
}

void ShellState::rewatchConfig()
{
    if (m_configPath.isEmpty())
        return;
    const QString dir = QFileInfo(m_configPath).absolutePath();
    // QSettings replaces the file atomically: watch the directory as well as the file.
    if (QFileInfo(dir).isDir() && !m_watcher->directories().contains(dir))
        m_watcher->addPath(dir);
    if (QFileInfo::exists(m_configPath) && !m_watcher->files().contains(m_configPath))
        m_watcher->addPath(m_configPath);
}

void ShellState::onConfigFileChanged()
{
    rewatchConfig();
    m_reloadTimer->start();
}

// Another process (the Settings app) edited shell.conf: merge what differs into the live state.
void ShellState::reloadPersisted()
{
    if (!m_settings)
        return;
    m_settings->sync();
    const QString modeBefore = m_appearanceMode;
    // appearanceMode is applied last and, when it changed, derives darkMode (as a direct write would).
    m_loading = true;
    for (const char *name : kPersisted) {
        if (qstrcmp(name, "appearanceMode") == 0)
            continue;
        QVariant v = m_settings->value(QLatin1String(name));
        const QVariant cur = property(name);
        if (v.isValid() && v.convert(cur.metaType()) && v != cur)
            setProperty(name, v);
    }
    const QString mode = m_settings->value(QStringLiteral("appearanceMode")).toString();
    m_loading = false;
    if (!mode.isEmpty() && mode != modeBefore) {
        m_reloading = true; // the mode came from the file; only the derived darkMode is written back
        setAppearanceMode(mode);
        m_reloading = false;
    } else
        evaluateAppearance();
}

void ShellState::loadPersisted()
{
    for (const char *name : kPersisted) {
        const QVariant v = m_settings->value(QLatin1String(name));
        if (v.isValid())
            setProperty(name, v);
    }
    applyTierDefaults();
}

void ShellState::setTierDefaults(const QVariantMap &defaults)
{
    QVariantMap mine;
    for (const char *name : kPersisted)
        if (defaults.contains(QLatin1String(name)))
            mine.insert(QLatin1String(name), defaults.value(QLatin1String(name)));
    if (mine == m_tierDefaults)
        return;
    m_tierDefaults = mine;
    applyTierDefaults();
}

void ShellState::applyTierDefaults()
{
    // A default is a value nobody chose: it is never persisted (m_loading), and a key in the file wins.
    const bool wasLoading = m_loading;
    m_loading = true;
    for (auto it = m_tierDefaults.cbegin(); it != m_tierDefaults.cend(); ++it) {
        if (m_settings && m_settings->contains(it.key()))
            continue;
        QVariant v = it.value();
        const QVariant cur = property(it.key().toLatin1().constData());
        if (v.convert(cur.metaType()) && v != cur)
            setProperty(it.key().toLatin1().constData(), v);
    }
    m_loading = wasLoading;
}

// Writes only the property that changed: rewriting all of them from memory would revert what another
// process (Settings) changed in the file but this process has not re-read yet.
void ShellState::persistKey(const QByteArray &name)
{
    // Values read from the file must not be echoed back: the echo could overwrite a newer write by Settings.
    if (!m_settings || m_loading)
        return;
    m_settings->setValue(QLatin1String(name), property(name.constData()));
    m_settings->sync();
    rewatchConfig();
}

void ShellState::setForeground(const QString &appId, bool visible, bool fullscreen)
{
    fullscreen = fullscreen && visible;
    const bool idChanged = m_foregroundAppId != appId;
    const bool visibleChanged = m_appVisible != visible;
    const bool fullscreenChanged = m_appFullscreen != fullscreen;
    m_foregroundAppId = appId;
    m_appVisible = visible;
    m_appFullscreen = fullscreen;
    if (idChanged)
        Q_EMIT foregroundAppIdChanged();
    if (visibleChanged)
        Q_EMIT appVisibleChanged();
    if (fullscreenChanged)
        Q_EMIT appFullscreenChanged();
}

void ShellState::setLaunchOrigin(const QRectF &r)
{
    const bool changed = m_launchOrigin != r;
    m_launchOrigin = r;
    if (changed)
        Q_EMIT launchOriginChanged();
}

void ShellState::setLaunchingAppId(const QString &id)
{
    const bool changed = m_launchingAppId != id;
    m_launchingAppId = id;
    if (!id.isEmpty())
        ++m_launchSerial;
    if (changed)
        Q_EMIT launchingAppIdChanged();
    if (!id.isEmpty())
        Q_EMIT launchSerialChanged();
}

void ShellState::beginLaunch(const QString &appId, const QRectF &origin)
{
    if (origin.isValid())
        setLaunchOrigin(origin);
    setLaunchingAppId(appId);
}

bool ShellState::isNight(const QTime &t)
{
    return t.hour() >= 19 || t.hour() < 7;
}

void ShellState::setAppearanceMode(const QString &mode)
{
    if (mode != QLatin1String("light") && mode != QLatin1String("dark") && mode != QLatin1String("auto"))
        return;
    const bool changed = m_appearanceMode != mode;
    m_appearanceMode = mode;
    m_appearanceTimer->stop();
    m_lastNight = -1;
    if (mode == QLatin1String("auto"))
        m_appearanceTimer->start();
    if (!m_loading) {
        if (mode == QLatin1String("auto"))
            evaluateAppearance();
        else
            setProperty("darkMode", mode == QLatin1String("dark"));
    }
    if (changed)
        Q_EMIT appearanceModeChanged();
}

void ShellState::evaluateAppearance()
{
    if (m_appearanceMode != QLatin1String("auto"))
        return;
    QDateTime now = QDateTime::currentDateTime();
    const QString fake = Session::instance()->fakeTime();
    if (!fake.isEmpty()) {
        const QDateTime f = QDateTime::fromString(fake, Qt::ISODate);
        if (f.isValid())
            now = f;
    }
    const int night = isNight(now.time()) ? 1 : 0;
    if (night == m_lastNight)
        return;
    m_lastNight = night;
    setProperty("darkMode", night == 1);
}

void ShellState::requestWake(const QString &reason)
{
    Q_EMIT wakeRequested(reason);
}

void ShellState::dismissOverlays()
{
    setProperty("ccOpen", false);
    setProperty("ncOpen", false);
    setProperty("searchOpen", false);
    setProperty("voiceOpen", false);
    setProperty("switcherOpen", false);
    setProperty("folderOpen", false);
    setProperty("appLibraryOpen", false);
    setProperty("powerMenuOpen", false);
}

void ShellState::goHome()
{
    const bool dismissed = m_appVisible || m_ccOpen || m_ncOpen || m_searchOpen || m_voiceOpen || m_switcherOpen || m_folderOpen
        || m_appLibraryOpen || m_powerMenuOpen || m_editMode;
    dismissOverlays();
    setProperty("editMode", false);
    AppWindowModel::instance()->minimizeAll();
    if (!dismissed) {
        setProperty("homePage", 0);
        Q_EMIT homeRequested();
        Q_EMIT homePressedWhileHome();
    }
}

void ShellState::setLockAuthenticated(bool on)
{
    if (on && (!m_locked || !m_screenOn))
        on = false;
    if (on == m_lockAuthenticated)
        return;
    m_lockAuthenticated = on;
    Q_EMIT lockAuthenticatedChanged();
}

void ShellState::lock()
{
    dismissOverlays();
    setProperty("editMode", false);
    setProperty("lockProgress", 0.0);
    setProperty("locked", true);
}

QStringList ShellState::apply(const QVariantMap &values)
{
    QStringList unknown;
    // lockAuthenticated depends on locked/screenOn: apply it last (the map iterates alphabetically).
    QList<QVariantMap::const_iterator> order;
    for (auto it = values.cbegin(); it != values.cend(); ++it)
        if (it.key() != QLatin1String("lockAuthenticated"))
            order << it;
    if (const auto la = values.constFind(QStringLiteral("lockAuthenticated")); la != values.cend())
        order << la;
    for (const auto &it : std::as_const(order)) {
        const int idx = metaObject()->indexOfProperty(it.key().toUtf8().constData());
        if (idx < 0 || !metaObject()->property(idx).isWritable()) {
            unknown << it.key();
            continue;
        }
        QVariant v = it.value();
        const QMetaProperty p = metaObject()->property(idx);
        if (p.metaType().id() == QMetaType::QRectF && v.typeId() == QMetaType::QVariantMap) {
            const QVariantMap m = v.toMap();
            v = QRectF(m.value(QStringLiteral("x")).toReal(), m.value(QStringLiteral("y")).toReal(),
                       m.value(QStringLiteral("width")).toReal(), m.value(QStringLiteral("height")).toReal());
        }
        setProperty(p.name(), v);
    }
    return unknown;
}

void ShellState::reset()
{
    const bool mock = Session::instance()->mock();
    QSettings *settings = m_settings;
    m_settings = nullptr; // do not persist defaults
    setProperty("locked", !mock);
    setProperty("lockProgress", mock ? 1.0 : 0.0);
    setProperty("screenOn", true);
    setProperty("powerMenuOpen", false);
    setLockAuthenticated(false);
    setProperty("ccOpen", false);
    setProperty("ccProgress", 0.0);
    setProperty("ncOpen", false);
    setProperty("ncProgress", 0.0);
    setProperty("ncShown", 0.0);
    setProperty("switcherOpen", false);
    setProperty("switcherProgress", 0.0);
    setProperty("searchOpen", false);
    setProperty("voiceOpen", false);
    setProperty("searchProgress", 0.0);
    setProperty("editMode", false);
    setProperty("homePage", 0);
    setProperty("homePosition", 0.0);
    setProperty("appLibraryShown", -1.0);
    setProperty("folderOpen", false);
    setProperty("appLibraryOpen", false);
    setProperty("launchOrigin", QRectF());
    setProperty("launchingAppId", QString());
    m_launchSerial = 0;
    Q_EMIT launchSerialChanged();
    setProperty("pendingLaunchAppId", QString());
    setProperty("callActive", false);
    setProperty("keyboardVisible", false);
    setProperty("keyboardHeight", 0.0);
    m_loading = true;
    setProperty("appearanceMode", QStringLiteral("light"));
    m_loading = false;
    setProperty("darkMode", false);
    setProperty("doNotDisturb", false);
    setProperty("rotationLocked", false);
    setProperty("lowPowerMode", false);
    setProperty("reduceMotion", false);
    setProperty("setupComplete", mock);
    setProperty("orientation", 0);
    setProperty("activeGesture", QString());
    m_settings = settings;
    applyTierDefaults();
}
