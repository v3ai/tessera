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
std::atomic<bool> g_instant{false};

// Foundations spec 3.4: size / leading per style and step (0 xSmall .. 3 Large .. 6 xxxLarge,
// 7..11 AX1..AX5). The table is the source of truth: no interpolation, 11 pt floor.
struct StyleRow {
    const char *name;
    int size[12];
    int leading[12];
};
const StyleRow kStyles[] = {
    {"largeTitle", {31, 32, 33, 34, 36, 38, 40, 44, 48, 52, 56, 60}, {38, 39, 40, 41, 43, 46, 48, 52, 57, 61, 66, 70}},
    {"title1", {25, 26, 27, 28, 30, 32, 34, 38, 43, 48, 53, 58}, {31, 32, 33, 34, 37, 39, 41, 46, 51, 57, 62, 68}},
    {"title2", {19, 20, 21, 22, 24, 26, 28, 34, 39, 44, 50, 56}, {24, 25, 26, 28, 30, 32, 34, 41, 47, 52, 59, 66}},
    {"title3", {17, 18, 19, 20, 22, 24, 26, 31, 37, 43, 49, 55}, {22, 23, 24, 25, 28, 30, 32, 38, 44, 51, 58, 65}},
    {"headline", {14, 15, 16, 17, 19, 21, 23, 28, 33, 40, 47, 53}, {19, 20, 21, 22, 24, 26, 29, 34, 40, 48, 56, 62}},
    {"body", {14, 15, 16, 17, 19, 21, 23, 28, 33, 40, 47, 53}, {19, 20, 21, 22, 24, 26, 29, 34, 40, 48, 56, 62}},
    {"callout", {13, 14, 15, 16, 18, 20, 22, 26, 32, 38, 44, 51}, {18, 19, 20, 21, 23, 25, 28, 32, 39, 46, 52, 60}},
    {"subheadline", {12, 13, 14, 15, 17, 19, 21, 25, 30, 36, 42, 49}, {16, 18, 19, 20, 22, 24, 28, 31, 37, 43, 50, 58}},
    {"footnote", {12, 12, 12, 13, 15, 17, 19, 23, 27, 33, 38, 44}, {16, 16, 16, 18, 20, 22, 24, 29, 33, 40, 46, 52}},
    {"caption1", {11, 11, 11, 12, 14, 16, 18, 22, 26, 32, 37, 43}, {13, 13, 13, 16, 19, 21, 23, 28, 32, 39, 44, 51}},
    {"caption2", {11, 11, 11, 11, 13, 15, 17, 20, 24, 29, 34, 40}, {13, 13, 13, 13, 18, 20, 22, 25, 30, 35, 41, 48}},
};

const StyleRow &styleRow(const QString &style)
{
    for (const StyleRow &r : kStyles) {
        if (style == QLatin1String(r.name))
            return r;
    }
    return kStyles[5]; // body
}

void flatten(const QJsonObject &o, const QString &prefix, QVariantMap &out)
{
    for (auto it = o.begin(); it != o.end(); ++it) {
        const QString key = prefix.isEmpty() ? it.key() : prefix + QLatin1Char('.') + it.key();
        if (it.value().isObject())
            flatten(it.value().toObject(), key, out);
        else
            out.insert(key, it.value().toVariant());
    }
}
} // namespace

bool KitSettings::systemHaptics() { return g_haptics.load(); }
bool KitSettings::systemInstantAnimations() { return g_instant.load(); }

int KitSettings::tableSize(const QString &style, int step) { return styleRow(style).size[qBound(0, step, 11)]; }
int KitSettings::tableLeading(const QString &style, int step) { return styleRow(style).leading[qBound(0, step, 11)]; }
int KitSettings::styleSize(const QString &style, int step) const { return tableSize(style, step < 0 ? m_textStep : step); }
int KitSettings::styleLeading(const QString &style, int step) const { return tableLeading(style, step < 0 ? m_textStep : step); }

qreal KitSettings::textScale() const { return tableSize(QStringLiteral("body"), m_textStep) / 17.0; }

KitSettings::KitSettings(QObject *parent)
    : QObject(parent)
{
    m_mock = qEnvironmentVariable("TESSERA_MOCK") == QLatin1String("1") || qEnvironmentVariableIsSet("TESSERA_APP_SHOT");
    if (qEnvironmentVariableIsSet("TESSERA_KIT_DARK"))
        m_envDark = qEnvironmentVariableIntValue("TESSERA_KIT_DARK") ? 1 : 0;
    if (qEnvironmentVariableIntValue("TESSERA_INSTANT_ANIMATIONS") > 0) {
        m_instant = true;
        g_instant.store(true);
    }
    const QByteArray envJson = qgetenv("TESSERA_KIT_SETTINGS");
    if (!envJson.isEmpty())
        flatten(QJsonDocument::fromJson(envJson).object(), QString(), m_envValues);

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
    apply();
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

int KitSettings::reduceMotionOverride() const
{
    const auto it = m_overrides.constFind(QStringLiteral("reduceMotion"));
    if (it == m_overrides.constEnd())
        return -1;
    return it->toBool() ? 1 : 0;
}

// Same as setOverride("reduceMotion", ...), with -1 removing the override.
void KitSettings::setReduceMotionOverride(int v)
{
    v = qBound(-1, v, 1);
    if (v == reduceMotionOverride())
        return;
    const bool before = m_reduceMotion;
    setOverride(QStringLiteral("reduceMotion"), v < 0 ? QVariant() : QVariant(v == 1));
    if (before == m_reduceMotion)
        Q_EMIT reduceMotionChanged(); // the override changed even though the effective value did not
}

void KitSettings::setInstantAnimations(bool on)
{
    g_instant.store(on);
    if (on == m_instant)
        return;
    m_instant = on;
    Q_EMIT instantAnimationsChanged();
}

QVariant KitSettings::value(const QString &key, const QVariant &fallback) const
{
    auto it = m_overrides.constFind(key);
    if (it != m_overrides.constEnd())
        return *it;
    it = m_envValues.constFind(key);
    if (it != m_envValues.constEnd())
        return *it;
    it = m_fileValues.constFind(key);
    if (it != m_fileValues.constEnd())
        return *it;
    return fallback;
}

void KitSettings::setOverride(const QString &key, const QVariant &v)
{
    if (!v.isValid() || v.isNull())
        m_overrides.remove(key);
    else
        m_overrides.insert(key, v);
    apply();
}

void KitSettings::clearOverrides()
{
    if (m_overrides.isEmpty())
        return;
    m_overrides.clear();
    apply();
}

// Recompute the effective values from file, environment and overrides; notify what changed.
void KitSettings::apply()
{
    const bool larger = value(QStringLiteral("accessibility.largerText"), false).toBool();
    int step = qBound(0, value(QStringLiteral("display.textSize"), 3).toInt(), 11);
    if (!larger && step > 6)
        step = 6;
    const bool bold = value(QStringLiteral("accessibility.boldText"), false).toBool();
    if (step != m_textStep || larger != m_largerText || bold != m_bold) {
        m_textStep = step;
        m_largerText = larger;
        m_bold = bold;
        Q_EMIT textChanged();
    }

    const bool rt = value(QStringLiteral("accessibility.reduceTransparency"), false).toBool();
    const bool ic = value(QStringLiteral("accessibility.increaseContrast"), false).toBool();
    const bool shapes = value(QStringLiteral("accessibility.buttonShapes"), false).toBool();
    const bool onOff = value(QStringLiteral("accessibility.onOffLabels"), false).toBool();
    const bool dwc = value(QStringLiteral("accessibility.differentiateWithoutColor"), false).toBool();
    if (rt != m_reduceTransparency || ic != m_increaseContrast || shapes != m_buttonShapes || onOff != m_onOffLabels
        || dwc != m_dwc) {
        m_reduceTransparency = rt;
        m_increaseContrast = ic;
        m_buttonShapes = shapes;
        m_onOffLabels = onOff;
        m_dwc = dwc;
        Q_EMIT accessibilityChanged();
    }

    const QString accent = value(QStringLiteral("appearance.accent"), QStringLiteral("blue")).toString();
    if (accent != m_accent) {
        m_accent = accent;
        Q_EMIT accentChanged();
    }

    const bool rm = value(QStringLiteral("reduceMotion"), false).toBool();
    if (rm != m_reduceMotion) {
        m_reduceMotion = rm;
        Q_EMIT reduceMotionChanged();
    }

    const bool haptics = value(QStringLiteral("sound.haptics"), true).toBool();
    g_haptics.store(haptics);
    if (haptics != m_haptics) {
        m_haptics = haptics;
        Q_EMIT hapticsEnabledChanged();
    }
}

void KitSettings::reload()
{
    if (m_ignoreFile)
        return;
    reloadJson();
    if (QFileInfo::exists(m_file)) {
        QSettings s(m_file, QSettings::IniFormat);
        const bool beforeDark = dark();
        m_fileDark = s.value(QStringLiteral("darkMode"), false).toBool();
        if (beforeDark != dark())
            Q_EMIT darkChanged();
        m_fileValues.insert(QStringLiteral("reduceMotion"), s.value(QStringLiteral("reduceMotion"), false).toBool());
    }
    apply();
}

// settings.json: display.textSize, accessibility.*, appearance.accent, sound.haptics (all optional).
void KitSettings::reloadJson()
{
    QJsonObject root;
    QFile f(m_jsonFile);
    if (f.open(QIODevice::ReadOnly))
        root = QJsonDocument::fromJson(f.readAll()).object();
    m_fileValues.clear();
    flatten(root, QString(), m_fileValues);
    m_fileValues.remove(QStringLiteral("reduceMotion"));
}
