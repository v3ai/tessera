// SPDX-License-Identifier: GPL-3.0-or-later
// Helper for seam.notifications: the shell's notification server (the real NotificationStore, on
// the session bus named by DBUS_SESSION_BUS_ADDRESS) as a process of its own, controlled over
// stdin / stdout so a test can post from apps and look at what the shell stored.
//
//   stdin  "list"          -> one JSON line: [{id, appId, appName, summary, body, category, urgency, actions:[keys]}]
//          "badges"        -> one JSON line: {appId: count}   (what the home screen draws)
//          "activate <id>" -> the user taps notification <id> (default action), prints "ok"
//          "quit"
//   stdout "ready" once org.freedesktop.Notifications is ours.
#include <QCoreApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSocketNotifier>
#include <QTextStream>

#include "notificationmodel.h"
#include "notificationstore.h"

#include <cstdio>

static void reply(const QByteArray &line)
{
    std::fwrite(line.constData(), 1, size_t(line.size()), stdout);
    std::fputc('\n', stdout);
    std::fflush(stdout);
}

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    NotificationStore *store = NotificationStore::instance();
    if (store->backend() != QLatin1String("dbus"))
        return 3;
    reply("ready");

    QSocketNotifier in(0, QSocketNotifier::Read);
    QTextStream stdinStream(stdin);
    QObject::connect(&in, &QSocketNotifier::activated, &app, [&] {
        const QString line = stdinStream.readLine();
        if (line.isNull()) {
            app.quit();
            return;
        }
        const QStringList w = line.split(QLatin1Char(' '));
        if (w.value(0) == QLatin1String("list")) {
            QJsonArray out;
            for (const Notification &n : store->model()->items()) {
                QJsonArray acts;
                for (const QVariant &a : n.actions)
                    acts.append(a.toMap().value(QStringLiteral("key")).toString());
                out.append(QJsonObject{{QStringLiteral("id"), int(n.id)}, {QStringLiteral("appId"), n.appId},
                                       {QStringLiteral("appName"), n.appName}, {QStringLiteral("summary"), n.summary},
                                       {QStringLiteral("body"), n.body}, {QStringLiteral("category"), n.category},
                                       {QStringLiteral("urgency"), n.urgency}, {QStringLiteral("actions"), acts}});
            }
            reply(QJsonDocument(out).toJson(QJsonDocument::Compact));
        } else if (w.value(0) == QLatin1String("badges")) {
            reply(QJsonDocument(QJsonObject::fromVariantMap(store->badges())).toJson(QJsonDocument::Compact));
        } else if (w.value(0) == QLatin1String("activate")) {
            store->activate(w.value(1).toInt());
            reply("ok");
        } else if (w.value(0) == QLatin1String("quit")) {
            app.quit();
        }
    });
    return app.exec();
}
