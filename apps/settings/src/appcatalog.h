// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QHash>
#include <QObject>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

// The apps that can post notifications, and their per-app preferences.
//
// Preferences live in settings.json under the single key "notifications.apps":
//   {"<desktop id>": {"allow": true, "banners": true, "sounds": true}}
// stored whole under one key because desktop ids contain dots (see SettingsStore notes).
class AppCatalog : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QVariantList apps READ apps NOTIFY appsChanged)

public:
    explicit AppCatalog(QObject *parent = nullptr);

    QVariantList apps() const { return m_apps; }

    // {allow, banners, sounds}, each defaulting to true.
    Q_INVOKABLE QVariantMap prefs(const QString &appId, const QVariant &dependency = QVariant()) const;
    Q_INVOKABLE void setPref(const QString &appId, const QString &key, bool value);

    // Scan a directory of .desktop files (visible apps only, this app excluded).
    static QHash<QString, QString> parseDesktopEntry(const QString &path);
    static QVariantList scan(const QStringList &dirs, const QString &exceptId = QString());

Q_SIGNALS:
    void appsChanged();

private:
    QVariantList m_apps;
};
