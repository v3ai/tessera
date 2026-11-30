// SPDX-License-Identifier: GPL-3.0-or-later
#include "shellstate.h"

#include "appwindowmodel.h"
#include "session.h"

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
    if (!Session::instance()->ephemeral()) {
        m_settings = new QSettings(Session::instance()->configDir() + QStringLiteral("/shell.conf"),
                                   QSettings::IniFormat, this);
        m_loading = true;
        loadPersisted();
        m_loading = false;
        evaluateAppearance();
        for (const char *name : kPersisted) {
            const QMetaProperty p = metaObject()->property(metaObject()->indexOfProperty(name));
            connect(this, p.notifySignal(), this, metaObject()->method(metaObject()->indexOfMethod("persist()")));
        }
    }
}

void ShellState::loadPersisted()
{
    for (const char *name : kPersisted) {
        const QVariant v = m_settings->value(QLatin1String(name));
        if (v.isValid())
            setProperty(name, v);
    }
}

void ShellState::persist()
{
    if (!m_settings)
        return;
    for (const char *name : kPersisted)
        m_settings->setValue(QLatin1String(name), property(name));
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
    setProperty("switcherOpen", false);
    setProperty("folderOpen", false);
    setProperty("appLibraryOpen", false);
    setProperty("powerMenuOpen", false);
}

void ShellState::goHome()
{
    const bool dismissed = m_appVisible || m_ccOpen || m_ncOpen || m_searchOpen || m_switcherOpen || m_folderOpen
        || m_appLibraryOpen || m_powerMenuOpen || m_editMode;
    dismissOverlays();
    setProperty("editMode", false);
    AppWindowModel::instance()->minimizeAll();
    if (!dismissed) {
        setProperty("homePage", 0);
        Q_EMIT homeRequested();
    }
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
    for (auto it = values.cbegin(); it != values.cend(); ++it) {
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
    setProperty("ccOpen", false);
    setProperty("ccProgress", 0.0);
    setProperty("ncOpen", false);
    setProperty("ncProgress", 0.0);
    setProperty("switcherOpen", false);
    setProperty("switcherProgress", 0.0);
    setProperty("searchOpen", false);
    setProperty("searchProgress", 0.0);
    setProperty("editMode", false);
    setProperty("homePage", 0);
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
}
