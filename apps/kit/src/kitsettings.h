// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QFileSystemWatcher>
#include <QObject>
#include <QTimer>
#include <QtQml/qqmlregistration.h>

// What an app needs to know about the surrounding shell, without linking the
// compositor core. The shell persists its preferences to
// $XDG_CONFIG_HOME/tessera/shell.conf (INI); apps read `darkMode` and
// `reduceMotion` from there and follow changes live.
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
    Q_PROPERTY(bool mock READ mock CONSTANT)
    Q_PROPERTY(QString configFile READ configFile CONSTANT)

public:
    explicit KitSettings(QObject *parent = nullptr);

    bool dark() const;
    int darkOverride() const { return m_darkOverride; }
    void setDarkOverride(int v);
    bool reduceMotion() const { return m_reduceMotion; }
    bool mock() const { return m_mock; }
    QString configFile() const { return m_file; }

    // Re-read shell.conf now (the watcher calls this; tests may too).
    Q_INVOKABLE void reload();

Q_SIGNALS:
    void darkChanged();
    void reduceMotionChanged();

private:
    QString m_file;
    bool m_fileDark = false;
    bool m_reduceMotion = false;
    bool m_mock = false;
    bool m_ignoreFile = false;
    int m_darkOverride = -1;
    int m_envDark = -1;
    QFileSystemWatcher m_watcher;
    QTimer m_debounce;
};
