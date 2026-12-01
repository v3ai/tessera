// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QTimer>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

// The shell's live view of the preferences the Settings app writes to settings.json.
//
// SettingsStore already watches the file; this class turns the raw keys into typed, change-notifying
// properties that modules bind to, and applies the ones that belong to core singletons itself:
//
//   sound.haptics            -> Haptics.enabled
//   locale                   -> Session.locale
//   focus.scheduled/from/to  -> ShellState.doNotDisturb at each schedule edge (a manual toggle in
//                               between holds until the next edge, like the auto appearance)
//
// shell.conf (appearance, Do Not Disturb, Low Power Mode, Reduce Motion) is watched by ShellState itself.
// The full key table is docs/SETTINGS-KEYS.md. Created for every engine that imports Tessera.Core.
class LiveSettings : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    // --- sound / haptics (sound.*)
    Q_PROPERTY(bool hapticsEnabled READ hapticsEnabled NOTIFY hapticsEnabledChanged)
    Q_PROPERTY(bool keyboardClicks READ keyboardClicks NOTIFY keyboardClicksChanged)
    Q_PROPERTY(bool lockSound READ lockSound NOTIFY lockSoundChanged)
    Q_PROPERTY(QString ringtone READ ringtone NOTIFY ringtoneChanged)
    // --- display (display.*, accessibility.*)
    Q_PROPERTY(int autoLockSeconds READ autoLockSeconds NOTIFY autoLockSecondsChanged) // 0 = never
    Q_PROPERTY(int textSize READ textSize NOTIFY textSizeChanged)                       // 0..6, 3 = normal
    Q_PROPERTY(qreal textScale READ textScale NOTIFY textScaleChanged)                  // multiplier for Theme fonts
    Q_PROPERTY(bool boldText READ boldText NOTIFY boldTextChanged)
    Q_PROPERTY(bool reduceTransparency READ reduceTransparency NOTIFY reduceTransparencyChanged)
    // --- clock (datetime.use24h): -1 = not set (follow the locale), 0 = 12 h, 1 = 24 h
    Q_PROPERTY(int use24hOverride READ use24hOverride NOTIFY use24hOverrideChanged)
    // --- focus (focus.*)
    Q_PROPERTY(bool focusScheduled READ focusScheduled NOTIFY focusChanged)
    Q_PROPERTY(int focusFromHour READ focusFromHour NOTIFY focusChanged)
    Q_PROPERTY(int focusToHour READ focusToHour NOTIFY focusChanged)
    Q_PROPERTY(int focusAllowCalls READ focusAllowCalls NOTIFY focusChanged) // 0 everyone, 1 favorites, 2 no one
    Q_PROPERTY(bool focusRepeatCalls READ focusRepeatCalls NOTIFY focusChanged)
    // --- home screen (home.*)
    Q_PROPERTY(bool newAppsToHome READ newAppsToHome NOTIFY homeOptionsChanged) // false = App Library only
    Q_PROPERTY(bool homeLabels READ homeLabels NOTIFY homeOptionsChanged)
    Q_PROPERTY(bool homeBadges READ homeBadges NOTIFY homeOptionsChanged)
    Q_PROPERTY(bool homeSuggestions READ homeSuggestions NOTIFY homeOptionsChanged)
    // --- notifications (notifications.*)
    Q_PROPERTY(bool notificationPreviews READ notificationPreviews NOTIFY notificationPrefsChanged)
    // Bumped by every change of any key above: put it into bindings that call notificationPrefs().
    Q_PROPERTY(int revision READ revision NOTIFY revisionChanged)

public:
    static LiveSettings *instance();
    static LiveSettings *create(QQmlEngine *, QJSEngine *);

    bool hapticsEnabled() const { return m_haptics; }
    bool keyboardClicks() const { return m_keyboardClicks; }
    bool lockSound() const { return m_lockSound; }
    QString ringtone() const { return m_ringtone; }
    int autoLockSeconds() const { return m_autoLock; }
    int textSize() const { return m_textSize; }
    qreal textScale() const;
    bool boldText() const { return m_bold; }
    bool reduceTransparency() const { return m_reduceTransparency; }
    int use24hOverride() const { return m_use24h; }
    bool focusScheduled() const { return m_focusScheduled; }
    int focusFromHour() const { return m_focusFrom; }
    int focusToHour() const { return m_focusTo; }
    int focusAllowCalls() const { return m_focusAllowCalls; }
    bool focusRepeatCalls() const { return m_focusRepeatCalls; }
    bool newAppsToHome() const { return m_newAppsToHome; }
    bool homeLabels() const { return m_homeLabels; }
    bool homeBadges() const { return m_homeBadges; }
    bool homeSuggestions() const { return m_homeSuggestions; }
    bool notificationPreviews() const { return m_previews; }
    int revision() const { return m_revision; }

    // Per-app notification preferences {allow, banners, sounds} (all true when the app has no entry).
    // Keys are desktop ids without ".desktop", as the notification server derives them.
    Q_INVOKABLE QVariantMap notificationPrefs(const QString &appId, const QVariant &dependency = QVariant()) const;
    // True while the Focus schedule says it is quiet time now.
    Q_INVOKABLE bool inFocusWindow() const;
    // Re-read every key (the store's changed() signal calls this).
    Q_INVOKABLE void refresh();
    // Re-run the Focus schedule (a timer does it every 30 s).
    Q_INVOKABLE void evaluateFocus();

Q_SIGNALS:
    void hapticsEnabledChanged();
    void keyboardClicksChanged();
    void lockSoundChanged();
    void ringtoneChanged();
    void autoLockSecondsChanged();
    void textSizeChanged();
    void textScaleChanged();
    void boldTextChanged();
    void reduceTransparencyChanged();
    void use24hOverrideChanged();
    void focusChanged();
    void homeOptionsChanged();
    void notificationPrefsChanged();
    void revisionChanged();

private:
    explicit LiveSettings(QObject *parent = nullptr);

    bool m_haptics = true;
    bool m_keyboardClicks = true;
    bool m_lockSound = true;
    QString m_ringtone = QStringLiteral("pulse");
    int m_autoLock = 30;
    int m_textSize = 3;
    bool m_bold = false;
    bool m_reduceTransparency = false;
    int m_use24h = -1;
    bool m_focusScheduled = false;
    int m_focusFrom = 22;
    int m_focusTo = 7;
    int m_focusAllowCalls = 1;
    bool m_focusRepeatCalls = true;
    bool m_newAppsToHome = true;
    bool m_homeLabels = true;
    bool m_homeBadges = true;
    bool m_homeSuggestions = true;
    bool m_previews = true;
    QVariantMap m_notifApps;
    int m_revision = 0;
    int m_lastFocus = -1; // schedule state at the last evaluation: -1 unknown, 0 outside, 1 inside
    bool m_applied = false;
    QTimer m_focusTimer;
};
