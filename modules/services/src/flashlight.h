// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QtQml/qqmlregistration.h>

#include "sysfsled.h"

class QQmlEngine;
class QJSEngine;

// Torch LED: /sys/class/leds/*flash* or *torch* (written through logind
// SetBrightness, direct write as fallback). `backend` is "mock", "sysfs" or
// "none"; `available` is false without such a LED. Switched off on exit.
// Registered in Registry as "Flashlight".
class Flashlight : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString backend READ backend NOTIFY backendChanged)
    Q_PROPERTY(bool available MEMBER m_available NOTIFY availableChanged)
    Q_PROPERTY(bool on READ on WRITE setOn NOTIFY onChanged)
    Q_PROPERTY(qreal intensity READ intensity WRITE setIntensity NOTIFY intensityChanged) // 0..1 if the LED supports it
    Q_PROPERTY(int levels READ levels NOTIFY availableChanged) // distinct brightness steps (1 = on/off only)

public:
    static Flashlight *instance();
    static Flashlight *create(QQmlEngine *, QJSEngine *);
    QString backend() const { return m_backend; }
    bool on() const { return m_on; }
    qreal intensity() const { return m_intensity; }
    int levels() const { return m_available ? qMax(1, m_dev.max) : 1; }
    void setOn(bool on);
    void setIntensity(qreal i);

    // (Re)select the real backend (sysfs LED); mock values are dropped.
    void startReal();

Q_SIGNALS:
    void backendChanged();
    void availableChanged();
    void onChanged();
    void intensityChanged();

private:
    explicit Flashlight(QObject *parent = nullptr);
    void write();
    QString m_backend = QStringLiteral("mock");
    bool m_available;
    bool m_on;
    qreal m_intensity;
    SysfsLed::Device m_dev;
};
