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
    connect(ModemManager::notifier(), &ModemManager::Notifier::modemAdded, this, &ModemSmsBackend::rescan);
    connect(ModemManager::notifier(), &ModemManager::Notifier::modemRemoved, this, &ModemSmsBackend::rescan);
    connect(ModemManager::notifier(), &ModemManager::Notifier::serviceAppeared, this, &ModemSmsBackend::rescan);
    rescan();
}

void ModemSmsBackend::rescan()
{
    const bool before = available();
    m_messaging.clear();
    const auto devices = ModemManager::modemDevices();
    for (const ModemManager::ModemDevice::Ptr &d : devices) {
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
    connect(raw, &ModemManager::ModemMessaging::messageAdded, this,
            [this, raw](const QString &path, bool rec) { handleAdded(raw, path, rec); }, Qt::UniqueConnection);
    // Messages the modem already holds (received while the app was closed).
    const auto existing = m->messages();
    for (const ModemManager::Sms::Ptr &sms : existing)
        deliverReceived(sms);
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
    if (m_seen.contains(path))
        return;
    if (sms->state() == MM_SMS_STATE_RECEIVING) {
        // Multipart message still arriving: wait until it is complete.
        m_keep.append(sms);
        connect(sms.data(), &ModemManager::Sms::stateChanged, this, [this, sms]() { deliverReceived(sms); }, Qt::UniqueConnection);
        return;
    }
    if (sms->state() != MM_SMS_STATE_RECEIVED)
        return;   // our own sent / stored drafts
    m_seen.insert(path);
    m_keep.removeAll(sms);
    const QDateTime t = sms->timestamp().isValid() ? sms->timestamp() : QDateTime::currentDateTime();
    emit received(sms->number(), sms->text(), t.toMSecsSinceEpoch(), path);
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
        m_seen.insert(path);   // never report our own message as received
        m_keep.append(sms);
        m_pendingByPath.insert(path, localId);
        connect(sms.data(), &ModemManager::Sms::deliveryStateChanged, this, [this, path, localId](MMSmsDeliveryState st) {
            if (st == MM_SMS_DELIVERY_STATE_COMPLETED_RECEIVED)
                emit delivered(localId);
        });
        auto *sw = new QDBusPendingCallWatcher(sms->send(), this);
        connect(sw, &QDBusPendingCallWatcher::finished, this, [this, localId, path](QDBusPendingCallWatcher *c) {
            c->deleteLater();
            emit sendFinished(localId, !c->isError(), path);
        });
    });
}

void ModemSmsBackend::remove(const QString &modemPath)
{
    if (modemPath.isEmpty())
        return;
    for (const ModemManager::ModemMessaging::Ptr &m : std::as_const(m_messaging))
        m->deleteMessage(modemPath);
    m_keep.removeIf([&](const ModemManager::Sms::Ptr &s) { return s->uni() == modemPath; });
}

#endif
