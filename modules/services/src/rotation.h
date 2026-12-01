// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QtQml/qqmlregistration.h>

class PropWatcher;
class QQmlEngine;
class QJSEngine;

// Accelerometer orientation (real backend: iio-sensor-proxy net.hadess.SensorProxy).
// `orientation` is the clockwise rotation the UI needs to stay upright: 0 normal,
// 90 device turned counter-clockwise ("right-up"), 180 upside down, 270 device
// turned clockwise ("left-up"). Unless ShellState.rotationLocked, the real
// backend also writes ShellState.orientation; while locked or while the screen is
// off the accelerometer is released (no sensor wakeups) and claimed again after.
// `backend` is "mock", "sensorproxy" or "none".
// Registered in Registry as "Rotation".
class Rotation : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString backend READ backend NOTIFY backendChanged)
    Q_PROPERTY(bool available MEMBER m_available NOTIFY availableChanged)
    Q_PROPERTY(int orientation MEMBER m_orientation NOTIFY orientationChanged) // detected device orientation in degrees: 0, 90, 180, 270

public:
    static Rotation *instance();
    static Rotation *create(QQmlEngine *, QJSEngine *);
    QString backend() const { return m_backend; }
    // (Re)select the real backend; mock values are dropped.
    void startReal();
    // iio-sensor-proxy orientation name -> degrees; -1 for "undefined" and unknown names.
    static int degreesFor(const QString &sensorOrientation);

Q_SIGNALS:
    void backendChanged();
    void availableChanged();
    void orientationChanged();

private:
    explicit Rotation(QObject *parent = nullptr);
    void sync();
    QString m_backend = QStringLiteral("mock");
    bool m_available;
    int m_orientation;
    PropWatcher *m_sensor = nullptr;
    bool m_claimed = false;
};
