// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QDBusAbstractAdaptor>
#include <QStringList>
#include <QVariantMap>

class NotificationStore;

// org.freedesktop.Notifications (spec 1.3) on top of NotificationStore.
class NotificationsAdaptor : public QDBusAbstractAdaptor
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.freedesktop.Notifications")
    Q_CLASSINFO("D-Bus Introspection",
                "  <interface name=\"org.freedesktop.Notifications\">\n"
                "    <method name=\"GetCapabilities\">\n"
                "      <arg direction=\"out\" name=\"capabilities\" type=\"as\"/>\n"
                "    </method>\n"
                "    <method name=\"Notify\">\n"
                "      <arg direction=\"in\" name=\"app_name\" type=\"s\"/>\n"
                "      <arg direction=\"in\" name=\"replaces_id\" type=\"u\"/>\n"
                "      <arg direction=\"in\" name=\"app_icon\" type=\"s\"/>\n"
                "      <arg direction=\"in\" name=\"summary\" type=\"s\"/>\n"
                "      <arg direction=\"in\" name=\"body\" type=\"s\"/>\n"
                "      <arg direction=\"in\" name=\"actions\" type=\"as\"/>\n"
                "      <arg direction=\"in\" name=\"hints\" type=\"a{sv}\"/>\n"
                "      <annotation name=\"org.qtproject.QtDBus.QtTypeName.In6\" value=\"QVariantMap\"/>\n"
                "      <arg direction=\"in\" name=\"expire_timeout\" type=\"i\"/>\n"
                "      <arg direction=\"out\" name=\"id\" type=\"u\"/>\n"
                "    </method>\n"
                "    <method name=\"CloseNotification\">\n"
                "      <arg direction=\"in\" name=\"id\" type=\"u\"/>\n"
                "    </method>\n"
                "    <method name=\"GetServerInformation\">\n"
                "      <arg direction=\"out\" name=\"name\" type=\"s\"/>\n"
                "      <arg direction=\"out\" name=\"vendor\" type=\"s\"/>\n"
                "      <arg direction=\"out\" name=\"version\" type=\"s\"/>\n"
                "      <arg direction=\"out\" name=\"spec_version\" type=\"s\"/>\n"
                "    </method>\n"
                "    <signal name=\"NotificationClosed\">\n"
                "      <arg name=\"id\" type=\"u\"/>\n"
                "      <arg name=\"reason\" type=\"u\"/>\n"
                "    </signal>\n"
                "    <signal name=\"ActionInvoked\">\n"
                "      <arg name=\"id\" type=\"u\"/>\n"
                "      <arg name=\"action_key\" type=\"s\"/>\n"
                "    </signal>\n"
                "    <signal name=\"ActivationToken\">\n"
                "      <arg name=\"id\" type=\"u\"/>\n"
                "      <arg name=\"activation_token\" type=\"s\"/>\n"
                "    </signal>\n"
                "  </interface>\n")

public:
    explicit NotificationsAdaptor(NotificationStore *store);

public Q_SLOTS:
    QStringList GetCapabilities();
    uint Notify(const QString &app_name, uint replaces_id, const QString &app_icon, const QString &summary,
                const QString &body, const QStringList &actions, const QVariantMap &hints, int expire_timeout);
    void CloseNotification(uint id);
    QString GetServerInformation(QString &vendor, QString &version, QString &spec_version);

Q_SIGNALS:
    void NotificationClosed(uint id, uint reason);
    void ActionInvoked(uint id, const QString &action_key);
    void ActivationToken(uint id, const QString &activation_token);

private:
    NotificationStore *m_store;
};
