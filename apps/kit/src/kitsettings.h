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
// display options and `sound.haptics`, also followed live.
//
// Overrides, strongest first:
//   darkOverride property (tests, gallery toggle)   -1 follow / 0 light / 1 dark
//   setOverride(key, value) (tests, gallery)        keys as in settings.json ("display.textSize",
//                                                   "accessibility.boldText", ...) or "reduceMotion"
//   TESSERA_KIT_DARK=0|1 environment
//   TESSERA_KIT_SETTINGS='{"display":{"textSize":6}}' environment (same shape as settings.json;
//                                                   screenshots at other text sizes)
//   shell.conf / settings.json (ignored in TESSERA_APP_SHOT mode unless TESSERA_KIT_FOLLOW_SHELL=1)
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
    // Tests on slow hosts (QEMU in the pmOS package check): TESSERA_TEST_TIMEOUT_SCALE, at least 1.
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
    Q_PROPERTY(bool increaseContrast READ increaseContrast NOTIFY accessibilityChanged)
    Q_PROPERTY(bool buttonShapes READ buttonShapes NOTIFY accessibilityChanged)
    Q_PROPERTY(bool onOffLabels READ onOffLabels NOTIFY accessibilityChanged)
    Q_PROPERTY(bool differentiateWithoutColor READ differentiateWithoutColor NOTIFY accessibilityChanged)
    // Settings > Display > Accent (appearance.accent): blue, purple, pink, red, orange, yellow, green, gray.
    Q_PROPERTY(QString accent READ accent NOTIFY accentChanged)
    Q_PROPERTY(bool hapticsEnabled READ hapticsEnabled NOTIFY hapticsEnabledChanged)
    Q_PROPERTY(bool mock READ mock CONSTANT)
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
    bool increaseContrast() const { return m_increaseContrast; }
    bool buttonShapes() const { return m_buttonShapes; }
    bool onOffLabels() const { return m_onOffLabels; }
    bool differentiateWithoutColor() const { return m_dwc; }
    QString accent() const { return m_accent; }
    bool hapticsEnabled() const { return m_haptics; }
    // sound.haptics as last read by any KitSettings of this process (true until one was created).
    static bool systemHaptics();
    // instantAnimations of any KitSettings of this process (KitSpring reads it without an engine).
    static bool systemInstantAnimations();
    bool mock() const { return m_mock; }
    QString configFile() const { return m_file; }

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

Q_SIGNALS:
    void darkChanged();
    void reduceMotionChanged();
    void instantAnimationsChanged();
    void textChanged();
    void accessibilityChanged();
    void hapticsEnabledChanged();
    void accentChanged();

private:
    void reloadJson();
    void apply();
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
    bool m_increaseContrast = false;
    bool m_buttonShapes = false;
    bool m_onOffLabels = false;
    bool m_dwc = false;
    QString m_accent = QStringLiteral("blue");
    bool m_haptics = true;
    bool m_fileDark = false;
    bool m_reduceMotion = false;
    bool m_instant = false;
    bool m_mock = false;
    bool m_ignoreFile = false;
    int m_darkOverride = -1;
    int m_envDark = -1;
    QFileSystemWatcher m_watcher;
    QTimer m_debounce;
};
