// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QDBusAbstractAdaptor>
#include <QVariantMap>

class LiveActivityStore;

// org.tessera.LiveActivities1 (lockscreen spec 13.1) on top of LiveActivityStore.
class LiveActivitiesAdaptor : public QDBusAbstractAdaptor
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.tessera.LiveActivities1")
    Q_CLASSINFO("D-Bus Introspection",
                "  <interface name=\"org.tessera.LiveActivities1\">\n"
                "    <method name=\"Start\">\n"
                "      <arg direction=\"in\" name=\"app_id\" type=\"s\"/>\n"
                "      <arg direction=\"in\" name=\"template\" type=\"s\"/>\n"
                "      <arg direction=\"in\" name=\"attributes\" type=\"a{sv}\"/>\n"
                "      <annotation name=\"org.qtproject.QtDBus.QtTypeName.In2\" value=\"QVariantMap\"/>\n"
                "      <arg direction=\"in\" name=\"state\" type=\"a{sv}\"/>\n"
                "      <annotation name=\"org.qtproject.QtDBus.QtTypeName.In3\" value=\"QVariantMap\"/>\n"
                "      <arg direction=\"in\" name=\"relevance\" type=\"d\"/>\n"
                "      <arg direction=\"in\" name=\"stale_ms\" type=\"x\"/>\n"
                "      <arg direction=\"out\" name=\"id\" type=\"u\"/>\n"
                "    </method>\n"
                "    <method name=\"Update\">\n"
                "      <arg direction=\"in\" name=\"id\" type=\"u\"/>\n"
                "      <arg direction=\"in\" name=\"state\" type=\"a{sv}\"/>\n"
                "      <annotation name=\"org.qtproject.QtDBus.QtTypeName.In1\" value=\"QVariantMap\"/>\n"
                "      <arg direction=\"in\" name=\"alert\" type=\"b\"/>\n"
                "      <arg direction=\"in\" name=\"stale_ms\" type=\"x\"/>\n"
                "    </method>\n"
                "    <method name=\"End\">\n"
                "      <arg direction=\"in\" name=\"id\" type=\"u\"/>\n"
                "      <arg direction=\"in\" name=\"final_state\" type=\"a{sv}\"/>\n"
                "      <annotation name=\"org.qtproject.QtDBus.QtTypeName.In1\" value=\"QVariantMap\"/>\n"
                "      <arg direction=\"in\" name=\"dismiss_ms\" type=\"x\"/>\n"
                "    </method>\n"
                "    <signal name=\"ActionInvoked\">\n"
                "      <arg name=\"id\" type=\"u\"/>\n"
                "      <arg name=\"key\" type=\"s\"/>\n"
                "    </signal>\n"
                "    <signal name=\"Dismissed\">\n"
                "      <arg name=\"id\" type=\"u\"/>\n"
                "    </signal>\n"
                "  </interface>\n")

public:
    explicit LiveActivitiesAdaptor(LiveActivityStore *store);

public Q_SLOTS:
    uint Start(const QString &app_id, const QString &templ, const QVariantMap &attributes,
               const QVariantMap &state, double relevance, qlonglong stale_ms);
    void Update(uint id, const QVariantMap &state, bool alert, qlonglong stale_ms);
    void End(uint id, const QVariantMap &final_state, qlonglong dismiss_ms);

Q_SIGNALS:
    void ActionInvoked(uint id, const QString &key);
    void Dismissed(uint id);

private:
    LiveActivityStore *m_store;
};
