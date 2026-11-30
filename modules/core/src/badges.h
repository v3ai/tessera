// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QHash>
#include <QObject>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

// Unread counts per app, shared by whoever produces them (the notification
// store) and whoever draws them (home screen, app library, dock) without a
// sibling module dependency. Producers call set(appId, n); readers bind to
// `counts` (a {appId: n} map, only non-zero entries) or call count(appId).
class Badges : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QVariantMap counts READ counts NOTIFY countsChanged)
    Q_PROPERTY(int total READ total NOTIFY countsChanged)

public:
    static Badges *instance();
    static Badges *create(QQmlEngine *, QJSEngine *);

    QVariantMap counts() const;
    int total() const;

    Q_INVOKABLE int count(const QString &appId) const { return m_counts.value(appId, 0); }
    // n <= 0 removes the badge.
    Q_INVOKABLE void set(const QString &appId, int n);
    // Replace everything at once ({appId: n}); one change signal.
    Q_INVOKABLE void setAll(const QVariantMap &counts);
    Q_INVOKABLE void clear();

Q_SIGNALS:
    void countsChanged();

private:
    explicit Badges(QObject *parent = nullptr);
    QHash<QString, int> m_counts;
};
