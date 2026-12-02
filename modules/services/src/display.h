// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QtQml/qqmlregistration.h>

#include "sysfsled.h"

class PropWatcher;
class QQmlEngine;
class QJSEngine;
class QFileSystemWatcher;
class QTimer;

// Backlight: logind SetBrightness on /sys/class/backlight/* (direct sysfs write
// as fallback), optional auto-brightness from iio-sensor-proxy's ambient light
// sensor (claimed only while auto-brightness is on and the panel is lit), night
// shift flag. `backend` is "mock", "sysfs" or "none".
// Registered in Registry as "Display".
class DisplayService : public QObject
{
    Q_OBJECT
    QML_NAMED_ELEMENT(Display)
    QML_SINGLETON
    Q_PROPERTY(QString backend READ backend NOTIFY backendChanged)
    Q_PROPERTY(qreal brightness READ brightness WRITE setBrightness NOTIFY brightnessChanged) // 0..1
    Q_PROPERTY(bool autoBrightness READ autoBrightness WRITE setAutoBrightness NOTIFY autoBrightnessChanged)
    Q_PROPERTY(bool nightShift MEMBER m_nightShift NOTIFY nightShiftChanged)
    Q_PROPERTY(bool available MEMBER m_available NOTIFY availableChanged) // a backlight device exists
    Q_PROPERTY(bool lightSensor READ lightSensor NOTIFY lightSensorChanged) // auto-brightness can work
    Q_PROPERTY(qreal ambientLux READ ambientLux NOTIFY ambientLuxChanged) // last sensor reading, 0 if none
    // Proximity (apps-comm S-4): while a call is live (dialing, active, held) the
    // proximity sensor is claimed; something near the sensor takes the panel dark.
    Q_PROPERTY(bool proximitySensor READ proximitySensor NOTIFY proximityChanged)   // a sensor exists
    Q_PROPERTY(bool proximityNear READ proximityNear NOTIFY proximityChanged)       // last reading
    Q_PROPERTY(bool blankedByProximity READ blankedByProximity NOTIFY blankedByProximityChanged)

public:
    static DisplayService *instance();
    static DisplayService *create(QQmlEngine *, QJSEngine *);
    QString backend() const { return m_backend; }
    qreal brightness() const { return m_brightness; }
    bool autoBrightness() const { return m_autoBrightness; }
    bool lightSensor() const { return m_lightSensor; }
    qreal ambientLux() const { return m_lux; }
    bool proximitySensor() const { return m_proxSensor; }
    bool proximityNear() const { return m_proxNear; }
    bool blankedByProximity() const { return m_proxBlanked; }
    // Mock / tests: a sensor reading (also marks a sensor as present). False on the real backend.
    Q_INVOKABLE bool simulateProximity(bool near);
    // Keep the proximity sensor claimed outside calls (FaceAuth while the lock screen is on, so a
    // phone in a pocket does not start the camera). Readings never blank the panel outside calls.
    void holdProximity(bool hold);
    bool proximityHeld() const { return m_proxHeld; }
    void setBrightness(qreal b);
    void setAutoBrightness(bool a);

    // Power asks Display to take the panel dark (and bring it back) instead of
    // writing the backlight itself: Display is the only backlight writer.
    // While the screen is off (ShellState.screenOn) or blanked Display neither
    // polls, glides nor writes; on wake it re-applies its own target and
    // re-evaluates the light sensor.
    void setPanelBlanked(bool blanked);
    bool active() const;

    // (Re)select the real backend (sysfs + sensor proxy); mock values are dropped.
    void startReal();

    // Ambient light (lux) -> target brightness 0..1 (logarithmic, like the eye).
    static qreal brightnessForLux(qreal lux);

Q_SIGNALS:
    void backendChanged();
    void brightnessChanged();
    void autoBrightnessChanged();
    void nightShiftChanged();
    void availableChanged();
    void lightSensorChanged();
    void ambientLuxChanged();
    void proximityChanged();
    void blankedByProximityChanged();

private:
    explicit DisplayService(QObject *parent = nullptr);
    void apply(qreal b, bool fromUser);
    void sensorChanged();
    void updateClaim();
    void updateProximity();
    void applyDark(bool wasDark);
    bool callLive() const;
    void glide();
    void rereadBrightness();
    void activeChanged();
    QString m_backend = QStringLiteral("mock");
    qreal m_brightness;
    bool m_autoBrightness;
    bool m_nightShift;
    bool m_available;
    bool m_lightSensor = false;
    qreal m_lux = 0;
    qreal m_target = 0;
    qreal m_sensorTarget = -1; // last target the light sensor produced
    bool m_manual = false; // user override active while auto-brightness is on
    qreal m_manualLux = 0;
    QFileSystemWatcher *m_watcher = nullptr;
    QTimer *m_pollTimer = nullptr;
    bool m_claimed = false;
    bool m_blanked = false; // Power asked for a dark panel
    bool m_proxSensor = false;
    bool m_proxNear = false;
    bool m_proxClaimed = false;
    bool m_proxHeld = false;
    bool m_proxBlanked = false;
    bool m_wasActive = true;
    SysfsLed::Device m_dev;
    PropWatcher *m_sensor = nullptr;
    QTimer *m_writeTimer = nullptr;
    QTimer *m_glideTimer = nullptr;
};
