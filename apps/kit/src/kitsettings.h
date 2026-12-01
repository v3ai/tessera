// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QFileSystemWatcher>
#include <QObject>
#include <QTimer>
#include <QtQml/qqmlregistration.h>

// What an app needs to know about the surrounding shell, without linking the
// compositor core. The shell persists its preferences to
// $XDG_CONFIG_HOME/tessera/shell.conf (INI); apps read `darkMode` and
// `reduceMotion` from there and follow changes live. The shared settings.json
// (written by the Settings app) supplies `display.textSize`, `accessibility.boldText`
// and `sound.haptics`, also followed live.
//
// Overrides, strongest first:
//   darkOverride property (tests, gallery toggle)   -1 follow / 0 light / 1 dark
//   TESSERA_KIT_DARK=0|1 environment
//   shell.conf (ignored in TESSERA_APP_SHOT mode unless TESSERA_KIT_FOLLOW_SHELL=1)
class KitSettings : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(bool dark READ dark NOTIFY darkChanged)
    Q_PROPERTY(int darkOverride READ darkOverride WRITE setDarkOverride NOTIFY darkChanged)
    Q_PROPERTY(bool reduceMotion READ reduceMotion NOTIFY reduceMotionChanged)
    // Tests / gallery: -1 follow shell.conf, 0 off, 1 on.
    Q_PROPERTY(int reduceMotionOverride READ reduceMotionOverride WRITE setReduceMotionOverride NOTIFY reduceMotionChanged)
    Q_PROPERTY(qreal textScale READ textScale NOTIFY textChanged)
    Q_PROPERTY(bool boldText READ boldText NOTIFY textChanged)
    Q_PROPERTY(bool hapticsEnabled READ hapticsEnabled NOTIFY hapticsEnabledChanged)
    Q_PROPERTY(bool mock READ mock CONSTANT)
    Q_PROPERTY(QString configFile READ configFile CONSTANT)

public:
    explicit KitSettings(QObject *parent = nullptr);

    bool dark() const;
    int darkOverride() const { return m_darkOverride; }
    void setDarkOverride(int v);
    bool reduceMotion() const { return m_reduceMotionOverride >= 0 ? m_reduceMotionOverride == 1 : m_reduceMotion; }
    int reduceMotionOverride() const { return m_reduceMotionOverride; }
    void setReduceMotionOverride(int v);
    qreal textScale() const;
    bool boldText() const { return m_bold; }
    bool hapticsEnabled() const { return m_haptics; }
    // sound.haptics as last read by any KitSettings of this process (true until one was created).
    static bool systemHaptics();
    bool mock() const { return m_mock; }
    QString configFile() const { return m_file; }

    // Re-read shell.conf now (the watcher calls this; tests may too).
    Q_INVOKABLE void reload();

Q_SIGNALS:
    void darkChanged();
    void reduceMotionChanged();
    void textChanged();
    void hapticsEnabledChanged();

private:
    void reloadJson();
    QString m_file;
    QString m_jsonFile;
    int m_textSize = 3;
    bool m_bold = false;
    bool m_haptics = true;
    bool m_fileDark = false;
    bool m_reduceMotion = false;
    bool m_mock = false;
    bool m_ignoreFile = false;
    int m_darkOverride = -1;
    int m_reduceMotionOverride = -1;
    int m_envDark = -1;
    QFileSystemWatcher m_watcher;
    QTimer m_debounce;
};
