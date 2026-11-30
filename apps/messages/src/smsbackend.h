#pragma once
// SmsBackend - the radio side of Messages. The service only talks to this interface:
// MockSmsBackend (TESSERA_MOCK=1, tests) or ModemSmsBackend (ModemManagerQt Messaging).
#include <QDateTime>
#include <QObject>
#include <QSet>
#include <QString>

class SmsBackend : public QObject
{
    Q_OBJECT
public:
    using QObject::QObject;
    virtual bool available() const = 0;
    // Asynchronous; answers with sendFinished(localId, ...) and, if the network reports it,
    // delivered(localId).
    virtual void send(const QString &localId, const QString &number, const QString &text) = 0;
    virtual void remove(const QString &modemPath) { Q_UNUSED(modemPath) }
    virtual void markRead(const QString &modemPath) { Q_UNUSED(modemPath) }
    virtual void start() {}

Q_SIGNALS:
    void received(const QString &number, const QString &text, qint64 tsMs, const QString &modemPath);
    void sendFinished(const QString &localId, bool ok, const QString &modemPath);
    void delivered(const QString &localId);
    void availableChanged();
};

// Deterministic: a send succeeds after ~350 ms and is "delivered" ~700 ms later, unless the
// number ends in 0000 (always fails). Records what was removed for tests.
class MockSmsBackend : public SmsBackend
{
    Q_OBJECT
public:
    explicit MockSmsBackend(QObject *parent = nullptr);
    bool available() const override { return true; }
    void send(const QString &localId, const QString &number, const QString &text) override;
    void remove(const QString &modemPath) override { removed.insert(modemPath); }
    void simulateIncoming(const QString &number, const QString &text, qint64 tsMs = 0);

    QSet<QString> removed;
    int sentCount = 0;
    int sendDelayMs = 350;
    int deliveryDelayMs = 700;
};

#ifdef TESSERA_HAVE_MODEMMANAGER
#include <ModemManagerQt/Manager>
#include <ModemManagerQt/ModemDevice>
#include <ModemManagerQt/ModemMessaging>
#include <ModemManagerQt/Sms>

class ModemSmsBackend : public SmsBackend
{
    Q_OBJECT
public:
    explicit ModemSmsBackend(QObject *parent = nullptr);
    bool available() const override { return !m_messaging.isEmpty(); }
    void start() override;
    void send(const QString &localId, const QString &number, const QString &text) override;
    void remove(const QString &modemPath) override;

private:
    void rescan();
    void attach(const ModemManager::ModemMessaging::Ptr &m);
    void handleAdded(ModemManager::ModemMessaging *m, const QString &path, bool receivedFlag);
    void deliverReceived(const ModemManager::Sms::Ptr &sms);

    QList<ModemManager::ModemMessaging::Ptr> m_messaging;
    QSet<QString> m_seen;
    QHash<QString, QString> m_pendingByPath;   // sms path -> local id (delivery reports)
    QList<ModemManager::Sms::Ptr> m_keep;      // keeps Sms objects alive while waiting for text
};
#endif
