// SPDX-License-Identifier: GPL-3.0-or-later
// Idle cost of the system backends: sensor reports, D-Bus traffic, timers and child
// processes that wake the shell (and the sensor hub, PipeWire, ...) while nothing on
// screen changes. On the phone every wakeup of tessera can also cost a full frame of
// the shell, so "nothing to show" must mean "nothing runs".
//
// Each test prints its numbers as "idle: <what> = <n>" (the before/after table in
// packaging/pmos/README.md, "Device tuning", comes from these lines).
#include <QDBusObjectPath>
#include <QFile>
#include <QProcess>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>
#include <QTimer>

#include "audio.h"
#include "battery.h"
#include "display.h"
#include "fakedbusobject.h"
#include "media.h"
#include "rotation.h"
#include "shellstate.h"

namespace {
const QString kSensor = QStringLiteral("net.hadess.SensorProxy");
const QString kSensorPath = QStringLiteral("/net/hadess/SensorProxy");
const QString kMprisPath = QStringLiteral("/org/mpris/MediaPlayer2");
const QString kMprisPlayer = QStringLiteral("org.mpris.MediaPlayer2.Player");
const QString kMprisRoot = QStringLiteral("org.mpris.MediaPlayer2");

void writeFile(const QString &path, const QByteArray &data)
{
    QDir().mkpath(QFileInfo(path).absolutePath());
    QFile f(path);
    QVERIFY(f.open(QIODevice::WriteOnly | QIODevice::Truncate));
    f.write(data);
}

QString readFile(const QString &path)
{
    QFile f(path);
    return f.open(QIODevice::ReadOnly) ? QString::fromUtf8(f.readAll()) : QString();
}

void setScreenOn(bool on)
{
    ShellState::instance()->setProperty("screenOn", on);
}

// Running timers that repeat, or one-shots still pending after the backends settled.
QStringList runningTimers()
{
    QStringList out;
    const QList<QPair<const char *, QObject *>> owners = {
        {"Display", DisplayService::instance()}, {"Media", Media::instance()}, {"Rotation", Rotation::instance()},
        {"Audio", Audio::instance()},            {"Battery", Battery::instance()}};
    for (const auto &o : owners) {
        const QList<QTimer *> timers = o.second->findChildren<QTimer *>();
        for (QTimer *t : timers)
            if (t->isActive())
                out << QStringLiteral("%1 timer %2 ms%3").arg(QLatin1String(o.first)).arg(t->interval())
                           .arg(t->isSingleShot() ? QString() : QStringLiteral(" (repeating)"));
    }
    return out;
}
} // namespace

// iio-sensor-proxy reports a sensor only while some client holds a claim on it.
// This fake does the same, at 20 reports per second per claimed sensor.
class FakeSensorProxy : public FakeObject
{
public:
    FakeSensorProxy(const QString &address)
        : FakeObject(kSensor, kSensorPath, address)
    {
        init(kSensor, {{"HasAmbientLight", true},
                       {"LightLevel", 100.0},
                       {"LightLevelUnit", "lux"},
                       {"HasAccelerometer", true},
                       {"AccelerometerOrientation", "normal"}});
        m_onCall = [this](const QDBusMessage &m) {
            if (m.member() == QLatin1String("ClaimLight"))
                ++light;
            else if (m.member() == QLatin1String("ReleaseLight"))
                --light;
            else if (m.member() == QLatin1String("ClaimAccelerometer"))
                ++accel;
            else if (m.member() == QLatin1String("ReleaseAccelerometer"))
                --accel;
        };
        m_tick.setInterval(50);
        QObject::connect(&m_tick, &QTimer::timeout, [this] {
            ++m_phase;
            if (light > 0) {
                setProps(kSensor, {{"LightLevel", m_phase % 2 ? 101.0 : 100.0}});
                ++reports;
            }
            if (accel > 0 && reportAccel) {
                // "undefined" (face up/down) never rotates the shell: only the traffic counts.
                setProps(kSensor, {{"AccelerometerOrientation", m_phase % 2 ? "undefined" : "normal"}});
                ++reports;
            }
        });
        m_tick.start();
    }
    int light = 0, accel = 0;  // claims held
    int reports = 0;           // PropertiesChanged signals sent to clients
    bool reportAccel = true;   // false: the posture changes only when the test says so

private:
    QTimer m_tick;
    int m_phase = 0;
};

class TestIdleWakeups : public QObject
{
    Q_OBJECT
    QProcess m_daemon;
    QString m_address;
    QTemporaryDir m_tmp;

    QString path(const QString &rel) const { return m_tmp.path() + QLatin1Char('/') + rel; }

private Q_SLOTS:
    void initTestCase()
    {
        QVERIFY(m_tmp.isValid());
        m_daemon.start(QStringLiteral("dbus-daemon"),
                       {QStringLiteral("--session"), QStringLiteral("--nofork"), QStringLiteral("--print-address=1"),
                        QStringLiteral("--address=unix:tmpdir=/tmp")});
        if (!m_daemon.waitForStarted() || !m_daemon.waitForReadyRead(5000))
            QSKIP("dbus-daemon not available");
        m_address = QString::fromUtf8(m_daemon.readLine()).trimmed();
        QVERIFY(m_address.startsWith(QLatin1String("unix:")));
        qputenv("TESSERA_SYSTEM_BUS", m_address.toUtf8());
        qputenv("TESSERA_SESSION_BUS", m_address.toUtf8());
        qputenv("TESSERA_SYSFS_ROOT", path(QStringLiteral("sys")).toUtf8());
        writeFile(path(QStringLiteral("sys/class/backlight/panel/max_brightness")), "200\n");
        writeFile(path(QStringLiteral("sys/class/backlight/panel/brightness")), "100\n");
        writeFile(path(QStringLiteral("sys/class/backlight/panel/type")), "raw\n");
        ShellState::instance()->setProperty("rotationLocked", false);
        setScreenOn(true);
    }

    void cleanupTestCase()
    {
        setScreenOn(true);
        m_daemon.terminate();
        m_daemon.waitForFinished(3000);
    }

    void init() { setScreenOn(true); }

    // Light (auto-brightness) and accelerometer (rotation): claimed while the screen is
    // on, released while it is off, claimed again on wake.
    void sensorsAreReleasedWhileTheScreenIsOff()
    {
        FakeSensorProxy proxy(m_address);
        QVERIFY(proxy.start());
        DisplayService *d = DisplayService::instance();
        Rotation *r = Rotation::instance();
        d->startReal();
        r->startReal();
        d->setAutoBrightness(true);
        QTRY_COMPARE(proxy.light, 1);
        QTRY_COMPARE(proxy.accel, 1);

        QTest::qWait(300);
        proxy.reports = 0;
        QTest::qWait(1000);
        qInfo("idle: sensor reports/s, screen on = %d", proxy.reports);

        setScreenOn(false);
        QTest::qWait(300);   // a report already on the wire may still land
        proxy.reports = 0;
        QTest::qWait(2000);
        qInfo("idle: sensor reports/s, screen off = %.1f", proxy.reports / 2.0);
        QCOMPARE(proxy.light, 0);
        QCOMPARE(proxy.accel, 0);
        QCOMPARE(proxy.reports, 0);

        // Wake: both claimed again, rotation follows the posture it reports now.
        setScreenOn(true);
        QTRY_COMPARE(proxy.light, 1);
        QTRY_COMPARE(proxy.accel, 1);
        proxy.reportAccel = false;
        proxy.setProps(kSensor, {{"AccelerometerOrientation", "left-up"}});
        QTRY_COMPARE(r->property("orientation").toInt(), 270);
        ShellState::instance()->setProperty("orientation", 0);
        d->setAutoBrightness(false);
        QTRY_COMPARE(proxy.light, 0);
    }

    // The elapsed/remaining labels change once a second: the local clock ticks at the
    // next whole second of the track, not four times a second, and not while the
    // screen is off (every tick re-renders the shell).
    void mediaPositionTicksOncePerSecondAndNeverWhileTheScreenIsOff()
    {
        FakeObject player(QStringLiteral("org.mpris.MediaPlayer2.idle"), kMprisPath, m_address);
        player.init(kMprisPlayer, {{"PlaybackStatus", "Playing"},
                                   {"Metadata", QVariantMap{{"xesam:title", "Song"},
                                                            {"mpris:length", qlonglong(200000000)},
                                                            {"mpris:trackid", QVariant::fromValue(QDBusObjectPath("/t/1"))}}},
                                   {"Position", qlonglong(5300000)}});
        player.init(kMprisRoot, {{"Identity", "Idle Player"}});
        QVERIFY(player.start());
        Media *m = Media::instance();
        m->startReal();
        QTRY_VERIFY(m->property("playing").toBool());
        QTRY_VERIFY(m->property("position").toDouble() >= 5.3);

        QSignalSpy spy(m, &Media::positionChanged);
        QTest::qWait(3000);
        qInfo("idle: Media.position changes/s while playing, screen on = %.1f", spy.count() / 3.0);
        QVERIFY2(spy.count() >= 2 && spy.count() <= 6, qPrintable(QString::number(spy.count())));
        // The position keeps up with the wall clock (5.3 s + ~3.x s, one tick of slack).
        QVERIFY(m->property("position").toDouble() > 7.2);

        setScreenOn(false);
        QTest::qWait(200);
        spy.clear();
        QTest::qWait(2000);
        qInfo("idle: Media.position changes/s while playing, screen off = %.1f", spy.count() / 2.0);
        QCOMPARE(spy.count(), 0);

        // Wake: the player's own position is fetched again.
        player.m_props[kMprisPlayer].insert(QStringLiteral("Position"), qlonglong(30000000));
        setScreenOn(true);
        QTRY_VERIFY(m->property("position").toDouble() >= 30.0);
        QVERIFY(m->property("position").toDouble() < 32.0);
        player.stop();
        QTRY_VERIFY(!m->property("hasPlayer").toBool());
    }

    // Nothing in the backends runs on a timer while the screen is off, even with a
    // player playing and auto-brightness on.
    void noTimersRunWhileTheScreenIsOff()
    {
        FakeSensorProxy proxy(m_address);
        QVERIFY(proxy.start());
        FakeObject player(QStringLiteral("org.mpris.MediaPlayer2.timers"), kMprisPath, m_address);
        player.init(kMprisPlayer, {{"PlaybackStatus", "Playing"}, {"Position", qlonglong(1000000)},
                                   {"Metadata", QVariantMap{{"mpris:length", qlonglong(100000000)}}}});
        QVERIFY(player.start());
        DisplayService::instance()->startReal();
        Rotation::instance()->startReal();
        Media::instance()->startReal();
        DisplayService::instance()->setAutoBrightness(true);
        QTRY_VERIFY(Media::instance()->property("playing").toBool());

        setScreenOn(false);
        QTest::qWait(1500);   // debounces and glides end
        const QStringList busy = runningTimers();
        qInfo("idle: timers running with the screen off = %d (%s)", int(busy.size()),
              qPrintable(busy.join(QStringLiteral("; "))));
        QVERIFY2(busy.isEmpty(), qPrintable(busy.join(QStringLiteral("; "))));

        setScreenOn(true);
        DisplayService::instance()->setAutoBrightness(false);
        player.stop();
        QTRY_VERIFY(!Media::instance()->property("hasPlayer").toBool());
    }

    void audioEventFilter()
    {
        QVERIFY(Audio::subscribeEventMatters(QStringLiteral("Event 'change' on sink #47\n")));
        QVERIFY(Audio::subscribeEventMatters(QStringLiteral("Event 'change' on server #-1\n")));
        QVERIFY(Audio::subscribeEventMatters(
            QStringLiteral("Event 'new' on sink-input #3\nEvent 'change' on sink #47\n")));
        QVERIFY(!Audio::subscribeEventMatters(QStringLiteral("Event 'change' on sink-input #12\n")));
        QVERIFY(!Audio::subscribeEventMatters(QStringLiteral("Event 'remove' on sink-input #12\n")));
        QVERIFY(!Audio::subscribeEventMatters(QStringLiteral("Event 'new' on client #5\n")));
        QVERIFY(!Audio::subscribeEventMatters(QStringLiteral("Event 'change' on source-output #9\n")));
        QVERIFY(!Audio::subscribeEventMatters(QStringLiteral("Event 'change' on source #2\n")));
        QVERIFY(!Audio::subscribeEventMatters(QString()));
    }

    // Streams starting, stopping and changing (a notification sound, a player) never
    // re-read the output volume: each re-read spawns two wpctl processes.
    void audioIgnoresStreamTraffic()
    {
        const QString log = path(QStringLiteral("wpctl-log"));
        writeFile(log, "");
        const QString wp = path(QStringLiteral("wpctl"));
        writeFile(wp, QStringLiteral(
            "#!/bin/sh\necho \"$1\" >> %1\n"
            "case \"$1\" in\n"
            "get-volume) echo 'Volume: 0.40' ;;\n"
            "status) echo 'Audio'; echo ' ├─ Sinks:'; echo ' │  *   47. Speaker   [vol: 0.40]'; echo ' ├─ Sources:' ;;\n"
            "esac\n").arg(log).toUtf8());
        QFile::setPermissions(wp, QFile::permissions(wp) | QFile::ExeUser);
        // `pactl subscribe` during a few seconds of playback and two notification sounds:
        // stream and client traffic, then (after the go file appears) one real sink change.
        const QString go = path(QStringLiteral("pactl-go"));
        const QString pa = path(QStringLiteral("pactl"));
        writeFile(pa, QStringLiteral(
            "#!/bin/sh\n"
            "i=0\n"
            "while [ $i -lt 40 ]; do\n"
            "  echo \"Event 'change' on sink-input #12\"\n"
            "  [ $((i % 10)) = 0 ] && { echo \"Event 'new' on client #$i\"; echo \"Event 'new' on sink-input #$i\"; }\n"
            "  [ $((i % 10)) = 5 ] && echo \"Event 'remove' on sink-input #$((i - 5))\"\n"
            "  sleep 0.05\n"
            "  i=$((i + 1))\n"
            "done\n"
            "while [ ! -e %1 ]; do sleep 0.05; done\n"
            "echo \"Event 'change' on sink #47\"\n"
            "sleep 30\n").arg(go).toUtf8());
        QFile::setPermissions(pa, QFile::permissions(pa) | QFile::ExeUser);
        qputenv("TESSERA_WPCTL", wp.toUtf8());
        qputenv("TESSERA_PACTL", pa.toUtf8());

        Audio *a = Audio::instance();
        a->startReal();
        QCOMPARE(a->backend(), QStringLiteral("wpctl"));
        QTRY_COMPARE(a->volume(), 0.4);
        QTRY_COMPARE(readFile(log).count(QLatin1Char('\n')), 2);   // the initial refresh
        QTest::qWait(3000);                                        // 2 s of stream traffic
        const int spawned = readFile(log).count(QLatin1Char('\n')) - 2;
        qInfo("idle: wpctl processes spawned for 2 s of stream traffic = %d", spawned);
        QCOMPARE(spawned, 0);

        // A change of the sink itself (volume keys of a headset, another app) is followed.
        writeFile(go, "");
        QTRY_COMPARE_WITH_TIMEOUT(readFile(log).count(QLatin1Char('\n')), 4, 3000);

        qputenv("TESSERA_WPCTL", "");
        qputenv("TESSERA_PACTL", "");
        const QByteArray oldPath = qgetenv("PATH");
        qputenv("PATH", "/nonexistent");
        a->startReal();   // backend none: tears the fake watcher down
        qputenv("PATH", oldPath);
    }
};

QTEST_GUILESS_MAIN(TestIdleWakeups)
#include "tst_idlewakeups.moc"
