// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QElapsedTimer>
#include <QObject>
#include <QTimer>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

// Physical buttons (power, volume) and dev shortcuts. Installed as an
// application-wide event filter by main.cpp / tessera-shot; these keys are
// swallowed and never reach apps. Consumers: power (power key), osd + services
// (volume), lockscreen (wake), appswitcher (home key in dev mode).
//
// Dev mapping (nested on a desktop, or TESSERA_DEV_KEYS=1):
//   F1 = power   F2 = volume down   F3 = volume up   F4 / Super = home
class HardwareKeys : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool powerHeld READ powerHeld NOTIFY powerHeldChanged)
    Q_PROPERTY(int longPressMs READ longPressMs WRITE setLongPressMs NOTIFY longPressMsChanged)
    Q_PROPERTY(bool devKeys READ devKeys WRITE setDevKeys NOTIFY devKeysChanged)

public:
    static HardwareKeys *instance();
    static HardwareKeys *create(QQmlEngine *, QJSEngine *);

    // Start filtering key events of the whole application (idempotent).
    void install();

    bool powerHeld() const { return m_powerHeld; }
    int longPressMs() const { return m_longPressMs; }
    void setLongPressMs(int ms);
    bool devKeys() const { return m_devKeys; }
    void setDevKeys(bool on);

    // key: "power" | "volumeUp" | "volumeDown" | "home"
    Q_INVOKABLE void simulate(const QString &key, bool pressed);
    // press + release (power: short press)
    Q_INVOKABLE void click(const QString &key);

Q_SIGNALS:
    void powerHeldChanged();
    void longPressMsChanged();
    void devKeysChanged();

    void powerPressed();
    void powerReleased();
    void powerShortPress();   // released before longPressMs
    void powerLongPress();    // held for longPressMs (fires while still held)
    // Power and volume up held together for longPressMs (the power menu). While they are down
    // neither powerLongPress nor powerShortPress nor volumeUp fires for them.
    void powerVolumeUpLongPress();
    void volumeUp();          // on press and on auto-repeat
    void volumeDown();
    void homePressed();       // dev mapping / hardware home key
    void keyEvent(const QString &key, bool pressed);

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;

private:
    explicit HardwareKeys(QObject *parent = nullptr);
    QString keyName(int qtKey) const;
    void handle(const QString &key, bool pressed, bool autoRepeat);

    bool m_installed = false;
    bool m_powerHeld = false;
    bool m_longFired = false;
    bool m_volUpHeld = false;
    bool m_comboActive = false; // power + volume up are both down (or were, this power press)
    QTimer m_comboTimer;
    bool m_devKeys = false;
    int m_longPressMs = 600;
    QTimer m_longTimer;
};
