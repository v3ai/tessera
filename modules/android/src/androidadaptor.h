// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QDBusAbstractAdaptor>
#include <QDBusArgument>
#include <QList>
#include <QMetaType>

class AndroidService;

// One row of ListApps(): (package, label, desktop-file id).
struct AndroidAppEntry {
    QString packageName;
    QString label;
    QString desktopId;
};
Q_DECLARE_METATYPE(AndroidAppEntry)
using AndroidAppEntryList = QList<AndroidAppEntry>;

QDBusArgument &operator<<(QDBusArgument &arg, const AndroidAppEntry &e);
const QDBusArgument &operator>>(const QDBusArgument &arg, AndroidAppEntry &e);
void registerAndroidDBusTypes();

// org.tessera.Android1 (docs/specs/android.md section 4) on top of AndroidService.
class AndroidAdaptor : public QDBusAbstractAdaptor
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.tessera.Android1")
    Q_CLASSINFO("D-Bus Introspection",
                "  <interface name=\"org.tessera.Android1\">\n"
                "    <property name=\"State\" type=\"s\" access=\"read\"/>\n"
                "    <property name=\"Variant\" type=\"s\" access=\"read\"/>\n"
                "    <property name=\"Error\" type=\"s\" access=\"read\"/>\n"
                "    <property name=\"Enabled\" type=\"b\" access=\"read\"/>\n"
                "    <property name=\"Bundled\" type=\"b\" access=\"read\"/>\n"
                "    <method name=\"SetEnabled\">\n"
                "      <arg direction=\"in\" name=\"enabled\" type=\"b\"/>\n"
                "    </method>\n"
                "    <method name=\"Setup\">\n"
                "      <arg direction=\"in\" name=\"variant\" type=\"s\"/>\n"
                "    </method>\n"
                "    <method name=\"InstallApk\">\n"
                "      <arg direction=\"in\" name=\"path\" type=\"s\"/>\n"
                "      <arg direction=\"out\" name=\"ok\" type=\"b\"/>\n"
                "      <arg direction=\"out\" name=\"message\" type=\"s\"/>\n"
                "    </method>\n"
                "    <method name=\"RemoveApp\">\n"
                "      <arg direction=\"in\" name=\"package\" type=\"s\"/>\n"
                "      <arg direction=\"out\" name=\"ok\" type=\"b\"/>\n"
                "      <arg direction=\"out\" name=\"message\" type=\"s\"/>\n"
                "    </method>\n"
                "    <method name=\"StartSession\"/>\n"
                "    <method name=\"StopSession\"/>\n"
                "    <method name=\"ListApps\">\n"
                "      <arg direction=\"out\" name=\"apps\" type=\"a(sss)\"/>\n"
                "      <annotation name=\"org.qtproject.QtDBus.QtTypeName.Out0\" value=\"AndroidAppEntryList\"/>\n"
                "    </method>\n"
                "    <signal name=\"SetupProgress\">\n"
                "      <arg name=\"percent\" type=\"i\"/>\n"
                "      <arg name=\"message\" type=\"s\"/>\n"
                "    </signal>\n"
                "    <signal name=\"StateChanged\">\n"
                "      <arg name=\"state\" type=\"s\"/>\n"
                "    </signal>\n"
                "    <signal name=\"AppsChanged\"/>\n"
                "  </interface>\n")
    Q_PROPERTY(QString State READ state)
    Q_PROPERTY(QString Variant READ variant)
    // Why the state is "error" (a sentence for the user); "" otherwise.
    Q_PROPERTY(QString Error READ error)
    // Android apps are turned on (Settings). Off: no session, launches refused. SetEnabled changes it.
    Q_PROPERTY(bool Enabled READ enabled)
    // The Android system (without Google apps) is part of the installed system: Setup("vanilla")
    // needs no download.
    Q_PROPERTY(bool Bundled READ bundled)

public:
    explicit AndroidAdaptor(AndroidService *service);

    QString state() const;
    QString variant() const;
    QString error() const;
    bool enabled() const;
    bool bundled() const;

public Q_SLOTS:
    void Setup(const QString &variant);
    bool InstallApk(const QString &path, QString &message);
    bool RemoveApp(const QString &package, QString &message);
    void StartSession();
    void StopSession();
    void SetEnabled(bool enabled);
    AndroidAppEntryList ListApps();

Q_SIGNALS:
    void SetupProgress(int percent, const QString &message);
    void StateChanged(const QString &state);
    void AppsChanged();

private:
    AndroidService *m_service;
};
