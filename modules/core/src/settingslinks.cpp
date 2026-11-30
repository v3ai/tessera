// SPDX-License-Identifier: GPL-3.0-or-later
#include "settingslinks.h"

#include "appmodel.h"

#include <QJSEngine>
#include <QRegularExpression>

namespace {
QString handlerMime()
{
    return QStringLiteral("x-scheme-handler/tessera-settings");
}
} // namespace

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

bool SettingsLinks::available() const
{
    AppModel *apps = AppModel::instance();
    return m_handlers > 0 || apps->mock() || !apps->handlerFor(handlerMime()).isEmpty();
}

void SettingsLinks::registerHandler()
{
    const bool was = available();
    ++m_handlers;
    if (available() != was)
        Q_EMIT availableChanged();
}

void SettingsLinks::unregisterHandler()
{
    if (m_handlers <= 0)
        return;
    const bool was = available();
    --m_handlers;
    if (available() != was)
        Q_EMIT availableChanged();
}

bool SettingsLinks::open(const QString &panelOrUrl)
{
    const QString panel = isPanel(panelOrUrl) ? panelOrUrl : panelOf(panelOrUrl);
    if (panel.isEmpty())
        return false;
    if (m_lastPanel != panel) {
        m_lastPanel = panel;
        Q_EMIT lastPanelChanged();
    }
    Q_EMIT panelRequested(panel);
    if (m_handlers > 0)
        return true;
    AppModel *apps = AppModel::instance();
    if (apps->mock())
        return true;
    const QString appId = apps->handlerFor(handlerMime());
    if (appId.isEmpty())
        return false;
    return apps->launchWithUrl(appId, url(panel));
}
