// SPDX-License-Identifier: GPL-3.0-or-later
#include "livesettings.h"

#include "devicecapabilities.h"
#include "haptics.h"
#include "iconpacks.h"
#include "session.h"
#include "settingsstore.h"
#include "shellstate.h"

#include <QDateTime>
#include <QJSEngine>

namespace {
// Text sizes per style and step (foundations spec 3.4): {size, leading} for steps 0..11
// (xSmall, Small, Medium, Large = default, xLarge, xxLarge, xxxLarge, AX1..AX5). Not interpolated.
struct TextStyleRow {
    const char *name;
    int size[12];
    int leading[12];
};
const TextStyleRow kTextTable[] = {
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
constexpr int kBodyRow = 5;
constexpr int kMaxStandardStep = 6;
constexpr int kMaxStep = 11;

const TextStyleRow &rowFor(const QString &style)
{
    for (const TextStyleRow &r : kTextTable) {
        if (style == QLatin1String(r.name))
            return r;
    }
    return kTextTable[kBodyRow];
}

const QStringList &accents()
{
    static const QStringList a = {QStringLiteral("blue"), QStringLiteral("purple"), QStringLiteral("pink"), QStringLiteral("red"),
                                  QStringLiteral("orange"), QStringLiteral("yellow"), QStringLiteral("green"), QStringLiteral("gray")};
    return a;
}
} // namespace

int LiveSettings::textSizeFor(const QString &style, int step)
{
    return rowFor(style).size[qBound(0, step, kMaxStep)];
}

int LiveSettings::leadingFor(const QString &style, int step)
{
    return rowFor(style).leading[qBound(0, step, kMaxStep)];
}

QStringList LiveSettings::textStyles()
{
    QStringList out;
    for (const TextStyleRow &r : kTextTable)
        out << QLatin1String(r.name);
    return out;
}

LiveSettings *LiveSettings::instance()
{
    static LiveSettings *s = new LiveSettings;
    return s;
}

LiveSettings *LiveSettings::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

LiveSettings::LiveSettings(QObject *parent)
    : QObject(parent)
{
    // The performance tier's defaults are in the store before the first read.
    DeviceCapabilities::instance();
    SettingsStore *store = SettingsStore::instance();
    connect(store, &SettingsStore::changed, this, [this] { refresh(); });
    // The store re-targets itself in tests (setPath): that is a change of every key.
    connect(store, &SettingsStore::pathChanged, this, [this] { refresh(); });
    m_focusTimer.setInterval(30 * 1000);
    connect(&m_focusTimer, &QTimer::timeout, this, &LiveSettings::evaluateFocus);
    m_focusTimer.start();
    refresh();
}

qreal LiveSettings::textScale() const
{
    return kTextTable[kBodyRow].size[qBound(0, m_textSize, kMaxStep)] / 17.0;
}

QVariantMap LiveSettings::notificationPrefs(const QString &appId, const QVariant &) const
{
    const QVariantMap mine = m_notifApps.value(appId).toMap();
    return {{QStringLiteral("allow"), mine.value(QStringLiteral("allow"), true).toBool()},
            {QStringLiteral("banners"), mine.value(QStringLiteral("banners"), true).toBool()},
            {QStringLiteral("sounds"), mine.value(QStringLiteral("sounds"), true).toBool()}};
}

bool LiveSettings::inFocusWindow() const
{
    if (m_focusFrom == m_focusTo)
        return false;
    QDateTime now = QDateTime::currentDateTime();
    const QString fake = Session::instance()->fakeTime();
    if (!fake.isEmpty()) {
        const QDateTime f = QDateTime::fromString(fake, Qt::ISODate);
        if (f.isValid())
            now = f;
    }
    const int h = now.time().hour();
    return m_focusFrom < m_focusTo ? (h >= m_focusFrom && h < m_focusTo) : (h >= m_focusFrom || h < m_focusTo);
}

void LiveSettings::evaluateFocus()
{
    if (!m_focusScheduled) {
        m_lastFocus = -1;
        return;
    }
    const int inside = inFocusWindow() ? 1 : 0;
    if (inside == m_lastFocus)
        return;
    const bool first = m_lastFocus < 0;
    m_lastFocus = inside;
    // On the first look (start-up, or the schedule was just switched on) only ever turn Do Not Disturb
    // on: a manual choice made outside the window must not be undone by merely enabling the schedule.
    if (first && !inside)
        return;
    ShellState::instance()->setProperty("doNotDisturb", inside == 1);
}

void LiveSettings::refresh()
{
    SettingsStore *s = SettingsStore::instance();
    bool focusFlag = false, focusScheduleFlag = false, homeFlag = false, notifFlag = false, any = false;

    auto upd = [&](auto &member, const auto &value, void (LiveSettings::*sig)()) {
        if (member == value)
            return;
        member = value;
        any = true;
        Q_EMIT(this->*sig)();
    };
    auto updQuiet = [&](auto &member, const auto &value, bool &flag) {
        if (member == value)
            return;
        member = value;
        flag = true;
        any = true;
    };

    const bool hapticsBefore = m_haptics;
    upd(m_haptics, s->value(QStringLiteral("sound.haptics"), true).toBool(), &LiveSettings::hapticsEnabledChanged);
    upd(m_keyboardClicks, s->value(QStringLiteral("sound.keyboardClicks"), false).toBool(), &LiveSettings::keyboardClicksChanged);
    upd(m_lockSound, s->value(QStringLiteral("sound.lockSound"), true).toBool(), &LiveSettings::lockSoundChanged);
    upd(m_ringtone, s->value(QStringLiteral("sound.ringtone"), QStringLiteral("pulse")).toString(), &LiveSettings::ringtoneChanged);
    upd(m_autoLock, qMax(0, s->value(QStringLiteral("display.autoLock"), 120).toInt()), &LiveSettings::autoLockSecondsChanged);
    upd(m_largerText, s->value(QStringLiteral("accessibility.largerText"), false).toBool(), &LiveSettings::largerTextChanged);
    {
        // Steps 7..11 exist only while "Larger accessibility sizes" is on; off clamps them to 6.
        const int size = qBound(0, s->value(QStringLiteral("display.textSize"), 3).toInt(), m_largerText ? kMaxStep : kMaxStandardStep);
        if (size != m_textSize) {
            m_textSize = size;
            any = true;
            Q_EMIT textSizeChanged();
            Q_EMIT textScaleChanged();
        }
    }
    upd(m_bold, s->value(QStringLiteral("accessibility.boldText"), false).toBool(), &LiveSettings::boldTextChanged);
    upd(m_reduceTransparency, s->value(QStringLiteral("accessibility.reduceTransparency"), false).toBool(),
        &LiveSettings::reduceTransparencyChanged);
    {
        const QString q = s->value(QStringLiteral("display.blurQuality"), QStringLiteral("efficient")).toString();
        upd(m_blurQuality, q == QLatin1String("full") ? q : QStringLiteral("efficient"), &LiveSettings::blurQualityChanged);
    }
    upd(m_perfOverlay, s->value(QStringLiteral("developer.perfOverlay"), false).toBool(), &LiveSettings::perfOverlayChanged);
    // Defaults of these three come from the performance tier (SettingsStore::setDefaults).
    upd(m_parallax, s->value(QStringLiteral("display.parallax"), true).toBool(), &LiveSettings::parallaxChanged);
    upd(m_appPrewarm, s->value(QStringLiteral("apps.prewarm"), true).toBool(), &LiveSettings::appPrewarmChanged);
    upd(m_facePrewarm, s->value(QStringLiteral("face.prewarm"), true).toBool(), &LiveSettings::facePrewarmChanged);
    upd(m_renderLate, s->value(QStringLiteral("developer.renderLate"), false).toBool(), &LiveSettings::renderLateChanged);
    upd(m_showTouches, s->value(QStringLiteral("developer.showTouches"), false).toBool(), &LiveSettings::showTouchesChanged);
    {
        bool voiceFlag = false;
        updQuiet(m_voiceEnabled, s->value(QStringLiteral("voice.enabled"), false).toBool(), voiceFlag);
        updQuiet(m_voiceWakeWord, s->value(QStringLiteral("voice.wakeWord"), true).toBool(), voiceFlag);
        updQuiet(m_voicePressPower, s->value(QStringLiteral("voice.pressPower"), true).toBool(), voiceFlag);
        updQuiet(m_voiceWhenLocked, s->value(QStringLiteral("voice.whenLocked"), true).toBool(), voiceFlag);
        QString sp = s->value(QStringLiteral("voice.speakReplies"), QStringLiteral("silent")).toString();
        if (sp != QLatin1String("always") && sp != QLatin1String("never"))
            sp = QStringLiteral("silent");
        updQuiet(m_voiceSpeak, sp, voiceFlag);
        if (voiceFlag)
            Q_EMIT voiceOptionsChanged();
    }
    upd(m_increaseContrast, s->value(QStringLiteral("accessibility.increaseContrast"), false).toBool(),
        &LiveSettings::increaseContrastChanged);
    bool a11yFlag = false, kbFlag = false, lockFlag = false, iconFlag = false;
    updQuiet(m_buttonShapes, s->value(QStringLiteral("accessibility.buttonShapes"), false).toBool(), a11yFlag);
    updQuiet(m_onOffLabels, s->value(QStringLiteral("accessibility.onOffLabels"), false).toBool(), a11yFlag);
    updQuiet(m_dwc, s->value(QStringLiteral("accessibility.differentiateWithoutColor"), false).toBool(), a11yFlag);
    {
        QString accent = s->value(QStringLiteral("appearance.accent"), QStringLiteral("blue")).toString();
        if (!accents().contains(accent))
            accent = QStringLiteral("blue");
        upd(m_accent, accent, &LiveSettings::accentChanged);
    }
    {
        static const QStringList styles = {QStringLiteral("default"), QStringLiteral("dark"), QStringLiteral("tinted"),
                                           QStringLiteral("auto")};
        QString style = s->value(QStringLiteral("homescreen.iconStyle"), QStringLiteral("default")).toString();
        if (style == QLatin1String("light"))
            style = QStringLiteral("default"); // Settings may say "light" for the default look
        if (!styles.contains(style))
            style = QStringLiteral("default");
        updQuiet(m_iconStyle, style, iconFlag);
        updQuiet(m_iconTintHue, ((s->value(QStringLiteral("homescreen.iconTint"), 210).toInt() % 360) + 360) % 360, iconFlag);
        const QString pack = s->value(QStringLiteral("homescreen.iconPack"), QString()).toString();
        updQuiet(m_iconPack, IconPacks::isSafeName(pack) ? pack : QString(), iconFlag);
    }
    {
        static const char *const kbKeys[] = {"keyboard.autoCapitalization", "keyboard.autoCorrection", "keyboard.predictive",
                                             "keyboard.capsLock", "keyboard.periodShortcut", "keyboard.smartPunctuation",
                                             "keyboard.characterPreview", "keyboard.slideToType", "sound.keyboardHaptics"};
        for (int i = 0; i < 9; ++i)
            updQuiet(m_kb[i], s->value(QLatin1String(kbKeys[i]), i != 8).toBool(), kbFlag);
    }
    updQuiet(m_lockAccessories,
             s->value(QStringLiteral("lockscreen.accessories"), QStringList{QStringLiteral("flashlight"), QStringLiteral("camera")})
                 .toStringList(),
             lockFlag);
    if (a11yFlag)
        Q_EMIT accessibilityOptionsChanged();
    if (iconFlag)
        Q_EMIT iconStyleChanged();
    if (kbFlag)
        Q_EMIT keyboardOptionsChanged();
    if (lockFlag)
        Q_EMIT lockOptionsChanged();
    upd(m_use24h, s->contains(QStringLiteral("datetime.use24h")) ? (s->value(QStringLiteral("datetime.use24h")).toBool() ? 1 : 0) : -1,
        &LiveSettings::use24hOverrideChanged);

    updQuiet(m_focusScheduled, s->value(QStringLiteral("focus.scheduled"), false).toBool(), focusScheduleFlag);
    updQuiet(m_focusFrom, qBound(0, s->value(QStringLiteral("focus.fromHour"), 22).toInt(), 23), focusScheduleFlag);
    updQuiet(m_focusTo, qBound(0, s->value(QStringLiteral("focus.toHour"), 7).toInt(), 23), focusScheduleFlag);
    if (focusScheduleFlag)
        focusFlag = true;
    updQuiet(m_focusAllowCalls, s->value(QStringLiteral("focus.allowCalls"), 1).toInt(), focusFlag);
    updQuiet(m_focusRepeatCalls, s->value(QStringLiteral("focus.repeatCalls"), true).toBool(), focusFlag);

    updQuiet(m_newAppsToHome, s->value(QStringLiteral("home.newApps"), QStringLiteral("home")).toString() != QLatin1String("library"), homeFlag);
    updQuiet(m_homeLabels, s->value(QStringLiteral("home.labels"), true).toBool(), homeFlag);
    updQuiet(m_homeBadges, s->value(QStringLiteral("home.badges"), true).toBool(), homeFlag);
    updQuiet(m_homeSuggestions, s->value(QStringLiteral("home.suggestions"), true).toBool(), homeFlag);

    updQuiet(m_previews, s->value(QStringLiteral("notifications.previews"), true).toBool(), notifFlag);
    {
        static const QStringList modes = {QStringLiteral("always"), QStringLiteral("whenUnlocked"), QStringLiteral("never")};
        QString mode = s->value(QStringLiteral("notifications.previewsMode")).toString();
        if (!modes.contains(mode))
            mode = m_previews ? QStringLiteral("always") : QStringLiteral("never");
        updQuiet(m_previewsMode, mode, notifFlag);
        static const QStringList displays = {QStringLiteral("count"), QStringLiteral("stack"), QStringLiteral("list")};
        QString disp = s->value(QStringLiteral("notifications.lockDisplay"), QStringLiteral("stack")).toString();
        if (!displays.contains(disp))
            disp = QStringLiteral("stack");
        updQuiet(m_lockDisplay, disp, notifFlag);
    }
    updQuiet(m_notifApps, s->value(QStringLiteral("notifications.apps")).toMap(), notifFlag);

    if (focusFlag)
        Q_EMIT focusChanged();
    if (homeFlag)
        Q_EMIT homeOptionsChanged();
    if (notifFlag)
        Q_EMIT notificationPrefsChanged();
    if (any) {
        ++m_revision;
        Q_EMIT revisionChanged();
    }

    // Side effects on core singletons: only when the key changed (tests may set Haptics.enabled directly).
    if (m_haptics != hapticsBefore || !m_applied)
        Haptics::instance()->setEnabled(m_haptics);
    m_applied = true;
    const QString tag = s->value(QStringLiteral("locale")).toString();
    if (!tag.isEmpty() && tag != Session::instance()->locale())
        Session::instance()->setLocale(tag);
    // Only a schedule change is a "first look"; option changes must not re-force a manual DND-off.
    if (focusScheduleFlag) {
        m_lastFocus = -1;
        evaluateFocus();
    }
}
