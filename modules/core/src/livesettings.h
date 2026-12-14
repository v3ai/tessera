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
    // Text size step 0..11 (display.textSize): 0 xSmall, 3 Large (default), 6 xxxLarge, 7..11 the
    // accessibility sizes AX1..AX5, only while accessibility.largerText is on (else clamped to 6).
    Q_PROPERTY(int textSize READ textSize NOTIFY textSizeChanged)
    Q_PROPERTY(int textStep READ textSize NOTIFY textSizeChanged)                       // = textSize
    // Body size ratio at the current step (body(step) / 17) for legacy callers; styles use textSizeFor().
    Q_PROPERTY(qreal textScale READ textScale NOTIFY textScaleChanged)
    Q_PROPERTY(bool largerText READ largerText NOTIFY largerTextChanged)
    Q_PROPERTY(bool boldText READ boldText NOTIFY boldTextChanged)
    Q_PROPERTY(bool reduceTransparency READ reduceTransparency NOTIFY reduceTransparencyChanged)
    // display.blurQuality: "efficient" (default: half-resolution blurs, snapshots of the underlay) or "full".
    Q_PROPERTY(QString blurQuality READ blurQuality NOTIFY blurQualityChanged)
    // display.parallax: the wallpaper follows the tilt of the phone (Tessera.Wallpaper). Tier default.
    Q_PROPERTY(bool parallax READ parallax NOTIFY parallaxChanged)
    // apps.prewarm: keep an idle tessera-apphost and start X-Tessera-Prewarm apps at idle. Tier default.
    Q_PROPERTY(bool appPrewarm READ appPrewarm NOTIFY appPrewarmChanged)
    // face.prewarm: start the face engine (camera, models) when the phone locks, so a scan begins at
    // once. Off: it starts with the first scan. Tier default.
    Q_PROPERTY(bool facePrewarm READ facePrewarm NOTIFY facePrewarmChanged)
    // developer.perfOverlay: the on-screen frame-time / GPU pill (Tessera.Osd PerfOverlay), default off.
    Q_PROPERTY(bool perfOverlay READ perfOverlay NOTIFY perfOverlayChanged)
    // voice.*: Vera, the voice assistant (Tessera.Voice). wakeWord (default on), pressPower (default on:
    // holding the power button starts Vera, the power menu moves to power + volume up), speakReplies
    // ("always" | "silent" = not in silent mode | "never", default "silent"), whenLocked (default on).
    // voice.enabled: the assistant as a whole, default off; the other voice.* keys only count while it is on
    Q_PROPERTY(bool voiceEnabled READ voiceEnabled NOTIFY voiceOptionsChanged)
    Q_PROPERTY(bool voiceWakeWord READ voiceWakeWord NOTIFY voiceOptionsChanged)
    Q_PROPERTY(bool voicePressPower READ voicePressPower NOTIFY voiceOptionsChanged)
    Q_PROPERTY(QString voiceSpeakReplies READ voiceSpeakReplies NOTIFY voiceOptionsChanged)
    Q_PROPERTY(bool voiceWhenLocked READ voiceWhenLocked NOTIFY voiceOptionsChanged)
    // developer.renderLate: start each frame just before the next vblank (shell/src/renderlate.h), default off.
    Q_PROPERTY(bool renderLate READ renderLate NOTIFY renderLateChanged)
    // developer.showTouches: draw a ring under every touch (TouchVisualizer), default off. TESSERA_SHOW_TOUCHES still works.
    Q_PROPERTY(bool showTouches READ showTouches NOTIFY showTouchesChanged)
    // accessibility.* display options (foundations spec 9)
    Q_PROPERTY(bool increaseContrast READ increaseContrast NOTIFY increaseContrastChanged)
    Q_PROPERTY(bool buttonShapes READ buttonShapes NOTIFY accessibilityOptionsChanged)
    Q_PROPERTY(bool onOffLabels READ onOffLabels NOTIFY accessibilityOptionsChanged)
    Q_PROPERTY(bool differentiateWithoutColor READ differentiateWithoutColor NOTIFY accessibilityOptionsChanged)
    // appearance.accent: "blue" (default), "purple", "pink", "red", "orange", "yellow", "green", "gray"
    Q_PROPERTY(QString accent READ accent NOTIFY accentChanged)
    // homescreen.iconStyle: "default" | "dark" | "tinted" | "auto" (follows the appearance) and
    // homescreen.iconTint: hue 0..359 of the tinted style
    Q_PROPERTY(QString iconStyle READ iconStyle NOTIFY iconStyleChanged)
    Q_PROPERTY(int iconTintHue READ iconTintHue NOTIFY iconStyleChanged)
    // homescreen.iconPack: id of an installed icon pack (docs/ICON-PACKS.md), "" = the apps' own icons
    Q_PROPERTY(QString iconPack READ iconPack NOTIFY iconStyleChanged)
    // --- keyboard (keyboard.*, sound.keyboardHaptics); keyboard spec 2.23
    Q_PROPERTY(bool keyboardAutoCapitalization READ keyboardAutoCapitalization NOTIFY keyboardOptionsChanged)
    Q_PROPERTY(bool keyboardAutoCorrection READ keyboardAutoCorrection NOTIFY keyboardOptionsChanged)
    Q_PROPERTY(bool keyboardPredictive READ keyboardPredictive NOTIFY keyboardOptionsChanged)
    Q_PROPERTY(bool keyboardCapsLock READ keyboardCapsLock NOTIFY keyboardOptionsChanged)
    Q_PROPERTY(bool keyboardPeriodShortcut READ keyboardPeriodShortcut NOTIFY keyboardOptionsChanged)
    Q_PROPERTY(bool keyboardSmartPunctuation READ keyboardSmartPunctuation NOTIFY keyboardOptionsChanged)
    Q_PROPERTY(bool keyboardCharacterPreview READ keyboardCharacterPreview NOTIFY keyboardOptionsChanged)
    Q_PROPERTY(bool keyboardSlideToType READ keyboardSlideToType NOTIFY keyboardOptionsChanged)
    Q_PROPERTY(bool keyboardHaptics READ keyboardHaptics NOTIFY keyboardOptionsChanged)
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
    // notifications.previewsMode: "always" | "whenUnlocked" | "never" (without the key it follows the
    // legacy notifications.previews bool: true -> "always", false -> "never")
    Q_PROPERTY(QString notificationPreviewsMode READ notificationPreviewsMode NOTIFY notificationPrefsChanged)
    // notifications.lockDisplay: "count" | "stack" | "list" (default "stack")
    Q_PROPERTY(QString notificationLockDisplay READ notificationLockDisplay NOTIFY notificationPrefsChanged)
    // lockscreen.accessories: the two lock-screen corner buttons (default ["flashlight", "camera"])
    Q_PROPERTY(QStringList lockAccessories READ lockAccessories NOTIFY lockOptionsChanged)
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
    bool largerText() const { return m_largerText; }
    bool boldText() const { return m_bold; }
    bool reduceTransparency() const { return m_reduceTransparency; }
    QString blurQuality() const { return m_blurQuality; }
    bool perfOverlay() const { return m_perfOverlay; }
    bool parallax() const { return m_parallax; }
    bool appPrewarm() const { return m_appPrewarm; }
    bool facePrewarm() const { return m_facePrewarm; }
    bool renderLate() const { return m_renderLate; }
    bool showTouches() const { return m_showTouches; }
    bool voiceEnabled() const { return m_voiceEnabled; }
    bool voiceWakeWord() const { return m_voiceWakeWord; }
    bool voicePressPower() const { return m_voicePressPower; }
    QString voiceSpeakReplies() const { return m_voiceSpeak; }
    bool voiceWhenLocked() const { return m_voiceWhenLocked; }
    bool increaseContrast() const { return m_increaseContrast; }
    bool buttonShapes() const { return m_buttonShapes; }
    bool onOffLabels() const { return m_onOffLabels; }
    bool differentiateWithoutColor() const { return m_dwc; }
    QString accent() const { return m_accent; }
    QString iconStyle() const { return m_iconStyle; }
    int iconTintHue() const { return m_iconTintHue; }
    QString iconPack() const { return m_iconPack; }
    bool keyboardAutoCapitalization() const { return m_kb[0]; }
    bool keyboardAutoCorrection() const { return m_kb[1]; }
    bool keyboardPredictive() const { return m_kb[2]; }
    bool keyboardCapsLock() const { return m_kb[3]; }
    bool keyboardPeriodShortcut() const { return m_kb[4]; }
    bool keyboardSmartPunctuation() const { return m_kb[5]; }
    bool keyboardCharacterPreview() const { return m_kb[6]; }
    bool keyboardSlideToType() const { return m_kb[7]; }
    bool keyboardHaptics() const { return m_kb[8]; }
    QString notificationPreviewsMode() const { return m_previewsMode; }
    QString notificationLockDisplay() const { return m_lockDisplay; }
    QStringList lockAccessories() const { return m_lockAccessories; }

    // The text-size table (foundations spec 3.4): size and leading in pt of a text style ("largeTitle",
    // "title1", "title2", "title3", "headline", "body", "callout", "subheadline", "footnote",
    // "caption1", "caption2") at a step 0..11. Unknown styles answer like "body".
    Q_INVOKABLE static int textSizeFor(const QString &style, int step);
    Q_INVOKABLE static int leadingFor(const QString &style, int step);
    Q_INVOKABLE static QStringList textStyles();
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
    void largerTextChanged();
    void reduceTransparencyChanged();
    void blurQualityChanged();
    void perfOverlayChanged();
    void parallaxChanged();
    void appPrewarmChanged();
    void facePrewarmChanged();
    void renderLateChanged();
    void showTouchesChanged();
    void voiceOptionsChanged();
    void increaseContrastChanged();
    void accessibilityOptionsChanged();
    void accentChanged();
    void iconStyleChanged();
    void keyboardOptionsChanged();
    void lockOptionsChanged();
    void use24hOverrideChanged();
    void focusChanged();
    void homeOptionsChanged();
    void notificationPrefsChanged();
    void revisionChanged();

private:
    explicit LiveSettings(QObject *parent = nullptr);

    bool m_haptics = true;
    bool m_keyboardClicks = false;   // click sounds are opt-in
    bool m_lockSound = true;
    QString m_ringtone = QStringLiteral("pulse");
    int m_autoLock = 120;  // 2 min until Settings says otherwise
    int m_textSize = 3;
    bool m_bold = false;
    bool m_largerText = false;
    bool m_reduceTransparency = false;
    QString m_blurQuality = QStringLiteral("efficient");
    bool m_perfOverlay = false;
    bool m_parallax = true;
    bool m_appPrewarm = true;
    bool m_facePrewarm = true;
    bool m_renderLate = false;
    bool m_showTouches = false;
    bool m_voiceEnabled = false;
    bool m_voiceWakeWord = true;
    bool m_voicePressPower = true;
    QString m_voiceSpeak = QStringLiteral("silent");
    bool m_voiceWhenLocked = true;
    bool m_increaseContrast = false;
    bool m_buttonShapes = false;
    bool m_onOffLabels = false;
    bool m_dwc = false;
    QString m_accent = QStringLiteral("blue");
    QString m_iconStyle = QStringLiteral("default");
    int m_iconTintHue = 210;
    QString m_iconPack;
    bool m_kb[9] = {true, true, true, true, true, true, true, true, false};
    QString m_previewsMode = QStringLiteral("always");
    QString m_lockDisplay = QStringLiteral("stack");
    QStringList m_lockAccessories = {QStringLiteral("flashlight"), QStringLiteral("camera")};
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
