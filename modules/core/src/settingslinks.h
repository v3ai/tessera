// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QStringList>
#include <QUrl>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

// The `tessera-settings:<panel>` deep-link scheme. Search, Control Center and
// notifications open a Settings panel with SettingsLinks.open("bluetooth").
//
// Routing: when something in this process listens to panelRequested (the
// Settings UI, once it lives in the shell) the request is delivered there;
// otherwise the URL goes to the desktop's `x-scheme-handler/tessera-settings`
// handler (QDesktopServices). Under TESSERA_MOCK nothing is launched; the
// request is only recorded in lastPanel.
class SettingsLinks : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QStringList panels READ panels CONSTANT)
    Q_PROPERTY(QString scheme READ scheme CONSTANT)
    Q_PROPERTY(QString lastPanel READ lastPanel NOTIFY panelRequested)

public:
    static SettingsLinks *instance();
    static SettingsLinks *create(QQmlEngine *, QJSEngine *);

    QStringList panels() const;
    QString scheme() const { return QStringLiteral("tessera-settings"); }
    QString lastPanel() const { return m_lastPanel; }

    Q_INVOKABLE bool isPanel(const QString &panel) const;
    // "bluetooth" -> "tessera-settings:bluetooth"; "" for unknown panels.
    Q_INVOKABLE QString url(const QString &panel) const;
    // "tessera-settings:bluetooth" (or ...:/bluetooth, ...://bluetooth) -> "bluetooth"; "" if not a settings link.
    Q_INVOKABLE QString panelOf(const QString &url) const;
    // Open a panel by name or by URL. false = unknown panel or nobody could handle it.
    Q_INVOKABLE bool open(const QString &panelOrUrl);

Q_SIGNALS:
    void panelRequested(const QString &panel);

private:
    explicit SettingsLinks(QObject *parent = nullptr);
    QString m_lastPanel;
};
