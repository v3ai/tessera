// SPDX-License-Identifier: GPL-3.0-or-later
#include "timezonewatcher.h"

#include "dbussignal.h"
#include "registry.h"
#include "session.h"
#include "sysbus.h"

#include <QDBusArgument>
#include <QDBusPendingCallWatcher>
#include <QDBusVariant>
#include <QFileInfo>
#include <QFileSystemWatcher>
#include <QGuiApplication>
#include <QJSEngine>
#include <QQmlEngine>
#include <QQuickItem>
#include <QQuickWindow>

#include <time.h>

namespace {
const QString kTd = QStringLiteral("org.freedesktop.timedate1");
const QString kTdPath = QStringLiteral("/org/freedesktop/timedate1");
const QString kProps = QStringLiteral("org.freedesktop.DBus.Properties");
const QString kLocaltime = QStringLiteral("/etc/localtime");

void collectEngines(QQuickItem *item, QList<QQmlEngine *> &out)
{
    if (QQmlEngine *e = qmlEngine(item)) {
        if (!out.contains(e))
            out.append(e);
        return; // one engine per window is enough
    }
    for (QQuickItem *c : item->childItems()) {
        const qsizetype before = out.size();
        collectEngines(c, out);
        if (out.size() > before)
            return;
    }
}
} // namespace

TimeZoneWatcher::TimeZoneWatcher(const QDBusConnection &system, const QString &localtimePath, QObject *parent)
    : QObject(parent), m_bus(system), m_localtime(localtimePath)
{
    m_backend = (m_bus.isConnected() || !m_localtime.isEmpty()) ? QStringLiteral("system") : QStringLiteral("mock");
    m_zone = zoneFromLink(m_localtime);
    m_debounce.setSingleShot(true);
    m_debounce.setInterval(200);
    connect(&m_debounce, &QTimer::timeout, this, &TimeZoneWatcher::recheckLink);
    if (m_bus.isConnected())
        DBusSignal::connect(m_bus, kTd, kTdPath, kProps, QStringLiteral("PropertiesChanged"), this,
                            SLOT(onPropertiesChanged(QDBusMessage)));
    if (!m_localtime.isEmpty()) {
        // A link that is replaced (the usual way) changes the directory, not the old inode.
        m_files = new QFileSystemWatcher(this);
        m_files->addPath(QFileInfo(m_localtime).absolutePath());
        m_files->addPath(m_localtime);
        connect(m_files, &QFileSystemWatcher::directoryChanged, this, [this] { m_debounce.start(); });
        connect(m_files, &QFileSystemWatcher::fileChanged, this, [this] {
            if (!m_files->files().contains(m_localtime))
                m_files->addPath(m_localtime); // re-arm after the link was replaced
            m_debounce.start();
        });
    }
}

TimeZoneWatcher *TimeZoneWatcher::instance()
{
    static TimeZoneWatcher *s = [] {
        const bool mock = Session::instance()->mock();
        const QDBusConnection bus = mock ? QDBusConnection(QString())
                                         : SysBus::connection(SysBus::System, QStringLiteral("timezone"));
        auto *w = new TimeZoneWatcher(bus, mock ? QString() : kLocaltime, nullptr);
        Registry::instance()->registerObject(QStringLiteral("TimeZoneWatcher"), w);
        return w;
    }();
    return s;
}

TimeZoneWatcher *TimeZoneWatcher::create(QQmlEngine *engine, QJSEngine *)
{
    auto *s = instance();
    QQmlEngine::setObjectOwnership(s, QQmlEngine::CppOwnership);
    s->addEngine(engine);
    return s;
}

void TimeZoneWatcher::addEngine(QQmlEngine *engine)
{
    if (engine && !m_extra.contains(engine))
        m_extra.append(engine);
}

QString TimeZoneWatcher::zoneFromLink(const QString &path)
{
    if (path.isEmpty())
        return {};
    const QString target = QFileInfo(path).symLinkTarget();
    static const QString marker = QStringLiteral("zoneinfo/");
    const qsizetype i = target.lastIndexOf(marker);
    return i < 0 ? QString() : target.mid(i + marker.size());
}

bool TimeZoneWatcher::primeEnvironment(const QString &localtimePath)
{
    if (qEnvironmentVariableIsSet("TZ"))
        return false;
    const QString zone = zoneFromLink(localtimePath);
    if (zone.isEmpty())
        return false;
    qputenv("TZ", (QLatin1Char(':') + zone).toUtf8());
    tzset();
    return true;
}

void TimeZoneWatcher::recheckLink()
{
    const QString z = zoneFromLink(m_localtime);
    if (!z.isEmpty())
        apply(z);
}

void TimeZoneWatcher::onPropertiesChanged(const QDBusMessage &msg)
{
    const QVariantList a = msg.arguments();
    if (a.size() < 3 || a[0].toString() != kTd)
        return;
    const QVariantMap changed = qdbus_cast<QVariantMap>(a[1]);
    if (changed.contains(QStringLiteral("Timezone"))) {
        apply(changed.value(QStringLiteral("Timezone")).toString());
        return;
    }
    if (!a[2].toStringList().contains(QStringLiteral("Timezone")))
        return;
    QDBusMessage m = QDBusMessage::createMethodCall(kTd, kTdPath, kProps, QStringLiteral("Get"));
    m.setArguments({kTd, QStringLiteral("Timezone")});
    auto *w = new QDBusPendingCallWatcher(m_bus.asyncCall(m, 5000), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *call) {
        call->deleteLater();
        const QDBusMessage r = call->reply();
        if (r.type() == QDBusMessage::ReplyMessage && !r.arguments().isEmpty())
            apply(r.arguments().constFirst().value<QDBusVariant>().variant().toString());
    });
}

QList<QQmlEngine *> TimeZoneWatcher::engines() const
{
    QList<QQmlEngine *> out;
    for (const QPointer<QQmlEngine> &e : m_extra)
        if (e)
            out.append(e);
    for (QWindow *w : QGuiApplication::allWindows())
        if (auto *qw = qobject_cast<QQuickWindow *>(w))
            collectEngines(qw->contentItem(), out);
    return out;
}

bool TimeZoneWatcher::apply(const QString &zone)
{
    if (zone.isEmpty() || zone == m_zone)
        return false;
    m_zone = zone;
    qputenv("TZ", (QLatin1Char(':') + zone).toUtf8());
    tzset();
    updateEngines();
    qInfo().noquote() << "services: time zone is now" << zone;
    Q_EMIT zoneChanged();
    return true;
}

void TimeZoneWatcher::updateEngines()
{
    for (QQmlEngine *e : engines()) {
        // The JS engine caches the local time offset; the next Date is wrong until told.
        e->evaluate(QStringLiteral("Date.timeZoneUpdated()"));
        if (QObject *clock = e->singletonInstance<QObject *>(QStringLiteral("Tessera.Core"), QStringLiteral("Clock")))
            QMetaObject::invokeMethod(clock, "refresh");
    }
}
