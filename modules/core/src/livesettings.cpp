// SPDX-License-Identifier: GPL-3.0-or-later
#include "livesettings.h"

#include "haptics.h"
#include "session.h"
#include "settingsstore.h"
#include "shellstate.h"

#include <QDateTime>
#include <QJSEngine>

namespace {
// Text size steps of the Settings slider (index 3 is the default).
const qreal kTextScale[] = {0.82, 0.88, 0.94, 1.0, 1.12, 1.25, 1.4};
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
    return kTextScale[qBound(0, m_textSize, 6)];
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
    upd(m_keyboardClicks, s->value(QStringLiteral("sound.keyboardClicks"), true).toBool(), &LiveSettings::keyboardClicksChanged);
    upd(m_lockSound, s->value(QStringLiteral("sound.lockSound"), true).toBool(), &LiveSettings::lockSoundChanged);
    upd(m_ringtone, s->value(QStringLiteral("sound.ringtone"), QStringLiteral("pulse")).toString(), &LiveSettings::ringtoneChanged);
    upd(m_autoLock, qMax(0, s->value(QStringLiteral("display.autoLock"), 30).toInt()), &LiveSettings::autoLockSecondsChanged);
    {
        const int size = qBound(0, s->value(QStringLiteral("display.textSize"), 3).toInt(), 6);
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
