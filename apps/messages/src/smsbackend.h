#pragma once
// SmsBackend - the radio side of Messages. The service only talks to this interface:
// MockSmsBackend (TESSERA_MOCK=1, tests) or ModemSmsBackend (ModemManager over plain QtDBus).
#include <QDBusConnection>
#include <QDBusError>   // users of this header (seam tests) relied on it through ModemManagerQt
#include <QDateTime>
#include <QHash>
#include <QObject>
#include <QSet>
#include <QString>
#include <QStringList>
#include <QVariantMap>
#include <functional>

class QDBusMessage;
class QDBusServiceWatcher;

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

// ModemManager (org.freedesktop.ModemManager1) Messaging over plain QtDBus, on the system bus
// (or the bus at `busAddress` / $TESSERA_MM_BUS, which the tests use with a fake ModemManager).
//
// It used to go through ModemManagerQt, whose ModemMessaging connects PropertiesChanged to a slot
// its public class does not have ("Could not connect org.freedesktop.DBus.Properties to
// onPropertiesChanged(QString, QVariantMap, QStringList)" on the phone). Every connection here
// names a slot of this class, and start() checks that each one was made (signalsConnected()).
class ModemSmsBackend : public SmsBackend
{
    Q_OBJECT
public:
    explicit ModemSmsBackend(const QString &busAddress = QString(), QObject *parent = nullptr);
    ~ModemSmsBackend() override;
    bool available() const override { return !m_modems.isEmpty(); }
    void start() override;
    void send(const QString &localId, const QString &number, const QString &text) override;
    // Deletes the modem's copy. Paths are only meaningful for the current ModemManager session
    // (it renumbers its objects on every start), so only paths seen in this session are touched.
    void remove(const QString &modemPath) override;

    // Modem object paths that export Messaging.
    QStringList modems() const { return m_modems; }
    // Every D-Bus signal subscription start() made succeeded.
    bool signalsConnected() const { return m_subscribed && m_subscribeOk; }

    // ModemManager timestamps are ISO 8601, often with a short zone ("+01") Qt does not take.
    static QDateTime parseTimestamp(const QString &s);

private Q_SLOTS:
    void onInterfacesAdded(const QDBusMessage &msg);
    void onInterfacesRemoved(const QDBusMessage &msg);
    void onSmsAdded(const QDBusMessage &msg);
    void onPropertiesChanged(const QDBusMessage &msg);

private:
    void load();
    void unload();
    void attachModem(const QString &modem);
    void detachModem(const QString &modem);
    void fetchSms(const QString &path, std::function<void(const QVariantMap &)> done);
    void handleExisting(const QString &path, const QVariantMap &props);
    void deliverReceived(const QString &path, const QVariantMap &props);
    void deliveryStateChanged(const QString &path, uint state);
    void deleteOnModem(const QString &path);
    void call(const QString &path, const QString &iface, const QString &method, const QVariantList &args,
              std::function<void(const QDBusMessage &)> done = {}, bool dropStale = true);

    QString m_connName;
    QDBusConnection m_bus;
    bool m_private = false;
    QDBusServiceWatcher *m_watcher = nullptr;
    bool m_subscribed = false;
    bool m_subscribeOk = true;
    int m_generation = 0;                       // bumped by unload(): late replies of an old session are dropped
    QStringList m_modems;
    QSet<QString> m_known;                      // sms paths of this session (received or sent)
    QSet<QString> m_receiving;                  // multipart messages still arriving
    QHash<QString, QString> m_owner;            // sms path -> modem path
    QHash<QString, QString> m_sent;             // sms path -> local id, until a final delivery report
};
