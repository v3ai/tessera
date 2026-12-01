// SPDX-License-Identifier: GPL-3.0-or-later
#include "appcatalog.h"

#include "common.h"
#include "prefsstore.h"

#include <QDir>
#include <QFile>
#include <QHash>
#include <QLocale>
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

// A plain key=value reader for the [Desktop Entry] group. QSettings would split "Name=Foo, Bar" into a
// list (its INI format treats commas as separators) and the name would come back empty.
QHash<QString, QString> AppCatalog::parseDesktopEntry(const QString &path)
{
    QHash<QString, QString> out;
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text))
        return out;
    bool inEntry = false;
    while (!f.atEnd()) {
        const QString line = QString::fromUtf8(f.readLine()).trimmed();
        if (line.isEmpty() || line.startsWith(QLatin1Char('#')))
            continue;
        if (line.startsWith(QLatin1Char('['))) {
            inEntry = line == QLatin1String("[Desktop Entry]");
            continue;
        }
        const int eq = line.indexOf(QLatin1Char('='));
        if (!inEntry || eq <= 0)
            continue;
        const QString key = line.left(eq).trimmed();
        if (!out.contains(key))
            out.insert(key, line.mid(eq + 1).trimmed());
    }
    return out;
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
            const QHash<QString, QString> e = parseDesktopEntry(d.filePath(fn));
            if (e.value(QStringLiteral("Type")) != QLatin1String("Application") || e.value(QStringLiteral("NoDisplay")) == QLatin1String("true")
                || e.value(QStringLiteral("Hidden")) == QLatin1String("true"))
                continue;
            // Name[de_DE], then Name[de], then Name
            const QString loc = QLocale().name();
            QString name = e.value(QStringLiteral("Name[") + loc + QLatin1Char(']'));
            if (name.isEmpty())
                name = e.value(QStringLiteral("Name[") + loc.section(QLatin1Char('_'), 0, 0) + QLatin1Char(']'));
            if (name.isEmpty())
                name = e.value(QStringLiteral("Name"));
            if (name.isEmpty())
                continue;
            seen.insert(id);
            const QString icon = e.value(QStringLiteral("Icon"));
            out << QVariantMap{{QStringLiteral("id"), id},
                               {QStringLiteral("name"), name},
                               {QStringLiteral("icon"), QDir::isAbsolutePath(icon) && QFile::exists(icon) ? icon : QString()}};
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
