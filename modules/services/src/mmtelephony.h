// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "telephonybackend.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QHash>
#include <QMap>
#include <QSet>
#include <QVariantMap>

class QDBusServiceWatcher;

using MmIfaceMap = QMap<QString, QVariantMap>;
using MmObjectMap = QMap<QDBusObjectPath, MmIfaceMap>;
Q_DECLARE_METATYPE(MmIfaceMap)
Q_DECLARE_METATYPE(MmObjectMap)

// ModemManager (org.freedesktop.ModemManager1) over plain QtDBus.
//
// Talks to the first modem. Everything is optional: when the service or a modem
// is missing, `available` is false and actions do nothing. Calls/messages are
// tracked the way ModemManager announces them: the ObjectManager only exports
// modems, so calls come from Voice.CallAdded/CallDeleted (+ ListCalls at start)
// and messages from Messaging.Added/Deleted (+ List); each object is read with
// Properties.GetAll and then followed through PropertiesChanged.
//
// Limits (ModemManager): there is no hold for a single call; hold() uses
// Voice.HoldAndAccept, i.e. it works while a second call is waiting or held (swap).
// MM does not store a read flag: messages present at startup count as read.
class MmTelephony : public TelephonyBackend
{
    Q_OBJECT
public:
    // `busAddress` empty: the system bus. Tests pass a private bus address.
    explicit MmTelephony(const QString &busAddress = QString(), QObject *parent = nullptr);
    ~MmTelephony() override;
    QString name() const override { return QStringLiteral("modemmanager"); }
    void start() override;
    void dial(const QString &number) override;
    void accept(const QString &callId) override;
    void hangup(const QString &callId) override;
    bool hold(const QString &callId, bool on) override;
    void acceptWaiting(const QString &callId, bool endActive) override;
    void sendDtmf(const QString &callId, const QString &tones) override;
    void sendSms(const QString &number, const QString &text) override;
    void deleteSms(const QString &id) override;
    void unlock(quint64 request, bool puk, const QString &code, const QString &newPin) override;

    static QString technologyFor(uint accessMask);

private Q_SLOTS:
    void onPropertiesChanged(const QDBusMessage &msg);
    void onInterfacesAdded(const QDBusMessage &msg);
    void onInterfacesRemoved(const QDBusMessage &msg);
    void onCallAdded(const QDBusMessage &msg);
    void onCallDeleted(const QDBusMessage &msg);
    void onSmsAdded(const QDBusMessage &msg);
    void onSmsDeleted(const QDBusMessage &msg);

private:
    void load();
    void unload();
    void ingest(const QString &path, const MmIfaceMap &ifaces);
    void merge(const QString &path, const QString &iface, const QVariantMap &props);
    void refreshAfterMerge(const QString &path, const QString &iface);
    void publishStatus();
    void syncModem();
    void fetchObject(const QString &path, const QString &iface, std::function<void()> done = {});
    void fetchSim();
    void removeCall(const QString &path);
    void removeSms(const QString &path);
    void publishCall(const QString &path);
    void publishSms(const QString &path);
    void asyncCall(const QString &path, const QString &iface, const QString &method,
                   const QVariantList &args, std::function<void(const QDBusMessage &)> done = {});
    QString pickModem() const;
    QString voicePath() const;

    static constexpr auto kService = "org.freedesktop.ModemManager1";

    QString m_connName;
    bool m_private = false;
    QDBusConnection m_bus;
    QDBusServiceWatcher *m_watcher = nullptr;
    bool m_subscribed = false;
    bool m_loaded = false;
    QString m_modem;
    QHash<QString, MmIfaceMap> m_objects;
    QSet<QString> m_endedCalls;
    QSet<QString> m_knownSms;
    QSet<QString> m_sendingSms;  // created by sendSms, Send in flight
    QSet<QString> m_failedSms;   // Send was refused
    QString m_simFetched;        // SIM path whose properties were read
    int m_pending = 0;           // outstanding reads of the initial sync
    ModemStatus m_status;
};
