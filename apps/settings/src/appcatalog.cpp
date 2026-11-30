// SPDX-License-Identifier: GPL-3.0-or-later
#include "appcatalog.h"

#include "common.h"
#include "prefsstore.h"

#include <QDir>
#include <QJsonObject>
#include <QSettings>
#include <QStandardPaths>
#include <algorithm>

namespace {
const QString kKey = QStringLiteral("notifications.apps");
const QString kSelf = QStringLiteral("org.tessera.Settings");
}

AppCatalog::AppCatalog(QObject *parent)
    : QObject(parent)
{
    if (settingsapp::mockMode()) {
        const QList<QPair<QString, QString>> mock = {
            {QStringLiteral("org.tessera.Calendar"), QStringLiteral("Calendar")}, {QStringLiteral("org.tessera.Camera"), QStringLiteral("Camera")},
            {QStringLiteral("org.tessera.Clock"), QStringLiteral("Clock")},       {QStringLiteral("org.tessera.Mail"), QStringLiteral("Mail")},
            {QStringLiteral("org.tessera.Messages"), QStringLiteral("Messages")}, {QStringLiteral("org.tessera.Notes"), QStringLiteral("Notes")},
            {QStringLiteral("org.tessera.Phone"), QStringLiteral("Phone")},
        };
        for (const auto &m : mock)
            m_apps << QVariantMap{{QStringLiteral("id"), m.first}, {QStringLiteral("name"), m.second}};
        return;
    }
    m_apps = scan(QStandardPaths::standardLocations(QStandardPaths::ApplicationsLocation), kSelf);
}

QVariantList AppCatalog::scan(const QStringList &dirs, const QString &exceptId)
{
    QVariantList out;
    QSet<QString> seen;
    for (const QString &dir : dirs) {
        const QDir d(dir);
        for (const QString &fn : d.entryList({QStringLiteral("*.desktop")}, QDir::Files)) {
            const QString id = fn.left(fn.size() - 8);
            if (id == exceptId || seen.contains(id))
                continue;
            QSettings s(d.filePath(fn), QSettings::IniFormat);
            s.beginGroup(QStringLiteral("Desktop Entry"));
            if (s.value(QStringLiteral("Type")).toString() != QLatin1String("Application") || s.value(QStringLiteral("NoDisplay")).toBool()
                || s.value(QStringLiteral("Hidden")).toBool())
                continue;
            const QString name = s.value(QStringLiteral("Name")).toString();
            if (name.isEmpty())
                continue;
            seen.insert(id);
            out << QVariantMap{{QStringLiteral("id"), id}, {QStringLiteral("name"), name}};
        }
    }
    std::sort(out.begin(), out.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value(QStringLiteral("name")).toString().localeAwareCompare(b.toMap().value(QStringLiteral("name")).toString()) < 0;
    });
    return out;
}

QVariantMap AppCatalog::prefs(const QString &appId, const QVariant &) const
{
    const QVariantMap all = PrefsStore::instance()->value(kKey).toMap();
    const QVariantMap mine = all.value(appId).toMap();
    return {{QStringLiteral("allow"), mine.value(QStringLiteral("allow"), true)},
            {QStringLiteral("banners"), mine.value(QStringLiteral("banners"), true)},
            {QStringLiteral("sounds"), mine.value(QStringLiteral("sounds"), true)}};
}

void AppCatalog::setPref(const QString &appId, const QString &key, bool value)
{
    QVariantMap all = PrefsStore::instance()->value(kKey).toMap();
    QVariantMap mine = prefs(appId);
    mine.insert(key, value);
    all.insert(appId, mine);
    PrefsStore::instance()->setValue(kKey, all);
}
