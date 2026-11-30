// SPDX-License-Identifier: GPL-3.0-or-later
// STUB (services module): mock values only. Keep the property names; replace
// MEMBER with READ/WRITE backed by the real backend when Session.mock is false.
#pragma once

#include <QObject>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

// Accelerometer orientation (real backend: iio-sensor-proxy net.hadess.SensorProxy).
// Registered in Registry as "Rotation".
class Rotation : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString backend READ backend CONSTANT)
    Q_PROPERTY(bool available MEMBER m_available NOTIFY availableChanged)
    Q_PROPERTY(int orientation MEMBER m_orientation NOTIFY orientationChanged) // detected device orientation in degrees: 0, 90, 180, 270

public:
    static Rotation *instance();
    static Rotation *create(QQmlEngine *, QJSEngine *);
    // "mock" or the real backend in use (e.g. "upower").
    QString backend() const { return m_backend; }

Q_SIGNALS:
    void availableChanged();
    void orientationChanged();

private:
    explicit Rotation(QObject *parent = nullptr);
    QString m_backend = QStringLiteral("mock");
    bool m_available;
    int m_orientation;
};
