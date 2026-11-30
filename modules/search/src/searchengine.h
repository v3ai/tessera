// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QHash>
#include <QObject>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

// Federated search for the pull-down search: applications (ranked by match and
// launch counts), settings panels (deep links), contacts, a safe calculator and
// unit converter, and a web fallback row.
//
// A result row is a map: { kind, id, title, subtitle, icon, appId, score, action }
// kind: "app" | "setting" | "contact" | "calc" | "web"
class SearchEngine : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString contactsBackend READ contactsBackend CONSTANT)
    Q_PROPERTY(QString lastAction READ lastAction NOTIFY lastActionChanged) // last activated "kind:target" (tests, debugging)
    Q_PROPERTY(QString webUrlTemplate MEMBER m_webUrlTemplate NOTIFY webUrlTemplateChanged)

public:
    static SearchEngine *instance();
    static SearchEngine *create(QQmlEngine *, QJSEngine *);

    QString contactsBackend() const { return m_contactsBackend; }
    QString lastAction() const { return m_lastAction; }

    // { query, topHit (map or null), sections: [{ id, title, items: [row] }] }
    // The top hit is not repeated inside its section.
    Q_INVOKABLE QVariantMap search(const QString &query);
    // Suggested apps for an empty query: most launched first, then defaults.
    Q_INVOKABLE QVariantList suggestions(int limit = 4);
    // Launch/open a row. Apps count as a launch. Returns false if nothing was started.
    Q_INVOKABLE bool activate(const QVariantMap &row);
    Q_INVOKABLE int launchCount(const QString &appId) const { return m_launches.value(appId); }
    Q_INVOKABLE void resetLaunchCounts();
    // Test hook: replaces the contact list (name, number).
    Q_INVOKABLE void setContacts(const QVariantList &contacts);

Q_SIGNALS:
    void lastActionChanged();
    void webUrlTemplateChanged();

private:
    explicit SearchEngine(QObject *parent = nullptr);
    void load();
    void save() const;
    void loadContacts();
    QVariantList appRows(const QString &q, int limit) const;
    QVariantList settingRows(const QString &q) const;
    QVariantList contactRows(const QString &q) const;
    void setLastAction(const QString &a);

    struct Contact { QString name, number; };
    QList<Contact> m_contacts;
    QHash<QString, int> m_launches;
    QString m_contactsBackend = QStringLiteral("none");
    QString m_lastAction;
    QString m_webUrlTemplate = QStringLiteral("https://duckduckgo.com/?q=%1");
};
