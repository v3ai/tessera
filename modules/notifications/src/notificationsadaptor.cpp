// SPDX-License-Identifier: GPL-3.0-or-later
#include "notificationsadaptor.h"

#include "notificationstore.h"
#include "session.h"

NotificationsAdaptor::NotificationsAdaptor(NotificationStore *store)
    : QDBusAbstractAdaptor(store)
    , m_store(store)
{
    connect(store, &NotificationStore::closed, this, &NotificationsAdaptor::NotificationClosed);
    connect(store, &NotificationStore::actionInvoked, this, &NotificationsAdaptor::ActionInvoked);
    connect(store, &NotificationStore::activationToken, this, &NotificationsAdaptor::ActivationToken);
}

QStringList NotificationsAdaptor::GetCapabilities()
{
    return m_store->capabilities();
}

uint NotificationsAdaptor::Notify(const QString &app_name, uint replaces_id, const QString &app_icon,
                                  const QString &summary, const QString &body, const QStringList &actions,
                                  const QVariantMap &hints, int expire_timeout)
{
    return m_store->dbusNotify(app_name, replaces_id, app_icon, summary, body, actions, hints, expire_timeout);
}

void NotificationsAdaptor::CloseNotification(uint id)
{
    if (m_store->get(int(id)).isEmpty()) {
        // The spec asks for an (empty) error when the notification is gone.
        m_store->replyError(QStringLiteral("No such notification"));
        return;
    }
    m_store->close(id, NotificationStore::Closed);
}

QString NotificationsAdaptor::GetServerInformation(QString &vendor, QString &version, QString &spec_version)
{
    vendor = QStringLiteral("Tessera");
    version = Session::instance()->version();
    spec_version = QStringLiteral("1.3");
    return QStringLiteral("Tessera");
}
