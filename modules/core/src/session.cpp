// SPDX-License-Identifier: GPL-3.0-or-later
#include "session.h"

#include "settingsstore.h"

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJSEngine>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QStandardPaths>
#include <QTimer>

#include <fcntl.h>
#include <sys/file.h>
#include <unistd.h>

static bool envFlag(const char *name)
{
    const QByteArray v = qgetenv(name).toLower();
    return !v.isEmpty() && v != "0" && v != "false" && v != "no";
}

Session *Session::instance()
{
    static Session *s = new Session;
    return s;
}

Session *Session::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

Session::Session(QObject *parent)
    : QObject(parent)
{
    m_mock = envFlag("TESSERA_MOCK");
    m_ephemeral = m_mock || envFlag("TESSERA_EPHEMERAL");
    const QString slotList = qEnvironmentVariable("TESSERA_DISABLE_SLOTS");
    if (!slotList.isEmpty())
        m_disabledSlots = slotList.split(QLatin1Char(','), Qt::SkipEmptyParts);
    m_showTouches = envFlag("TESSERA_SHOW_TOUCHES");
    m_fakeTime = qEnvironmentVariable("TESSERA_FAKE_TIME");
    m_timeoutScale = qMax(1, qEnvironmentVariableIntValue("TESSERA_TEST_TIMEOUT_SCALE"));
    m_instantAnimations = envFlag("TESSERA_INSTANT_ANIMATIONS");
    const QString dev = qEnvironmentVariable("TESSERA_DEVICE");
    loadDevice(dev.isEmpty() ? QStringLiteral("fairphone-fp4") : dev);
    m_locale = QLocale().bcp47Name();
    if (QCoreApplication::instance())
        QTimer::singleShot(0, this, &Session::warnAboutInputMethod);
}

QString Session::inputMethodProblem(const QString &imModule, const QStringList &pluginDirs)
{
    const QString wanted = imModule.trimmed();
    if (!wanted.contains(QLatin1String("qtvirtualkeyboard")))
        return QString();
    for (const QString &dir : pluginDirs) {
        const QDir d(dir + QStringLiteral("/platforminputcontexts"));
        if (!d.entryList({QStringLiteral("*qtvirtualkeyboard*")}, QDir::Files).isEmpty())
            return QString();
    }
    return QStringLiteral("QT_IM_MODULE=%1 but the qtvirtualkeyboard input-context plugin is not installed "
                          "(searched %2); text fields will show no keyboard. Install the Qt virtual keyboard "
                          "plugin package (see docs/HOST-DEPS.md).")
        .arg(wanted, pluginDirs.join(QLatin1Char(':')));
}

QString Session::inputMethodProblem() const
{
    return inputMethodProblem(qEnvironmentVariable("QT_IM_MODULE"), QCoreApplication::libraryPaths());
}

void Session::warnAboutInputMethod()
{
    if (m_imWarned)
        return;
    m_imWarned = true;
    // Headless platforms (tests, offscreen tools) never show a keyboard: nothing to warn about.
    const QString platform = QGuiApplication::platformName();
    if (platform == QLatin1String("offscreen") || platform == QLatin1String("minimal"))
        return;
    const QString problem = inputMethodProblem();
    if (problem.isEmpty())
        return;
    // A real session gets a warning; mock runs (tests, screenshots on hosts without the plugin)
    // only an info line, so the dependency gap does not fail every test.
    if (m_mock)
        qInfo("tessera: %s", qPrintable(problem));
    else
        qWarning("tessera: %s", qPrintable(problem));
}

QString Session::version() const
{
    return QStringLiteral("0.1.0");
}

QString Session::configDir() const
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + QStringLiteral("/tessera");
}

QString Session::dataDir() const
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + QStringLiteral("/tessera");
}

void Session::setLocale(const QString &tag)
{
    const QLocale l(QString(tag).replace(QLatin1Char('-'), QLatin1Char('_')));
    if (tag.isEmpty() || (l.language() == QLocale::C && tag != QLatin1String("C")))
        return; // not a locale we know
    const QString normalized = l.bcp47Name();
    // bcp47Name() drops the region for the default one of a language; keep what the caller asked for.
    const QString canonical = tag.contains(QLatin1Char('-')) || tag.contains(QLatin1Char('_'))
        ? QString(tag).replace(QLatin1Char('_'), QLatin1Char('-'))
        : normalized;
    QLocale::setDefault(l);
    SettingsStore::instance()->setValue(QStringLiteral("locale"), canonical);
    if (m_locale == canonical)
        return;
    m_locale = canonical;
    Q_EMIT localeChanged();
}

void Session::restoreLocale()
{
    SettingsStore *store = SettingsStore::instance();
    QString tag = store->value(QStringLiteral("locale")).toString();
    if (tag.isEmpty()) {
        const QString lang = store->value(QStringLiteral("setup.language")).toString();
        const QString region = store->value(QStringLiteral("setup.region")).toString();
        if (!lang.isEmpty())
            tag = region.isEmpty() ? lang : lang + QLatin1Char('-') + region;
    }
    if (!tag.isEmpty())
        setLocale(tag);
}

void Session::setCompositor(bool on)
{
    if (m_compositor == on)
        return;
    m_compositor = on;
    Q_EMIT compositorChanged();
}

void Session::setSocketName(const QString &name)
{
    if (m_socketName == name)
        return;
    m_socketName = name;
    Q_EMIT socketNameChanged();
}

void Session::setDisabledSlots(const QStringList &slotNames)
{
    if (m_disabledSlots == slotNames)
        return;
    m_disabledSlots = slotNames;
    Q_EMIT disabledSlotsChanged();
}

void Session::setInstantAnimations(bool on)
{
    if (m_instantAnimations == on)
        return;
    m_instantAnimations = on;
    Q_EMIT instantAnimationsChanged();
}

void Session::setShowTouches(bool on)
{
    if (m_showTouches == on)
        return;
    m_showTouches = on;
    Q_EMIT showTouchesChanged();
}

void Session::setFakeTime(const QString &t)
{
    if (m_fakeTime == t)
        return;
    m_fakeTime = t;
    Q_EMIT fakeTimeChanged();
}

bool Session::loadDevice(const QString &name)
{
    // Lookup: explicit .json path, /etc/tessera/devices/<name>.json (local
    // tweaks on a device), then the profiles bundled in Tessera.Core.
    QString path = QStringLiteral(":/qt/qml/Tessera/Core/assets/devices/%1.json").arg(name);
    const QString local = QStringLiteral("/etc/tessera/devices/%1.json").arg(name);
    if (name.endsWith(QLatin1String(".json")) || QFileInfo(name).isAbsolute())
        path = name;
    else if (QFileInfo::exists(local))
        path = local;
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly)) {
        qWarning("tessera: unknown device profile '%s', using fairphone-fp4", qPrintable(name));
        f.setFileName(QStringLiteral(":/qt/qml/Tessera/Core/assets/devices/fairphone-fp4.json"));
        if (!f.open(QIODevice::ReadOnly))
            return false;
    }
    const QJsonObject obj = QJsonDocument::fromJson(f.readAll()).object();
    m_device = obj.toVariantMap();
    m_deviceName = obj.value(QStringLiteral("name")).toString();
    Q_EMIT deviceChanged();
    return true;
}

QString Session::findFreeSocketName(const QString &prefix)
{
    QString runtime = qEnvironmentVariable("XDG_RUNTIME_DIR");
    if (runtime.isEmpty())
        runtime = QDir::tempPath();
    for (int i = 0; i < 64; ++i) {
        const QString name = QStringLiteral("%1-%2").arg(prefix).arg(i);
        // Same rule as libwayland: a name is in use only while its owner holds
        // the flock on <name>.lock. Socket files left by a crashed compositor
        // are stale and get replaced, so a restart keeps the same name.
        const QByteArray lockPath = QFile::encodeName(runtime + QLatin1Char('/') + name + QStringLiteral(".lock"));
        const int fd = ::open(lockPath.constData(), O_CREAT | O_RDWR | O_CLOEXEC, 0660);
        if (fd < 0)
            continue;
        const bool free = ::flock(fd, LOCK_EX | LOCK_NB) == 0;
        ::close(fd); // releases the lock; the compositor takes it for real
        if (free)
            return name;
    }
    return QStringLiteral("%1-%2").arg(prefix).arg(QCoreApplication::applicationPid());
}
