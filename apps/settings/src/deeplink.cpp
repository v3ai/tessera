// SPDX-License-Identifier: GPL-3.0-or-later
#include "deeplink.h"

#include "common.h"

#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QRegularExpression>

namespace {
const QString kScheme = QStringLiteral("tessera-settings:");
const QString kService = QStringLiteral("org.tessera.Settings");
}

QString DeepLink::panelOf(const QString &in)
{
    QString s = in.trimmed();
    if (s.startsWith(kScheme, Qt::CaseInsensitive))
        s = s.mid(kScheme.size());
    while (s.startsWith(QLatin1Char('/')))
        s.remove(0, 1);
    s = s.section(QRegularExpression(QStringLiteral("[?#/]")), 0, 0).toLower();
    static const QRegularExpression ok(QStringLiteral("^[a-z0-9-]+$"));
    return ok.match(s).hasMatch() ? s : QString();
}

QString DeepLink::panelFromArguments(const QStringList &args)
{
    for (const QString &a : args)
        if (a.startsWith(kScheme, Qt::CaseInsensitive))
            return panelOf(a);
    return {};
}

DeepLink::DeepLink(QObject *parent)
    : QObject(parent)
{
    m_start = panelFromArguments(QCoreApplication::arguments());
    if (settingsapp::mockMode())
        return;
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected())
        return;
    if (bus.registerService(kService)) {
        bus.registerObject(QStringLiteral("/"), this, QDBusConnection::ExportScriptableSlots);
    } else if (!m_start.isEmpty()) {
        // Someone already runs Settings: hand the link over and let this process go.
        QDBusMessage m = QDBusMessage::createMethodCall(kService, QStringLiteral("/"), kService, QStringLiteral("Open"));
        m << (kScheme + m_start);
        bus.call(m, QDBus::Block, 2000);
        QMetaObject::invokeMethod(QCoreApplication::instance(), &QCoreApplication::quit, Qt::QueuedConnection);
    }
}

void DeepLink::Open(const QString &url)
{
    request(url);
}

void DeepLink::request(const QString &urlOrPanel)
{
    const QString p = panelOf(urlOrPanel);
    if (!p.isEmpty())
        Q_EMIT panelRequested(p);
}
