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
// Routing: panelRequested is always emitted and lastPanel always updated. Then
//  1. an in-process Settings UI that called registerHandler() is considered to
//     have handled it (open() returns true);
//  2. otherwise the app whose .desktop file lists MimeType
//     x-scheme-handler/tessera-settings is started through AppModel with the URL
//     in %u (same environment and tracking as any launch);
//  3. otherwise open() returns false (search can hide its settings rows; see
//     available()). With the mock app list (TESSERA_MOCK) nothing is launched
//     and open() returns true after recording lastPanel.
class SettingsLinks : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QStringList panels READ panels CONSTANT)
    Q_PROPERTY(QString scheme READ scheme CONSTANT)
    Q_PROPERTY(QString lastPanel READ lastPanel NOTIFY lastPanelChanged)
    // True when open() can reach something (an in-process handler, a desktop handler, or the mock).
    Q_PROPERTY(bool available READ available NOTIFY availableChanged)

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
    // An in-process Settings UI announces itself (and connects to panelRequested); pair the calls.
    Q_INVOKABLE void registerHandler();
    Q_INVOKABLE void unregisterHandler();
    bool available() const;

Q_SIGNALS:
    void panelRequested(const QString &panel);
    void lastPanelChanged();
    void availableChanged();

private:
    explicit SettingsLinks(QObject *parent = nullptr);
    QString m_lastPanel;
    int m_handlers = 0;
};
