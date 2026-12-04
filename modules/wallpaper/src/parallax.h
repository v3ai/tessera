// SPDX-License-Identifier: GPL-3.0-or-later
// Device-tilt parallax for the wallpaper. Reads the accelerometer (Qt Sensors,
// iio-sensor-proxy on the phone) only while `enabled`; where no sensor exists
// `available` stays false and x/y stay 0. Output is a smoothed tilt in -1..1
// relative to a slowly adapting rest pose, so holding the phone at a reading
// angle settles back to centre like a real depth effect.
#pragma once

#include <QObject>
#include <QtQml/qqmlregistration.h>

class QAccelerometer;
class QQmlEngine;
class QJSEngine;

class Parallax : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool available READ available NOTIFY availableChanged)
    Q_PROPERTY(bool enabled READ enabled NOTIFY enabledChanged)
    Q_PROPERTY(qreal x READ x NOTIFY changed)
    Q_PROPERTY(qreal y READ y NOTIFY changed)
    Q_PROPERTY(bool idle READ idle NOTIFY idleChanged)

public:
    static Parallax *instance();
    static Parallax *create(QQmlEngine *, QJSEngine *);

    bool available() const { return m_available; }
    bool enabled() const { return m_enabled; }
    // Wallpapers that want tilt call retain() while visible and release()
    // after; the sensor runs only while at least one holds it.
    Q_INVOKABLE void retain();
    Q_INVOKABLE void release();
    qreal x() const { return m_x; }
    qreal y() const { return m_y; }
    // True while the sensor runs at the slow idle rate (nothing but tremor for a while).
    bool idle() const { return m_idle; }

    // Feed one accelerometer sample (m/s^2, device axes) taken dtMs after the
    // previous one. The sensor path and tests both go through this.
    Q_INVOKABLE void feed(qreal ax, qreal ay, qreal dtMs);
    // Test/screenshot hook: pretend a sensor exists / is gone, centre the output.
    Q_INVOKABLE void simulate(bool available);
    Q_INVOKABLE void recenter();

Q_SIGNALS:
    void availableChanged();
    void enabledChanged();
    void changed();
    void idleChanged();

private:
    explicit Parallax(QObject *parent = nullptr);
    void startSensor();
    void stopSensor();
    void updateRate();
    void setAvailable(bool on);
    void setEnabled(bool on);

    QAccelerometer *m_sensor = nullptr;
    qint64 m_lastUs = 0;
    qreal m_nowMs = 0, m_lastMoveMs = 0, m_settledMs = 0;
    bool m_idle = false, m_tracking = false;
    bool m_available = false;
    bool m_simulated = false;
    int m_users = 0;
    bool m_enabled = false;
    bool m_haveBase = false;
    qreal m_baseX = 0, m_baseY = 0;
    qreal m_x = 0, m_y = 0;     // published (changes in steps of at least kPublishStep)
    qreal m_sx = 0, m_sy = 0;   // smoothed tilt, continuous
    qreal m_sincePublishMs = 0; // time since the last published change
};
