// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QFileSystemWatcher>
#include <QObject>
#include <QTimer>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

// What an app needs to know about the surrounding shell, without linking the
// compositor core. The shell persists its preferences to
// $XDG_CONFIG_HOME/tessera/shell.conf (INI); apps read `darkMode` and
// `reduceMotion` from there and follow changes live. The shared settings.json
// (written by the Settings app) supplies `display.textSize`, the `accessibility.*`
// display options, `sound.haptics` and `keyboard.haptics`, also followed live.
//
// Overrides, strongest first:
//   darkOverride property (tests, gallery toggle)   -1 follow / 0 light / 1 dark
//   setOverride(key, value) (tests, gallery)        keys as in settings.json ("display.textSize",
//                                                   "accessibility.boldText", ...) or "reduceMotion"
//   TESSERA_KIT_DARK=0|1 environment
//   TESSERA_KIT_SETTINGS='{"display":{"textSize":6}}' environment (same shape as settings.json;
//                                                   screenshots at other text sizes)
//   shell.conf / settings.json (ignored in TESSERA_APP_SHOT mode unless TESSERA_KIT_FOLLOW_SHELL=1)
//
// Safe area (edge to edge, foundations spec 2.3): the shell configures Kit apps full screen and
// tells them which part the status bar and the home indicator cover, in the window's own units:
//   TESSERA_SAFE_AREA="top,right,bottom,left"   environment of an app the shell started
//   org.tessera.Shell1.SafeAreaChanged(s)       live updates (keyboard up: bottom 0), session bus
//   org.tessera.Shell1.SafeArea(s appId) -> s   asked once by an app started without the variable
//   setOverride("safeArea", "44,0,34,0")        tests, screenshots
// Without any of them the app runs in a plain window (desktop, the app area of older shells):
// top 0, bottom 34 (the home indicator still floats over the window bottom). AppWindow hands
// `safeArea` to the KitSafeArea attached property every Kit component reads.
// Status bar style: reportStatusBarStyle("dark" | "light") tells the shell which content colour
// stays legible over the app's top (AppWindow does this from its `statusBarStyle`); only sent while
// the app runs edge to edge under the shell (org.tessera.Shell1.SetStatusBarStyle).
class KitSettings : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(bool dark READ dark NOTIFY darkChanged)
    Q_PROPERTY(int darkOverride READ darkOverride WRITE setDarkOverride NOTIFY darkChanged)
    Q_PROPERTY(bool reduceMotion READ reduceMotion NOTIFY reduceMotionChanged)
    // Test switch: springs jump to their target and durations are 0. Separate from reduceMotion,
    // which is an accessibility preference with its own (cross-fade) behaviour.
    // Env TESSERA_INSTANT_ANIMATIONS=1.
    Q_PROPERTY(bool instantAnimations READ instantAnimations WRITE setInstantAnimations NOTIFY instantAnimationsChanged)
    // Tests on slow hosts (QEMU in a package build's check): TESSERA_TEST_TIMEOUT_SCALE, at least 1.
    // Multiply test timeouts by it; like Session.timeoutScale in the shell.
    Q_PROPERTY(int timeoutScale READ timeoutScale CONSTANT)
    // Tests / gallery: -1 follow shell.conf, 0 off, 1 on (the "reduceMotion" entry of setOverride()).
    Q_PROPERTY(int reduceMotionOverride READ reduceMotionOverride WRITE setReduceMotionOverride NOTIFY reduceMotionChanged)
    // Text size step 0..11 (0 = xSmall, 3 = Large default, 6 = xxxLarge, 7..11 = AX1..AX5).
    // Steps above 6 need accessibility.largerText; without it a stored 7..11 counts as 6.
    Q_PROPERTY(int textStep READ textStep NOTIFY textChanged)
    Q_PROPERTY(bool largerText READ largerText NOTIFY textChanged)
    // Legacy: Body size at the current step / 17 (one number for callers that scale by hand).
    Q_PROPERTY(qreal textScale READ textScale NOTIFY textChanged)
    Q_PROPERTY(bool boldText READ boldText NOTIFY textChanged)
    Q_PROPERTY(bool reduceTransparency READ reduceTransparency NOTIFY accessibilityChanged)
    // display.blurQuality: "efficient" (default) or "full"; anything else counts as efficient.
    Q_PROPERTY(QString blurQuality READ blurQuality NOTIFY blurQualityChanged)
    Q_PROPERTY(bool increaseContrast READ increaseContrast NOTIFY accessibilityChanged)
    Q_PROPERTY(bool buttonShapes READ buttonShapes NOTIFY accessibilityChanged)
    Q_PROPERTY(bool onOffLabels READ onOffLabels NOTIFY accessibilityChanged)
    Q_PROPERTY(bool differentiateWithoutColor READ differentiateWithoutColor NOTIFY accessibilityChanged)
    // Settings > Display > Accent (appearance.accent): blue, purple, pink, red, orange, yellow, green, gray.
    Q_PROPERTY(QString accent READ accent NOTIFY accentChanged)
    Q_PROPERTY(bool hapticsEnabled READ hapticsEnabled NOTIFY hapticsEnabledChanged)
    // Settings > Keyboard > Keyboard Haptics (`keyboard.haptics`, default off): key ticks of keypads.
    Q_PROPERTY(bool keyboardHaptics READ keyboardHaptics NOTIFY hapticsEnabledChanged)
    Q_PROPERTY(bool mock READ mock CONSTANT)
    // The app's first frame is on screen (and 100 ms have passed). The moment to build what the
    // first screen does not show: other tabs, content below the fold, neighbouring pages.
    //   Loader { active: visible || KitSettings.startupDone }
    //   Timer { running: KitSettings.startupDone && ...; ... }      // to stagger several
    // Counted from the first frame the first Qt Quick window of the process swaps, not from
    // the creation of the UI: on a slow device the two are far apart, and work started by a
    // plain timer would land before the first frame. Also true 3 s after the window was first
    // exposed if no frame came (a window that never renders must not keep content unbuilt).
    Q_PROPERTY(bool startupDone READ startupDone NOTIFY startupDoneChanged)
    // {top, right, bottom, left} in window units (see above).
    Q_PROPERTY(QVariantMap safeArea READ safeArea NOTIFY safeAreaChanged)
    // The insets come from the shell (or an override): the window covers the whole screen.
    Q_PROPERTY(bool edgeToEdge READ edgeToEdge NOTIFY safeAreaChanged)
    // Last style handed to reportStatusBarStyle() ("dark" | "light" | "").
    Q_PROPERTY(QString statusBarStyle READ statusBarStyle NOTIFY statusBarStyleChanged)
    // Style reports that went out to the shell (tests).
    Q_PROPERTY(int statusBarReports READ statusBarReports NOTIFY statusBarStyleChanged)
    Q_PROPERTY(QString configFile READ configFile CONSTANT)

public:
    explicit KitSettings(QObject *parent = nullptr);

    bool dark() const;
    int darkOverride() const { return m_darkOverride; }
    void setDarkOverride(int v);
    bool reduceMotion() const { return m_reduceMotion; }
    int reduceMotionOverride() const;
    void setReduceMotionOverride(int v);
    bool instantAnimations() const { return m_instant; }
    static int timeoutScale() { return qMax(1, qEnvironmentVariableIntValue("TESSERA_TEST_TIMEOUT_SCALE")); }
    void setInstantAnimations(bool on);
    int textStep() const { return m_textStep; }
    bool largerText() const { return m_largerText; }
    qreal textScale() const;
    bool boldText() const { return m_bold; }
    bool reduceTransparency() const { return m_reduceTransparency; }
    QString blurQuality() const { return m_blurQuality; }
    bool increaseContrast() const { return m_increaseContrast; }
    bool buttonShapes() const { return m_buttonShapes; }
    bool onOffLabels() const { return m_onOffLabels; }
    bool differentiateWithoutColor() const { return m_dwc; }
    QString accent() const { return m_accent; }
    bool hapticsEnabled() const { return m_haptics; }
    bool keyboardHaptics() const { return m_keyboardHaptics; }
    // sound.haptics as last read by any KitSettings of this process (true until one was created).
    static bool systemHaptics();
    // instantAnimations of any KitSettings of this process (KitSpring reads it without an engine).
    static bool systemInstantAnimations();
    bool mock() const { return m_mock; }
    bool startupDone() const { return m_startupDone; }
    // Tests: start over (false until the next frame of a window), to check what a first
    // frame builds in a process that has drawn many.
    Q_INVOKABLE void restartStartup();
    bool eventFilter(QObject *watched, QEvent *event) override;
    QString configFile() const { return m_file; }
    QVariantMap safeArea() const;
    bool edgeToEdge() const { return m_edgeToEdge; }
    QString statusBarStyle() const { return m_barStyle; }
    int statusBarReports() const { return m_barReports; }

    // Status bar content colour over the app's top: "dark", "light", "" (follow the appearance).
    Q_INVOKABLE void reportStatusBarStyle(const QString &style);
    // "top,right,bottom,left" -> four values; false when malformed (not four non-negative numbers).
    static bool parseInsets(const QString &text, qreal out[4]);

    // The text-size table (foundations spec 3.4): size / leading in pt of a text style at a step.
    // style: largeTitle, title1, title2, title3, headline, body, callout, subheadline, footnote,
    // caption1, caption2. step < 0 = the current step. Unknown styles answer as body.
    Q_INVOKABLE int styleSize(const QString &style, int step = -1) const;
    Q_INVOKABLE int styleLeading(const QString &style, int step = -1) const;
    static int tableSize(const QString &style, int step);
    static int tableLeading(const QString &style, int step);

    // Test / gallery overrides of settings.json keys ("display.textSize", "accessibility.boldText",
    // "accessibility.largerText", "accessibility.reduceTransparency", "accessibility.increaseContrast",
    // "accessibility.buttonShapes", "accessibility.onOffLabels",
    // "accessibility.differentiateWithoutColor", "sound.haptics", "appearance.accent") and "reduceMotion".
    // An undefined / null value removes the override.
    Q_INVOKABLE void setOverride(const QString &key, const QVariant &value);
    Q_INVOKABLE void clearOverrides();

    // Re-read shell.conf now (the watcher calls this; tests may too).
    Q_INVOKABLE void reload();

public Q_SLOTS:
    // Live insets from the shell (the D-Bus signal; public for tests). Ignored unless the app runs
    // edge to edge (it was started with TESSERA_SAFE_AREA or the shell answered SafeArea()).
    void applyShellSafeArea(const QString &insets);

Q_SIGNALS:
    void darkChanged();
    void reduceMotionChanged();
    void instantAnimationsChanged();
    void textChanged();
    void accessibilityChanged();
    void blurQualityChanged();
    void hapticsEnabledChanged();
    void accentChanged();
    void safeAreaChanged();
    void statusBarStyleChanged();
    void startupDoneChanged();

private:
    void reloadJson();
    void apply();
    void applySafeArea();
    void linkShell();
    QVariant value(const QString &key, const QVariant &fallback) const;

    QString m_file;
    QString m_jsonFile;
    QVariantMap m_fileValues;   // flattened settings.json + shell.conf reduceMotion
    QVariantMap m_envValues;    // TESSERA_KIT_SETTINGS
    QVariantMap m_overrides;    // setOverride()
    int m_textStep = 3;
    bool m_largerText = false;
    bool m_bold = false;
    bool m_reduceTransparency = false;
    QString m_blurQuality = QStringLiteral("efficient");
    bool m_increaseContrast = false;
    bool m_buttonShapes = false;
    bool m_onOffLabels = false;
    bool m_dwc = false;
    QString m_accent = QStringLiteral("blue");
    bool m_haptics = true;
    bool m_keyboardHaptics = false;
    bool m_fileDark = false;
    bool m_reduceMotion = false;
    bool m_instant = false;
    bool m_mock = false;
    bool m_ignoreFile = false;
    int m_darkOverride = -1;
    int m_envDark = -1;
    QString m_shellInsets;      // from TESSERA_SAFE_AREA / the shell ("" = not edge to edge)
    qreal m_safe[4] = {0, 0, 34, 0};
    bool m_edgeToEdge = false;
    bool m_shellLinked = false; // talks to the shell over D-Bus
    QString m_barStyle;
    int m_barReports = 0;
    bool m_startupDone = false;
    bool m_startupWatched = false;
    int m_startupGeneration = 0;
    void finishStartup();
    void watchStartup(class QQuickWindow *window);
    QFileSystemWatcher m_watcher;
    QTimer m_debounce;
};
