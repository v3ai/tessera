#include "smsbackend.h"

#include <QDBusArgument>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusObjectPath>
#include <QDBusPendingCallWatcher>
#include <QDBusServiceWatcher>
#include <QDebug>
#include <QRegularExpression>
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

// ------------------------------------------------------------------------------ ModemManager

namespace {
const QString kService = QStringLiteral("org.freedesktop.ModemManager1");
const QString kRoot = QStringLiteral("/org/freedesktop/ModemManager1");
const QString kIObjMgr = QStringLiteral("org.freedesktop.DBus.ObjectManager");
const QString kIProps = QStringLiteral("org.freedesktop.DBus.Properties");
const QString kIMessaging = QStringLiteral("org.freedesktop.ModemManager1.Modem.Messaging");
const QString kISms = QStringLiteral("org.freedesktop.ModemManager1.Sms");

// MMSmsState / MMSmsPduType / MMSmsDeliveryState (ModemManager-enums.h).
constexpr uint kStateReceiving = 2;
constexpr uint kStateReceived = 3;
constexpr uint kStateSent = 5;
constexpr uint kPduStatusReport = 3;
constexpr uint kDeliveryReceived = 0x00;

using IfaceMap = QMap<QString, QVariantMap>;
using ObjectMap = QMap<QDBusObjectPath, IfaceMap>;

template<typename T>
T argAs(const QVariant &v)
{
    if (v.canConvert<QDBusArgument>())
        return qdbus_cast<T>(v.value<QDBusArgument>());
    return v.value<T>();
}

// A finished delivery report (delivered, or permanently failed) frees the modem slot.
bool finalDelivery(uint v)
{
    return v <= 0x02 || (v >= 0x40 && v < 0x100);
}
} // namespace

ModemSmsBackend::ModemSmsBackend(const QString &busAddress, QObject *parent)
    : SmsBackend(parent)
    , m_connName(QStringLiteral("tessera-messages-mm-%1").arg(quintptr(this)))
    , m_bus(m_connName)
{
    static const bool registered = [] {
        qDBusRegisterMetaType<IfaceMap>();
        qDBusRegisterMetaType<ObjectMap>();
        qDBusRegisterMetaType<QList<QDBusObjectPath>>();
        return true;
    }();
    Q_UNUSED(registered)
    const QString address = busAddress.isEmpty() ? qEnvironmentVariable("TESSERA_MM_BUS") : busAddress;
    m_private = !address.isEmpty();
    m_bus = m_private ? QDBusConnection::connectToBus(address, m_connName) : QDBusConnection::systemBus();
}

ModemSmsBackend::~ModemSmsBackend()
{
    if (m_private) {
        delete m_watcher;
        m_watcher = nullptr;
        m_bus = QDBusConnection(QString());
        QDBusConnection::disconnectFromBus(m_connName);
    }
}

void ModemSmsBackend::start()
{
    if (!m_bus.isConnected()) {
        qInfo().noquote() << "messages: no system bus; text messaging unavailable";
        return;
    }
    if (!m_subscribed) {
        m_subscribed = true;
        auto sub = [this](const QString &path, const QString &iface, const QString &name, const char *slot) {
            if (!m_bus.connect(kService, path, iface, name, this, slot)) {
                m_subscribeOk = false;
                qWarning().noquote() << "messages: could not subscribe to" << iface + QLatin1Char('.') + name;
            }
        };
        // The ObjectManager exports modems; messages are announced on the modem.
        sub(kRoot, kIObjMgr, QStringLiteral("InterfacesAdded"), SLOT(onInterfacesAdded(QDBusMessage)));
        sub(kRoot, kIObjMgr, QStringLiteral("InterfacesRemoved"), SLOT(onInterfacesRemoved(QDBusMessage)));
        sub(QString(), kIMessaging, QStringLiteral("Added"), SLOT(onSmsAdded(QDBusMessage)));
        sub(QString(), kIProps, QStringLiteral("PropertiesChanged"), SLOT(onPropertiesChanged(QDBusMessage)));
    }
    // A restarted ModemManager numbers its SMS objects from 0 again: forget the old paths.
    m_watcher = new QDBusServiceWatcher(kService, m_bus, QDBusServiceWatcher::WatchForOwnerChange, this);
    connect(m_watcher, &QDBusServiceWatcher::serviceRegistered, this, &ModemSmsBackend::load);
    connect(m_watcher, &QDBusServiceWatcher::serviceUnregistered, this, &ModemSmsBackend::unload);
    if (m_bus.interface() && m_bus.interface()->isServiceRegistered(kService))
        load();
}

void ModemSmsBackend::call(const QString &path, const QString &iface, const QString &method, const QVariantList &args,
                           std::function<void(const QDBusMessage &)> done, bool dropStale)
{
    QDBusMessage m = QDBusMessage::createMethodCall(kService, path, iface, method);
    m.setArguments(args);
    auto *w = new QDBusPendingCallWatcher(m_bus.asyncCall(m), this);
    const int gen = m_generation;
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, w, done, method, gen, dropStale](QDBusPendingCallWatcher *) {
        const QDBusMessage r = w->reply();
        w->deleteLater();
        if (r.type() == QDBusMessage::ErrorMessage && !done)
            qWarning().noquote() << "messages:" << method << "failed:" << r.errorName() << r.errorMessage();
        if (done && (!dropStale || gen == m_generation))
            done(r);
    });
}

void ModemSmsBackend::load()
{
    call(kRoot, kIObjMgr, QStringLiteral("GetManagedObjects"), {}, [this](const QDBusMessage &r) {
        if (r.type() == QDBusMessage::ErrorMessage) {
            qWarning().noquote() << "messages: GetManagedObjects failed:" << r.errorMessage();
            return;
        }
        const ObjectMap objs = argAs<ObjectMap>(r.arguments().value(0));
        for (auto it = objs.cbegin(); it != objs.cend(); ++it)
            if (it.value().contains(kIMessaging))
                attachModem(it.key().path());
    });
}

void ModemSmsBackend::unload()
{
    const bool before = available();
    ++m_generation;
    m_modems.clear();
    m_known.clear();
    m_receiving.clear();
    m_owner.clear();
    m_sent.clear();
    if (before)
        emit availableChanged();
}

void ModemSmsBackend::attachModem(const QString &modem)
{
    if (m_modems.contains(modem))
        return;
    const bool before = available();
    m_modems.append(modem);
    if (!before)
        emit availableChanged();
    // Messages the modem already holds (received while the app was closed). Leftover sent
    // messages of earlier sessions are of no use any more: free their slots.
    call(modem, kIMessaging, QStringLiteral("List"), {}, [this, modem](const QDBusMessage &r) {
        if (r.type() == QDBusMessage::ErrorMessage) {
            qWarning().noquote() << "messages: listing messages failed:" << r.errorMessage();
            return;
        }
        const auto paths = argAs<QList<QDBusObjectPath>>(r.arguments().value(0));
        for (const QDBusObjectPath &p : paths) {
            const QString path = p.path();
            m_owner.insert(path, modem);
            fetchSms(path, [this, path](const QVariantMap &props) { handleExisting(path, props); });
        }
    });
}

void ModemSmsBackend::detachModem(const QString &modem)
{
    if (!m_modems.removeAll(modem))
        return;
    for (auto it = m_owner.begin(); it != m_owner.end();) {
        if (it.value() == modem) {
            m_known.remove(it.key());
            m_receiving.remove(it.key());
            m_sent.remove(it.key());
            it = m_owner.erase(it);
        } else {
            ++it;
        }
    }
    if (!available())
        emit availableChanged();
}

void ModemSmsBackend::fetchSms(const QString &path, std::function<void(const QVariantMap &)> done)
{
    call(path, kIProps, QStringLiteral("GetAll"), {kISms}, [path, done](const QDBusMessage &r) {
        if (r.type() == QDBusMessage::ErrorMessage) {
            qWarning().noquote() << "messages: reading" << path << "failed:" << r.errorMessage();
            return;
        }
        done(argAs<QVariantMap>(r.arguments().value(0)));
    });
}

void ModemSmsBackend::onInterfacesAdded(const QDBusMessage &msg)
{
    // ModemManager exports Messaging only once the modem is enabled (e.g. after SIM unlock).
    const QString path = msg.arguments().value(0).value<QDBusObjectPath>().path();
    const IfaceMap ifaces = argAs<IfaceMap>(msg.arguments().value(1));
    if (ifaces.contains(kIMessaging))
        attachModem(path);
}

void ModemSmsBackend::onInterfacesRemoved(const QDBusMessage &msg)
{
    const QString path = msg.arguments().value(0).value<QDBusObjectPath>().path();
    if (msg.arguments().value(1).toStringList().contains(kIMessaging))
        detachModem(path);
}

void ModemSmsBackend::onSmsAdded(const QDBusMessage &msg)
{
    if (!m_modems.contains(msg.path()))
        return;
    const QString path = msg.arguments().value(0).value<QDBusObjectPath>().path();
    const bool receivedFlag = msg.arguments().value(1).toBool();
    m_owner.insert(path, msg.path());
    if (!receivedFlag)
        return;   // our own Create
    fetchSms(path, [this, path](const QVariantMap &props) { deliverReceived(path, props); });
}

void ModemSmsBackend::onPropertiesChanged(const QDBusMessage &msg)
{
    if (msg.arguments().value(0).toString() != kISms)
        return;
    const QString path = msg.path();
    const QVariantMap changed = argAs<QVariantMap>(msg.arguments().value(1));
    if (m_receiving.contains(path) && changed.contains(QStringLiteral("State"))) {
        // The last part arrived: read text and timestamp again, they are complete only now.
        if (changed.value(QStringLiteral("State")).toUInt() == kStateReceived)
            fetchSms(path, [this, path](const QVariantMap &props) { deliverReceived(path, props); });
    }
    if (m_sent.contains(path) && changed.contains(QStringLiteral("DeliveryState")))
        deliveryStateChanged(path, changed.value(QStringLiteral("DeliveryState")).toUInt());
}

void ModemSmsBackend::handleExisting(const QString &path, const QVariantMap &props)
{
    if (props.value(QStringLiteral("State")).toUInt() == kStateSent && !m_known.contains(path))
        deleteOnModem(path);
    else
        deliverReceived(path, props);
}

void ModemSmsBackend::deliverReceived(const QString &path, const QVariantMap &props)
{
    if (m_known.contains(path))
        return;
    const uint state = props.value(QStringLiteral("State")).toUInt();
    if (state == kStateReceiving) {
        m_receiving.insert(path);   // multipart message still arriving: onPropertiesChanged finishes it
        return;
    }
    if (state != kStateReceived)
        return;   // our own sent / stored drafts
    m_known.insert(path);
    m_receiving.remove(path);
    QString text = props.value(QStringLiteral("Text")).toString();
    const QByteArray data = props.value(QStringLiteral("Data")).toByteArray();
    if (props.value(QStringLiteral("PduType")).toUInt() == kPduStatusReport || (text.isEmpty() && data.isEmpty())) {
        deleteOnModem(path);   // delivery reports and empty shells are not messages
        return;
    }
    if (text.isEmpty())
        text = tr("[Message with unsupported content]");   // binary payload, e.g. a multimedia notification
    QDateTime t = parseTimestamp(props.value(QStringLiteral("Timestamp")).toString());
    if (!t.isValid())
        t = QDateTime::currentDateTime();
    emit received(props.value(QStringLiteral("Number")).toString(), text, t.toMSecsSinceEpoch(), path);
}

void ModemSmsBackend::send(const QString &localId, const QString &number, const QString &text)
{
    if (m_modems.isEmpty()) {
        QMetaObject::invokeMethod(this, [this, localId]() { emit sendFinished(localId, false, QString()); }, Qt::QueuedConnection);
        return;
    }
    const QString modem = m_modems.first();
    const QVariantMap props { { QStringLiteral("number"), number }, { QStringLiteral("text"), text },
                              { QStringLiteral("delivery-report-request"), true } };
    call(modem, kIMessaging, QStringLiteral("Create"), {props}, [this, modem, localId](const QDBusMessage &r) {
        if (r.type() == QDBusMessage::ErrorMessage) {
            qWarning().noquote() << "messages: creating the message failed:" << r.errorMessage();
            emit sendFinished(localId, false, QString());
            return;
        }
        const QString path = r.arguments().value(0).value<QDBusObjectPath>().path();
        m_known.insert(path);   // never report our own message as received
        m_owner.insert(path, modem);
        m_sent.insert(path, localId);
        call(path, kISms, QStringLiteral("Send"), {}, [this, localId, path](const QDBusMessage &sr) {
            const bool ok = sr.type() != QDBusMessage::ErrorMessage;
            if (!ok)
                qWarning().noquote() << "messages: sending failed:" << sr.errorMessage();
            emit sendFinished(localId, ok, path);
            if (!ok)
                deleteOnModem(path);   // a failed attempt must not occupy storage; retry creates a fresh one
        }, false);
    }, false);   // a send always gets its answer, even across a ModemManager restart
}

void ModemSmsBackend::deliveryStateChanged(const QString &path, uint state)
{
    const QString localId = m_sent.value(path);
    if (state == kDeliveryReceived)
        emit delivered(localId);
    if (finalDelivery(state))
        deleteOnModem(path);
}

void ModemSmsBackend::remove(const QString &modemPath)
{
    if (modemPath.isEmpty() || !m_known.contains(modemPath))
        return;   // a path from before the last ModemManager (re)start names some other message
    deleteOnModem(modemPath);
}

void ModemSmsBackend::deleteOnModem(const QString &path)
{
    const QString modem = m_owner.value(path, m_modems.value(0));
    m_sent.remove(path);
    m_receiving.remove(path);
    if (modem.isEmpty())
        return;
    call(modem, kIMessaging, QStringLiteral("Delete"), {QVariant::fromValue(QDBusObjectPath(path))});
}

QDateTime ModemSmsBackend::parseTimestamp(const QString &s)
{
    const QString in = s.trimmed();
    if (in.isEmpty())
        return {};
    QDateTime t = QDateTime::fromString(in, Qt::ISODateWithMs);
    if (t.isValid())
        return t;
    // "2026-11-30T09:41:00+01" (zone hours only) or "+0130": complete the offset.
    static const QRegularExpression shortZone(QStringLiteral("^(.*T[0-9:.]+)([+-])(\\d{2}):?(\\d{2})?$"));
    const QRegularExpressionMatch m = shortZone.match(in);
    if (m.hasMatch()) {
        const QString fixed = m.captured(1) + m.captured(2) + m.captured(3) + QLatin1Char(':')
            + (m.captured(4).isEmpty() ? QStringLiteral("00") : m.captured(4));
        t = QDateTime::fromString(fixed, Qt::ISODateWithMs);
    }
    return t;
}
