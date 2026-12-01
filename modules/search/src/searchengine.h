// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QHash>
#include <QObject>
#include <QUrl>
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
    Q_PROPERTY(QStringList recents READ recents NOTIFY recentsChanged)
    Q_PROPERTY(bool settingsAvailable READ settingsAvailable NOTIFY settingsAvailableChanged)
    Q_PROPERTY(QString webUrlTemplate MEMBER m_webUrlTemplate NOTIFY webUrlTemplateChanged)

public:
    static SearchEngine *instance();
    static SearchEngine *create(QQmlEngine *, QJSEngine *);

    QString contactsBackend() const { return m_contactsBackend; }
    QString lastAction() const { return m_lastAction; }
    QStringList recents() const { return m_recents; }
    bool settingsAvailable() const { return m_settingsAvailable; }

    // { query, topHit (map or null), sections: [{ id, title, items: [row] }] }
    // The top hit is not repeated inside its section.
    Q_INVOKABLE QVariantMap search(const QString &query);
    // Suggested apps for an empty query (overlays spec 9.4): highest suggestionScore first,
    // ties alphabetical; apps without history follow in dock order, then alphabetical.
    Q_INVOKABLE QVariantList suggestions(int limit = 8);
    // sum over launches in the last 14 days of 0.5^(age_days / 3), +1 when the app was
    // launched within +-1 h of the current time of day on 3 or more earlier days.
    Q_INVOKABLE double suggestionScore(const QString &appId, qint64 nowMs = 0) const;
    // Test hook / history import: record a launch of `appId` at `msSinceEpoch`.
    Q_INVOKABLE void noteLaunchAt(const QString &appId, qint64 msSinceEpoch);
    // Rows a section shows before "Show More" (spec 9.5).
    Q_INVOKABLE static int sectionLimit(const QString &sectionId);
    // Launch/open a row. Apps count as a launch. Returns false if nothing was started.
    Q_INVOKABLE bool activate(const QVariantMap &row);
    // Start the scheme handler (xdg-open) with the child environment, not the compositor's. Ignores mock mode.
    static bool openExternal(const QUrl &url);
    Q_INVOKABLE int launchCount(const QString &appId) const { return m_launches.value(appId); }
    Q_INVOKABLE void resetLaunchCounts();
    // Settings rows shown in the idle state (empty when no settings handler exists).
    Q_INVOKABLE QVariantList quickSettings(int limit = 3);
    // Remember a query that led to an opened result (most recent first, deduplicated).
    Q_INVOKABLE void noteQuery(const QString &query);
    Q_INVOKABLE void clearRecents();
    // Called when search opens: re-reads contacts if the vCard directories changed
    // and re-checks whether a tessera-settings: handler is installed.
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void setSettingsAvailable(bool available);   // test hook
    // Test hook: replaces the contact list (name, number).
    Q_INVOKABLE void setContacts(const QVariantList &contacts);

Q_SIGNALS:
    void lastActionChanged();
    void webUrlTemplateChanged();
    void recentsChanged();
    void settingsAvailableChanged();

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
    QHash<QString, QList<qint64>> m_launchTimes;   // ms since epoch, last 14 days
    QStringList m_recents;
    bool m_settingsAvailable = true;
    bool m_contactsOverridden = false;
    qint64 m_contactsStamp = 0;
    qint64 contactsStamp() const;
    bool detectSettingsHandler() const;
    QString m_contactsBackend = QStringLiteral("none");
    QString m_lastAction;
    QString m_webUrlTemplate = QStringLiteral("https://duckduckgo.com/?q=%1");
};
