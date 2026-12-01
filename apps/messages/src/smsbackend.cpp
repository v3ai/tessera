#include "smsbackend.h"

#include <QTimer>

MockSmsBackend::MockSmsBackend(QObject *parent) : SmsBackend(parent) {}

void MockSmsBackend::send(const QString &localId, const QString &number, const QString &text)
{
    Q_UNUSED(text)
    ++sentCount;
    const bool fail = number.endsWith(QLatin1String("0000"));
    QTimer::singleShot(sendDelayMs, this, [this, localId, fail]() {
        emit sendFinished(localId, !fail, fail ? QString() : QStringLiteral("/mock/sms/") + localId);
        if (!fail)
            QTimer::singleShot(deliveryDelayMs, this, [this, localId]() { emit delivered(localId); });
    });
}

void MockSmsBackend::simulateIncoming(const QString &number, const QString &text, qint64 tsMs)
{
    emit received(number, text, tsMs > 0 ? tsMs : QDateTime::currentMSecsSinceEpoch(), QString());
}

#ifdef TESSERA_HAVE_MODEMMANAGER

ModemSmsBackend::ModemSmsBackend(QObject *parent) : SmsBackend(parent) {}

void ModemSmsBackend::start()
{
    // A restarted ModemManager numbers its SMS objects from 0 again: forget the old paths.
    connect(ModemManager::notifier(), &ModemManager::Notifier::modemAdded, this, [this]() { rescan(); });
    connect(ModemManager::notifier(), &ModemManager::Notifier::modemRemoved, this, [this]() { rescan(true); });
    connect(ModemManager::notifier(), &ModemManager::Notifier::serviceAppeared, this, [this]() { rescan(true); });
    rescan(true);
}

void ModemSmsBackend::rescan(bool newSession)
{
    const bool before = available();
    for (const QMetaObject::Connection &c : std::as_const(m_conns))
        disconnect(c);
    m_conns.clear();
    for (const QMetaObject::Connection &c : std::as_const(m_waiting))
        disconnect(c);
    m_waiting.clear();
    m_keep.clear();
    m_messaging.clear();
    if (newSession)
        m_known.clear();
    const auto devices = ModemManager::modemDevices();
    for (const ModemManager::ModemDevice::Ptr &d : devices) {
        // ModemManager exports Messaging only once the modem is enabled (e.g. after SIM unlock).
        ModemManager::ModemDevice *raw = d.data();
        m_conns << connect(raw, &ModemManager::ModemDevice::interfaceAdded, this, [this](ModemManager::ModemDevice::InterfaceType t) {
            if (t == ModemManager::ModemDevice::MessagingInterface)
                QTimer::singleShot(0, this, [this]() { rescan(); });
        });
        m_conns << connect(raw, &ModemManager::ModemDevice::interfaceRemoved, this, [this](ModemManager::ModemDevice::InterfaceType t) {
            if (t == ModemManager::ModemDevice::MessagingInterface)
                QTimer::singleShot(0, this, [this]() { rescan(true); });
        });
        ModemManager::ModemMessaging::Ptr m = d->messagingInterface();
        if (m)
            attach(m);
    }
    if (before != available())
        emit availableChanged();
}

void ModemSmsBackend::attach(const ModemManager::ModemMessaging::Ptr &m)
{
    m_messaging.append(m);
    ModemManager::ModemMessaging *raw = m.data();
    m_conns << connect(raw, &ModemManager::ModemMessaging::messageAdded, this,
                       [this, raw](const QString &path, bool rec) { handleAdded(raw, path, rec); });
    // Messages the modem already holds (received while the app was closed). Leftover sent
    // messages of earlier sessions are of no use any more: free their slots.
    const auto existing = m->messages();
    for (const ModemManager::Sms::Ptr &sms : existing) {
        if (sms->state() == MM_SMS_STATE_SENT && !m_known.contains(sms->uni()))
            m->deleteMessage(sms->uni());
        else
            deliverReceived(sms);
    }
}

void ModemSmsBackend::handleAdded(ModemManager::ModemMessaging *m, const QString &path, bool receivedFlag)
{
    if (!receivedFlag)
        return;
    ModemManager::Sms::Ptr sms = m->findMessage(path);
    if (sms)
        deliverReceived(sms);
}

void ModemSmsBackend::deliverReceived(const ModemManager::Sms::Ptr &sms)
{
    const QString path = sms->uni();
    if (m_known.contains(path))
        return;
    if (sms->state() == MM_SMS_STATE_RECEIVING) {
        // Multipart message still arriving: wait until it is complete. ModemManagerQt emits
        // stateChanged before it has refreshed text and timestamp, so look again one event-loop
        // turn later, when the cached properties are complete.
        if (!m_waiting.contains(path)) {
            m_keep.append(sms);
            m_waiting.insert(path, connect(sms.data(), &ModemManager::Sms::stateChanged, this, [this, sms]() {
                QTimer::singleShot(0, this, [this, sms]() { deliverReceived(sms); });
            }));
        }
        return;
    }
    if (sms->state() != MM_SMS_STATE_RECEIVED)
        return;   // our own sent / stored drafts
    m_known.insert(path);
    if (m_waiting.contains(path))
        disconnect(m_waiting.take(path));
    m_keep.removeAll(sms);
    QString text = sms->text();
    if (sms->pduType() == MM_SMS_PDU_TYPE_STATUS_REPORT || (text.isEmpty() && sms->data().isEmpty())) {
        deleteOnModem(path);   // delivery reports and empty shells are not messages
        return;
    }
    if (text.isEmpty())
        text = tr("[Message with unsupported content]");   // binary payload, e.g. a multimedia notification
    const QDateTime t = sms->timestamp().isValid() ? sms->timestamp() : QDateTime::currentDateTime();
    emit received(sms->number(), text, t.toMSecsSinceEpoch(), path);
}

void ModemSmsBackend::send(const QString &localId, const QString &number, const QString &text)
{
    if (m_messaging.isEmpty()) {
        emit sendFinished(localId, false, QString());
        return;
    }
    ModemManager::ModemMessaging::Ptr m = m_messaging.first();
    QVariantMap props { { QStringLiteral("number"), number }, { QStringLiteral("text"), text },
                        { QStringLiteral("delivery-report-request"), true } };
    auto *w = new QDBusPendingCallWatcher(m->createMessage(props), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, m, localId](QDBusPendingCallWatcher *cw) {
        cw->deleteLater();
        QDBusPendingReply<QDBusObjectPath> r = *cw;
        if (r.isError()) {
            emit sendFinished(localId, false, QString());
            return;
        }
        const QString path = r.value().path();
        ModemManager::Sms::Ptr sms = m->findMessage(path);
        if (!sms) {
            emit sendFinished(localId, false, QString());
            return;
        }
        m_known.insert(path);   // never report our own message as received
        m_keep.append(sms);
        connect(sms.data(), &ModemManager::Sms::deliveryStateChanged, this, [this, path, localId](MMSmsDeliveryState st) {
            if (st == MM_SMS_DELIVERY_STATE_COMPLETED_RECEIVED)
                emit delivered(localId);
            // A final report (delivered, or permanently failed) frees the modem slot.
            const int v = int(st);
            if (v <= 0x02 || (v >= 0x40 && v < 0x100))
                deleteOnModem(path);
        });
        auto *sw = new QDBusPendingCallWatcher(sms->send(), this);
        connect(sw, &QDBusPendingCallWatcher::finished, this, [this, localId, path](QDBusPendingCallWatcher *c) {
            c->deleteLater();
            const bool ok = !c->isError();
            emit sendFinished(localId, ok, path);
            if (!ok)
                deleteOnModem(path);   // a failed attempt must not occupy storage; retry creates a fresh one
        });
    });
}

void ModemSmsBackend::remove(const QString &modemPath)
{
    if (modemPath.isEmpty() || !m_known.contains(modemPath))
        return;   // a path from before the last ModemManager (re)start names some other message
    deleteOnModem(modemPath);
}

void ModemSmsBackend::deleteOnModem(const QString &path)
{
    for (const ModemManager::ModemMessaging::Ptr &m : std::as_const(m_messaging))
        m->deleteMessage(path);
    m_keep.removeIf([&](const ModemManager::Sms::Ptr &s) { return s->uni() == path; });
}

#endif
