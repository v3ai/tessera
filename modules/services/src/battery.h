// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

class PropWatcher;
class QQmlEngine;
class QJSEngine;

// Battery state (real backend: UPower org.freedesktop.UPower DisplayDevice).
// Registered in Registry as "Battery".
class Battery : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString backend READ backend NOTIFY backendChanged) // "mock", "upower", or "none" (no UPower)
    Q_PROPERTY(qreal level MEMBER m_level NOTIFY levelChanged) // 0..1
    Q_PROPERTY(bool charging MEMBER m_charging NOTIFY chargingChanged)
    Q_PROPERTY(bool pluggedIn MEMBER m_pluggedIn NOTIFY pluggedInChanged)
    Q_PROPERTY(int timeToEmpty MEMBER m_timeToEmpty NOTIFY timeToEmptyChanged) // seconds, 0 = unknown
    Q_PROPERTY(int timeToFull MEMBER m_timeToFull NOTIFY timeToFullChanged) // seconds, 0 = unknown
    Q_PROPERTY(bool present MEMBER m_present NOTIFY presentChanged)

public:
    static Battery *instance();
    static Battery *create(QQmlEngine *, QJSEngine *);
    // "mock", "upower" or "none".
    QString backend() const { return m_backend; }
    // (Re)connect to UPower on the bus selected by sysbus.h; mock values are dropped.
    void startReal();

Q_SIGNALS:
    void backendChanged();
    void levelChanged();
    void chargingChanged();
    void pluggedInChanged();
    void timeToEmptyChanged();
    void timeToFullChanged();
    void presentChanged();

private:
    explicit Battery(QObject *parent = nullptr);
    void apply(const QVariantMap &p);
    PropWatcher *m_watcher = nullptr;
    QString m_backend = QStringLiteral("mock");
    qreal m_level;
    bool m_charging;
    bool m_pluggedIn;
    int m_timeToEmpty;
    int m_timeToFull;
    bool m_present;
};
