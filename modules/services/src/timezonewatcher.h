// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QDBusConnection>
#include <QDBusMessage>
#include <QObject>
#include <QPointer>
#include <QTimer>
#include <QtQml/qqmlregistration.h>

class QFileSystemWatcher;
class QQmlEngine;
class QJSEngine;

// Follows the system time zone while the shell runs (right after first setup the zone is set
// when the session is already up). The shell and everything it launches keep the zone they
// started with otherwise: libc loads /etc/localtime once, and the JS engine caches the offset.
//
// Source: org.freedesktop.timedate1 PropertiesChanged(Timezone), with an inotify watch on
// /etc/localtime as a fallback (a missing timedated, or a zone changed by hand).
//
// On a change (apply): TZ=":<zone>" and tzset() (a changed TZ string makes musl and glibc
// reload; apps the shell launches afterwards inherit it), Date.timeZoneUpdated() in every QML
// engine that shows a window, then Clock.refresh() so displayed times follow at once.
// Apps that are already running are not told (follow-up: they would need their own watch).
class TimeZoneWatcher : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString zone READ zone NOTIFY zoneChanged)
    Q_PROPERTY(QString backend READ backend CONSTANT) // "mock" | "system"

public:
    static TimeZoneWatcher *instance();
    static TimeZoneWatcher *create(QQmlEngine *, QJSEngine *);
    // `system`: the bus with timedate1 (tests: a private one, or an unconnected one).
    // `localtimePath`: the file to watch ("" = none; tests point it at a temp symlink).
    explicit TimeZoneWatcher(const QDBusConnection &system, const QString &localtimePath, QObject *parent = nullptr);

    QString zone() const { return m_zone; }
    QString backend() const { return m_backend; }
    // Engines to update besides the ones with a window.
    void addEngine(QQmlEngine *engine);
    // Zone id ("Europe/Berlin") a localtime link points to; "" when it is not a link into zoneinfo.
    static QString zoneFromLink(const QString &path);
    // Call from main() before any thread starts: gives the process a TZ=":<zone>" entry (from the
    // localtime link) when it has none, so a later zone change only replaces an existing
    // environment entry instead of growing environ under threads that call getenv (musl frees
    // the old strings). False when TZ was set already or the link does not name a zone.
    static bool primeEnvironment(const QString &localtimePath = QStringLiteral("/etc/localtime"));

    // Switch to `zone` (no-op when it is the current one). Also the test hook.
    Q_INVOKABLE bool apply(const QString &zone);

Q_SIGNALS:
    void zoneChanged();

private Q_SLOTS:
    void onPropertiesChanged(const QDBusMessage &msg);

private:
    void recheckLink();
    void updateEngines();
    QList<QQmlEngine *> engines() const;

    QDBusConnection m_bus;
    QString m_backend;
    QString m_zone;
    QString m_localtime;
    QFileSystemWatcher *m_files = nullptr;
    QTimer m_debounce;
    QList<QPointer<QQmlEngine>> m_extra;
};
