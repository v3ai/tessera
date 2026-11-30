// SPDX-License-Identifier: GPL-3.0-or-later
// STUB (services module): mock values only. Keep the property names; replace
// MEMBER with READ/WRITE backed by the real backend when Session.mock is false.
#pragma once

#include <QObject>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

// Torch LED (real backend: /sys/class/leds/*flash* or *torch*, via logind or a udev rule).
// Registered in Registry as "Flashlight".
class Flashlight : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString backend READ backend CONSTANT)
    Q_PROPERTY(bool available MEMBER m_available NOTIFY availableChanged)
    Q_PROPERTY(bool on MEMBER m_on NOTIFY onChanged)
    Q_PROPERTY(qreal intensity MEMBER m_intensity NOTIFY intensityChanged) // 0..1 if the LED supports it

public:
    static Flashlight *instance();
    static Flashlight *create(QQmlEngine *, QJSEngine *);
    // "mock" or the real backend in use (e.g. "upower").
    QString backend() const { return m_backend; }

Q_SIGNALS:
    void availableChanged();
    void onChanged();
    void intensityChanged();

private:
    explicit Flashlight(QObject *parent = nullptr);
    QString m_backend = QStringLiteral("mock");
    bool m_available;
    bool m_on;
    qreal m_intensity;
};
