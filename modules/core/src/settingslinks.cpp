// SPDX-License-Identifier: GPL-3.0-or-later
#include "settingslinks.h"

#include "session.h"

#include <QDesktopServices>
#include <QJSEngine>
#include <QMetaMethod>
#include <QRegularExpression>

SettingsLinks *SettingsLinks::instance()
{
    static SettingsLinks *s = new SettingsLinks;
    return s;
}

SettingsLinks *SettingsLinks::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

SettingsLinks::SettingsLinks(QObject *parent)
    : QObject(parent)
{
}

QStringList SettingsLinks::panels() const
{
    return {QStringLiteral("wifi"),     QStringLiteral("bluetooth"),     QStringLiteral("mobile"),
            QStringLiteral("display"),  QStringLiteral("wallpaper"),     QStringLiteral("sound"),
            QStringLiteral("notifications"), QStringLiteral("battery"),  QStringLiteral("privacy"),
            QStringLiteral("storage"),  QStringLiteral("language"),      QStringLiteral("datetime"),
            QStringLiteral("about")};
}

bool SettingsLinks::isPanel(const QString &panel) const
{
    return panels().contains(panel);
}

QString SettingsLinks::url(const QString &panel) const
{
    return isPanel(panel) ? scheme() + QLatin1Char(':') + panel : QString();
}

QString SettingsLinks::panelOf(const QString &url) const
{
    const QUrl u(url.trimmed());
    if (!u.isValid() || u.scheme().compare(scheme(), Qt::CaseInsensitive) != 0)
        return {};
    QString p = url.trimmed().mid(scheme().size() + 1);
    while (p.startsWith(QLatin1Char('/')))
        p.remove(0, 1);
    p = p.section(QRegularExpression(QStringLiteral("[?#/]")), 0, 0).toLower();
    return isPanel(p) ? p : QString();
}

bool SettingsLinks::open(const QString &panelOrUrl)
{
    const QString panel = isPanel(panelOrUrl) ? panelOrUrl : panelOf(panelOrUrl);
    if (panel.isEmpty())
        return false;
    m_lastPanel = panel;
    if (isSignalConnected(QMetaMethod::fromSignal(&SettingsLinks::panelRequested))) {
        Q_EMIT panelRequested(panel);
        return true;
    }
    Q_EMIT panelRequested(panel);
    if (Session::instance()->mock())
        return true;
    return QDesktopServices::openUrl(QUrl(url(panel)));
}
