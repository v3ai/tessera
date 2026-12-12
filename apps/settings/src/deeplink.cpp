// SPDX-License-Identifier: GPL-3.0-or-later
#include "deeplink.h"

#include "common.h"

#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QRegularExpression>

#include <algorithm>
#include <cstdlib>
#include <utility>
#include <unistd.h>

namespace {
const QString kScheme = QStringLiteral("tessera-settings:");
const QString kService = QStringLiteral("org.tessera.Settings");
}

QString DeepLink::panelOf(const QString &in)
{
    QString s = in.trimmed();
    if (isEsimLink(s))
        return QStringLiteral("addesim");
    if (s.startsWith(kScheme, Qt::CaseInsensitive))
        s = s.mid(kScheme.size());
    while (s.startsWith(QLatin1Char('/')))
        s.remove(0, 1);
    s = s.section(QRegularExpression(QStringLiteral("[?#/]")), 0, 0).toLower();
    static const QRegularExpression ok(QStringLiteral("^[a-z0-9-]+$"));
    return ok.match(s).hasMatch() ? s : QString();
}

bool DeepLink::isEsimLink(const QString &url)
{
    return url.startsWith(QLatin1String("lpa:"), Qt::CaseInsensitive) && url.size() <= 1024;
}

QString DeepLink::linkFromArguments(const QStringList &args)
{
    for (const QString &a : args)
        if (a.startsWith(kScheme, Qt::CaseInsensitive) || isEsimLink(a))
            return a;
    return {};
}

QString DeepLink::panelFromArguments(const QStringList &args)
{
    const QString link = linkFromArguments(args);
    return link.isEmpty() ? QString() : panelOf(link);
}

QString DeepLink::takeActivationCode()
{
    return std::exchange(m_activationCode, QString());
}

// Runs while QCoreApplication is being constructed, before any QML is loaded: a second instance started
// with a settings link hands it to the running one and exits without ever building a window.
// (The DeepLink singleton is created lazily, long after the window; this is the early hook.)
static void forwardToRunningInstance()
{
    if (settingsapp::mockMode())
        return;
    const QStringList args = QCoreApplication::arguments();
    const QString panel = DeepLink::panelFromArguments(args);
    if (panel.isEmpty())
        return;
    const auto esim = std::find_if(args.cbegin(), args.cend(), [](const QString &a) { return DeepLink::isEsimLink(a); });
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected() || !bus.interface() || !bus.interface()->isServiceRegistered(kService))
        return;
    QDBusMessage m = QDBusMessage::createMethodCall(kService, QStringLiteral("/"), kService, QStringLiteral("Open"));
    m << (panel == QLatin1String("addesim") && esim != args.cend() ? *esim : kScheme + panel);
    const QDBusMessage reply = bus.call(m, QDBus::Block, 2000);
    if (reply.type() != QDBusMessage::ErrorMessage)
        _exit(0);
}
Q_COREAPP_STARTUP_FUNCTION(forwardToRunningInstance)

DeepLink::DeepLink(QObject *parent)
    : QObject(parent)
{
    m_start = panelFromArguments(QCoreApplication::arguments());
    const QString link = linkFromArguments(QCoreApplication::arguments());
    if (isEsimLink(link))
        m_activationCode = link;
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
        m << (isEsimLink(link) ? link : kScheme + m_start);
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
    if (isEsimLink(urlOrPanel.trimmed()))
        m_activationCode = urlOrPanel.trimmed();
    if (!p.isEmpty())
        Q_EMIT panelRequested(p);
}
