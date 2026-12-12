// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QList>
#include <QObject>
#include <QString>
#include <QtQml/qqmlregistration.h>

#include <memory>

namespace settingsapp {

// One of the modem's SIM slots (ModemManager SimSlots).
struct SimSlot {
    enum Type { Unknown, Physical, Esim };   // MMSimType
    bool present = false;                    // a card answers
    Type type = Unknown;
    QString iccid;
};

struct ModemInfo {
    bool present = false;
    bool simPresent = false;
    bool simLocked = false;        // waiting for the SIM PIN
    bool pinLockEnabled = false;   // "require PIN" facility lock
    int signal = 0;                // 0..100
    QString operatorName;
    QString imei;
    QString number;                // own number when the SIM reports it
    int pinAttemptsLeft = -1;      // SIM PIN retries left; -1 when the modem does not say
    bool simBlocked = false;       // SIM PUK required: the SIM needs the carrier's PUK code
    int pukAttemptsLeft = -1;
    QList<SimSlot> simSlots;       // empty when the modem has one fixed slot
    int primarySlot = 0;           // the slot in use, 1-based; 0 = not known
};

// User-facing text for a ModemManager error name (the D-Bus error name of a failed Sim call):
//   ...IncorrectPassword -> "Incorrect PIN"; ...SimPuk -> "SIM blocked"; ...Busy/Retry -> "Try again";
//   NotAuthorized and anything else -> "Could not change the SIM".
QString simErrorText(const QString &dbusErrorName);

class ModemBackend : public QObject
{
    Q_OBJECT
public:
    using QObject::QObject;
    virtual ModemInfo info() const = 0;
    // "Mobile Data": the cellular connection (autoconnect of the Gsm connections), never the modem radio.
    virtual bool dataEnabled() const = 0;
    virtual void setDataEnabled(bool on) = 0;
    // The WWAN radio / modem power. Mobile Data must never change this (it carries calls and SMS).
    virtual bool radioEnabled() const { return true; }
    // Airplane Mode only: modem power low (radio off) / on (ModemManager SetPowerState).
    virtual void setRadioEnabled(bool) {}
    // Turn the "require PIN" lock on or off (needs the current PIN).
    virtual void setPinLock(const QString &pin, bool enabled) = 0;
    virtual void changePin(const QString &oldPin, const QString &newPin) = 0;
    virtual void unlock(const QString &pin) = 0;
    // Run the SIM in this slot (1-based). The modem restarts with it; the other slot goes off.
    virtual void setPrimarySlot(int) {}
Q_SIGNALS:
    void changed();
    // op: "lock", "change", "unlock"
    void operationFinished(const QString &op, bool ok, const QString &error);
};

std::unique_ptr<ModemBackend> makeMockModemBackend();
std::unique_ptr<ModemBackend> makeModemManagerBackend();

} // namespace settingsapp

class MobileService : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool available READ available NOTIFY changed)
    Q_PROPERTY(bool simPresent READ simPresent NOTIFY changed)
    Q_PROPERTY(bool simLocked READ simLocked NOTIFY changed)
    Q_PROPERTY(bool pinLockEnabled READ pinLockEnabled NOTIFY changed)
    Q_PROPERTY(bool dataEnabled READ dataEnabled WRITE setDataEnabled NOTIFY changed)
    Q_PROPERTY(int signal READ signal NOTIFY changed)
    Q_PROPERTY(QString operatorName READ operatorName NOTIFY changed)
    Q_PROPERTY(QString imei READ imei NOTIFY changed)
    Q_PROPERTY(QString number READ number NOTIFY changed)
    Q_PROPERTY(int pinAttemptsLeft READ pinAttemptsLeft NOTIFY changed)
    Q_PROPERTY(bool simBlocked READ simBlocked NOTIFY changed)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(bool radioEnabled READ radioEnabled NOTIFY changed)

public:
    explicit MobileService(QObject *parent = nullptr);
    explicit MobileService(std::unique_ptr<settingsapp::ModemBackend> backend, QObject *parent = nullptr);

    bool available() const { return m_b->info().present; }
    bool simPresent() const { return m_b->info().simPresent; }
    bool simLocked() const { return m_b->info().simLocked; }
    bool pinLockEnabled() const { return m_b->info().pinLockEnabled; }
    bool dataEnabled() const { return m_b->dataEnabled(); }
    void setDataEnabled(bool on) { m_b->setDataEnabled(on); }
    int signal() const { return m_b->info().signal; }
    QString operatorName() const { return m_b->info().operatorName; }
    QString imei() const { return m_b->info().imei; }
    settingsapp::ModemInfo modemInfo() const { return m_b->info(); }
    void useSlot(int slot) { m_b->setPrimarySlot(slot); }
    QString number() const { return m_b->info().number; }
    int pinAttemptsLeft() const { return m_b->info().pinAttemptsLeft; }

    bool simBlocked() const { return m_b->info().simBlocked; }
    bool busy() const { return m_busy; }
    bool radioEnabled() const { return m_b->radioEnabled(); }
    Q_INVOKABLE void setRadioEnabled(bool on) { m_b->setRadioEnabled(on); }

    // One SIM operation at a time: a call while one is in flight is ignored (a repeated wrong PIN
    // would use up attempts).
    Q_INVOKABLE void setPinLock(const QString &pin, bool enabled);
    Q_INVOKABLE void changePin(const QString &oldPin, const QString &newPin);
    Q_INVOKABLE void unlock(const QString &pin);

Q_SIGNALS:
    void changed();
    void operationFinished(const QString &op, bool ok, const QString &error);
    void busyChanged();

private:
    void init();
    bool begin();
    bool m_busy = false;
    std::unique_ptr<settingsapp::ModemBackend> m_b;
};
