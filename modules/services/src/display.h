// SPDX-License-Identifier: GPL-3.0-or-later
// STUB (services module): mock values only. Keep the property names; replace
// MEMBER with READ/WRITE backed by the real backend when Session.mock is false.
#pragma once

#include <QObject>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

// Backlight (real backend: logind SetBrightness on /sys/class/backlight/*), night shift.
// Registered in Registry as "Display".
class Display : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString backend READ backend CONSTANT)
    Q_PROPERTY(qreal brightness MEMBER m_brightness NOTIFY brightnessChanged) // 0..1
    Q_PROPERTY(bool autoBrightness MEMBER m_autoBrightness NOTIFY autoBrightnessChanged)
    Q_PROPERTY(bool nightShift MEMBER m_nightShift NOTIFY nightShiftChanged)
    Q_PROPERTY(bool available MEMBER m_available NOTIFY availableChanged) // a backlight device exists

public:
    static Display *instance();
    static Display *create(QQmlEngine *, QJSEngine *);
    // "mock" or the real backend in use (e.g. "upower").
    QString backend() const { return m_backend; }

Q_SIGNALS:
    void brightnessChanged();
    void autoBrightnessChanged();
    void nightShiftChanged();
    void availableChanged();

private:
    explicit Display(QObject *parent = nullptr);
    QString m_backend = QStringLiteral("mock");
    qreal m_brightness;
    bool m_autoBrightness;
    bool m_nightShift;
    bool m_available;
};
