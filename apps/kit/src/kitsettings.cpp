// SPDX-License-Identifier: GPL-3.0-or-later
#include "kitsettings.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <atomic>
#include <QSettings>
#include <QStandardPaths>

namespace {
std::atomic<bool> g_haptics{true};
const qreal kTextScale[] = {0.82, 0.88, 0.94, 1.0, 1.12, 1.25, 1.4}; // keep equal to LiveSettings (core)
}

bool KitSettings::systemHaptics() { return g_haptics.load(); }

qreal KitSettings::textScale() const { return kTextScale[qBound(0, m_textSize, 6)]; }

KitSettings::KitSettings(QObject *parent)
    : QObject(parent)
{
    m_mock = qEnvironmentVariable("TESSERA_MOCK") == QLatin1String("1") || qEnvironmentVariableIsSet("TESSERA_APP_SHOT");
    if (qEnvironmentVariableIsSet("TESSERA_KIT_DARK"))
        m_envDark = qEnvironmentVariableIntValue("TESSERA_KIT_DARK") ? 1 : 0;

    // Screenshots and ephemeral runs are hermetic: they must not depend on the developer's own
    // shell.conf. TESSERA_KIT_FOLLOW_SHELL=1 opts back in.
    m_ignoreFile = qEnvironmentVariableIsSet("TESSERA_APP_SHOT") && qEnvironmentVariable("TESSERA_KIT_FOLLOW_SHELL") != QLatin1String("1");

    const QString dir = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + QStringLiteral("/tessera");
    m_file = dir + QStringLiteral("/shell.conf");
    m_jsonFile = dir + QStringLiteral("/settings.json");

    m_debounce.setSingleShot(true);
    m_debounce.setInterval(50);
    connect(&m_debounce, &QTimer::timeout, this, &KitSettings::reload);
    // QSettings replaces the file atomically, so watch the directory as well as the file.
    auto rearm = [this, dir] {
        if (QFileInfo(dir).isDir() && !m_watcher.directories().contains(dir))
            m_watcher.addPath(dir);
        if (QFileInfo::exists(m_file) && !m_watcher.files().contains(m_file))
            m_watcher.addPath(m_file);
        if (QFileInfo::exists(m_jsonFile) && !m_watcher.files().contains(m_jsonFile))
            m_watcher.addPath(m_jsonFile);
        m_debounce.start();
    };
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, rearm);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, rearm);
    if (QFileInfo(dir).isDir())
        m_watcher.addPath(dir);
    if (QFileInfo::exists(m_file))
        m_watcher.addPath(m_file);
    if (QFileInfo::exists(m_jsonFile))
        m_watcher.addPath(m_jsonFile);
    reload();
}

bool KitSettings::dark() const
{
    if (m_darkOverride >= 0)
        return m_darkOverride == 1;
    if (m_envDark >= 0)
        return m_envDark == 1;
    return m_fileDark;
}

void KitSettings::setDarkOverride(int v)
{
    v = qBound(-1, v, 1);
    if (v == m_darkOverride)
        return;
    m_darkOverride = v;
    Q_EMIT darkChanged();
}

void KitSettings::setReduceMotionOverride(int v)
{
    v = qBound(-1, v, 1);
    if (v == m_reduceMotionOverride)
        return;
    m_reduceMotionOverride = v;
    Q_EMIT reduceMotionChanged();
}

void KitSettings::reload()
{
    if (m_ignoreFile)
        return;
    reloadJson();
    if (!QFileInfo::exists(m_file))
        return;
    QSettings s(m_file, QSettings::IniFormat);
    const bool beforeDark = dark();
    m_fileDark = s.value(QStringLiteral("darkMode"), false).toBool();
    if (beforeDark != dark())
        Q_EMIT darkChanged();
    const bool rm = s.value(QStringLiteral("reduceMotion"), false).toBool();
    if (rm != m_reduceMotion) {
        m_reduceMotion = rm;
        Q_EMIT reduceMotionChanged();
    }
}

// settings.json: display.textSize, accessibility.boldText, sound.haptics (all optional).
void KitSettings::reloadJson()
{
    QJsonObject root;
    QFile f(m_jsonFile);
    if (f.open(QIODevice::ReadOnly))
        root = QJsonDocument::fromJson(f.readAll()).object();
    const int size = qBound(0, root.value(QStringLiteral("display")).toObject().value(QStringLiteral("textSize")).toInt(3), 6);
    const bool bold = root.value(QStringLiteral("accessibility")).toObject().value(QStringLiteral("boldText")).toBool(false);
    const bool haptics = root.value(QStringLiteral("sound")).toObject().value(QStringLiteral("haptics")).toBool(true);
    if (size != m_textSize || bold != m_bold) {
        m_textSize = size;
        m_bold = bold;
        Q_EMIT textChanged();
    }
    if (haptics != m_haptics) {
        m_haptics = haptics;
        g_haptics.store(haptics);
        Q_EMIT hapticsEnabledChanged();
    }
}
