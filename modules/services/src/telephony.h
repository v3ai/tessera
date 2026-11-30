// SPDX-License-Identifier: GPL-3.0-or-later
// STUB (services module): mock values only. Keep the property names; replace
// MEMBER with READ/WRITE backed by the real backend when Session.mock is false.
#pragma once

#include <QObject>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

// Modem / SIM / calls / SMS counters (real backend: ModemManagerQt).
// Registered in Registry as "Telephony".
class Telephony : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString backend READ backend CONSTANT)
    Q_PROPERTY(bool available MEMBER m_available NOTIFY availableChanged) // a modem is present
    Q_PROPERTY(bool simPresent MEMBER m_simPresent NOTIFY simPresentChanged)
    Q_PROPERTY(bool simLocked MEMBER m_simLocked NOTIFY simLockedChanged) // SIM PIN required
    Q_PROPERTY(QString operatorName MEMBER m_operatorName NOTIFY operatorNameChanged)
    Q_PROPERTY(qreal signalStrength MEMBER m_signalStrength NOTIFY signalStrengthChanged) // 0..1
    Q_PROPERTY(QString technology MEMBER m_technology NOTIFY technologyChanged)
    Q_PROPERTY(bool roaming MEMBER m_roaming NOTIFY roamingChanged)
    Q_PROPERTY(QString callState MEMBER m_callState NOTIFY callStateChanged) // "idle" | "ringing" | "dialing" | "active"
    Q_PROPERTY(int unreadMessages MEMBER m_unreadMessages NOTIFY unreadMessagesChanged)

public:
    static Telephony *instance();
    static Telephony *create(QQmlEngine *, QJSEngine *);
    // "mock" or the real backend in use (e.g. "upower").
    QString backend() const { return m_backend; }

Q_SIGNALS:
    void availableChanged();
    void simPresentChanged();
    void simLockedChanged();
    void operatorNameChanged();
    void signalStrengthChanged();
    void technologyChanged();
    void roamingChanged();
    void callStateChanged();
    void unreadMessagesChanged();

private:
    explicit Telephony(QObject *parent = nullptr);
    QString m_backend = QStringLiteral("mock");
    bool m_available;
    bool m_simPresent;
    bool m_simLocked;
    QString m_operatorName;
    qreal m_signalStrength;
    QString m_technology;
    bool m_roaming;
    QString m_callState;
    int m_unreadMessages;
};
