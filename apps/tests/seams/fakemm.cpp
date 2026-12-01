// SPDX-License-Identifier: GPL-3.0-or-later
// Helper for seam.calls: a fake ModemManager as a process of its own (ModemManagerQt asks the
// daemon with blocking calls, so the fake cannot share the clients' thread). It sits on the bus
// named by DBUS_SYSTEM_BUS_ADDRESS and is driven over stdin; callaudiod sits on the session bus
// (DBUS_SESSION_BUS_ADDRESS, the same daemon in the test).
//
//   ring <n> <number>      a call Call/<n> starts ringing (incoming)
//   state <n> <MM state>   the call changes state (4 = active, 7 = terminated ...)
//   drop <n>               ModemManager deletes the call object
//   calls                  prints the number of call objects
//   log                    prints what the clients asked, one line, ';' separated
//   quit
// stdout: "ready" after the service is registered; every command answers one line.
#include <QCoreApplication>
#include <QDBusMetaType>
#include <QSocketNotifier>
#include <QTextStream>

#include "fakemodemmanager.h"

#include <cstdio>

// callaudiod (org.mobian_project.CallAudio): the methods the shell and the Phone app call, with the
// state properties the shell reads back.
class FakeCallAudio : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.mobian_project.CallAudio")
    Q_PROPERTY(uint Mode READ mode)
    Q_PROPERTY(uint SpeakerState READ speaker)
    Q_PROPERTY(uint MicState READ mic)
public:
    uint mode() const { return m_mode; }
    uint speaker() const { return m_speaker; }
    uint mic() const { return m_mic; }
public Q_SLOTS:
    bool SelectMode(uint mode) { m_mode = mode; return true; }
    bool EnableSpeaker(bool on) { m_speaker = on ? 1 : 0; return true; }
    bool MuteMic(bool on) { m_mic = on ? 0 : 1; return true; }   // MicState 1: microphone on
private:
    uint m_mode = 0, m_speaker = 0, m_mic = 1;
};

static void reply(const QString &line)
{
    const QByteArray b = line.toUtf8() + '\n';
    std::fwrite(b.constData(), 1, size_t(b.size()), stdout);
    std::fflush(stdout);
}

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    qDBusRegisterMetaType<MmIfaceMap>();
    qDBusRegisterMetaType<MmObjectMap>();
    qDBusRegisterMetaType<QMap<uint, uint>>();
    qDBusRegisterMetaType<QList<QDBusObjectPath>>();
    const QString addr = qEnvironmentVariable("DBUS_SYSTEM_BUS_ADDRESS");
    FakeModemManager mm(addr);
    if (!mm.registerService())
        return 3;
    FakeCallAudio audio;
    QDBusConnection callaudiod = QDBusConnection::connectToBus(qEnvironmentVariable("DBUS_SESSION_BUS_ADDRESS"), QStringLiteral("callaudiod"));
    callaudiod.registerObject(QStringLiteral("/org/mobian_project/CallAudio"), &audio,
                              QDBusConnection::ExportAllSlots | QDBusConnection::ExportAllProperties);
    callaudiod.registerService(QStringLiteral("org.mobian_project.CallAudio"));
    reply(QStringLiteral("ready"));

    auto path = [](const QString &n) { return QStringLiteral("/org/freedesktop/ModemManager1/Call/") + n; };
    QSocketNotifier in(0, QSocketNotifier::Read);
    QTextStream stdinStream(stdin);
    QObject::connect(&in, &QSocketNotifier::activated, &app, [&] {
        const QString line = stdinStream.readLine();
        if (line.isNull()) {
            app.quit();
            return;
        }
        const QStringList w = line.split(QLatin1Char(' '));
        const QString cmd = w.value(0);
        if (cmd == QLatin1String("ring")) {
            mm.addCall(path(w.value(1)), {{QStringLiteral("State"), int(3)}, {QStringLiteral("Direction"), int(1)},
                                          {QStringLiteral("Number"), w.value(2)}});
            reply(QStringLiteral("ok"));
        } else if (cmd == QLatin1String("state")) {
            mm.change(path(w.value(1)), QStringLiteral("org.freedesktop.ModemManager1.Call"),
                      {{QStringLiteral("State"), w.value(2).toInt()}});
            reply(QStringLiteral("ok"));
        } else if (cmd == QLatin1String("drop")) {
            mm.dropCall(path(w.value(1)));
            reply(QStringLiteral("ok"));
        } else if (cmd == QLatin1String("calls")) {
            reply(QString::number(mm.calls.size()));
        } else if (cmd == QLatin1String("log")) {
            reply(mm.log.join(QLatin1Char(';')));
        } else if (cmd == QLatin1String("quit")) {
            app.quit();
        }
    });
    return app.exec();
}

#include "fakemm.moc"
