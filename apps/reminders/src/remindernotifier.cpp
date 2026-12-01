#include "remindernotifier.h"
#include "reminderstore.h"

#include <QDBusConnection>
#include <QDBusInterface>
#include <QDBusReply>

ReminderNotifier::ReminderNotifier(QObject *parent) : QObject(parent)
{
    m_timer.setInterval(20000);
    connect(&m_timer, &QTimer::timeout, this, &ReminderNotifier::check);
}

void ReminderNotifier::setStore(ReminderStore *s)
{
    if (m_store == s)
        return;
    m_store = s;
    emit storeChanged();
}

void ReminderNotifier::setRunning(bool r)
{
    if (r == m_timer.isActive())
        return;
    if (r) {
        m_timer.start();
        QTimer::singleShot(0, this, &ReminderNotifier::check);
    } else {
        m_timer.stop();
    }
    emit runningChanged();
}

void ReminderNotifier::setInterval(int ms)
{
    if (ms == m_timer.interval() || ms < 10)
        return;
    m_timer.setInterval(ms);
    emit intervalChanged();
}

bool ReminderNotifier::deliver(const QString &summary, const QString &body, const QString &id)
{
    if (m_customSink)
        return m_sink(summary, body, id);
    if (m_store && m_store->isMock()) {
        m_sent.append(QVariantMap{{QStringLiteral("summary"), summary}, {QStringLiteral("body"), body},
                                  {QStringLiteral("id"), id}});
        emit sentChanged();
        return true;
    }
    QDBusInterface iface(QStringLiteral("org.freedesktop.Notifications"), QStringLiteral("/org/freedesktop/Notifications"),
                         QStringLiteral("org.freedesktop.Notifications"), QDBusConnection::sessionBus());
    if (!iface.isValid())
        return false;       // no notification service: stay silent, the list still shows it as due
    const QDBusReply<uint> reply = iface.call(QStringLiteral("Notify"), QStringLiteral("Reminders"), 0u,
                                              QStringLiteral("org.tessera.Reminders"), summary, body,
                                              QStringList{QStringLiteral("default"), tr("Open")},   // tapping it
                                              QVariantMap{{QStringLiteral("category"), QStringLiteral("reminder")},
                                                          {QStringLiteral("desktop-entry"), QStringLiteral("org.tessera.Reminders")}},
                                              -1);
    return reply.isValid();
}

int ReminderNotifier::check()
{
    if (!m_store)
        return 0;
    int n = 0;
    const QVariantList due = m_store->takeDue();
    for (const QVariant &v : due) {
        const QVariantMap r = v.toMap();
        const QString dueText = r.value(QStringLiteral("dueText")).toString();
        const QString body = dueText.isEmpty() ? r.value(QStringLiteral("listName")).toString()
                                               : dueText + QStringLiteral(" - ") + r.value(QStringLiteral("listName")).toString();
        const QString id = r.value(QStringLiteral("id")).toString();
        if (deliver(r.value(QStringLiteral("title")).toString(), body, id)) {
            m_store->markNotified(id);
            ++n;
        }       // else: left unmarked, retried on the next check
    }
    return n;
}
