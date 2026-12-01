// SPDX-License-Identifier: GPL-3.0-or-later
// Battery (UPower), DisplayService (logind + sysfs + sensor proxy), Rotation (sensor
// proxy), Flashlight (sysfs LED), Media (MPRIS) and Audio (wpctl) against fake
// services on a private dbus-daemon and a fake /sys tree.
#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusError>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusVirtualObject>
#include <QDir>
#include <QFile>
#include <QProcess>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

#include <functional>

#include "audio.h"
#include "battery.h"
#include "display.h"
#include "flashlight.h"
#include "media.h"
#include "rotation.h"
#include "shellstate.h"

namespace {
const QString kProps = QStringLiteral("org.freedesktop.DBus.Properties");
const QString kUPower = QStringLiteral("org.freedesktop.UPower");
const QString kUPowerPath = QStringLiteral("/org/freedesktop/UPower/devices/DisplayDevice");
const QString kUPowerDev = QStringLiteral("org.freedesktop.UPower.Device");
const QString kLogind = QStringLiteral("org.freedesktop.login1");
const QString kLogindPath = QStringLiteral("/org/freedesktop/login1/session/auto");
const QString kSensor = QStringLiteral("net.hadess.SensorProxy");
const QString kSensorPath = QStringLiteral("/net/hadess/SensorProxy");
const QString kMprisPath = QStringLiteral("/org/mpris/MediaPlayer2");
const QString kMprisPlayer = QStringLiteral("org.mpris.MediaPlayer2.Player");
const QString kMprisRoot = QStringLiteral("org.mpris.MediaPlayer2");

QtMessageHandler g_prevHandler = nullptr;
// Qt D-Bus name-owner cache can log a benign race when a fake service vanishes
// while a watcher is notified; drop only that message.
void filterHandler(QtMsgType type, const QMessageLogContext &ctx, const QString &msg)
{
    if (msg.contains(QLatin1String("had owner")) && msg.contains(QLatin1String("but we thought it was")))
        return;
    if (g_prevHandler)
        g_prevHandler(type, ctx, msg);
}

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
    return f.open(QIODevice::ReadOnly) ? QString::fromUtf8(f.readAll()).trimmed() : QString();
}
} // namespace

// A tiny D-Bus object: properties per interface, records every other method call.
class FakeObject : public QDBusVirtualObject
{
public:
    struct Call {
        QString iface, member;
        QVariantList args;
    };
    // Each fake owns a private connection to the test bus (like a separate process).
    FakeObject(const QString &service, const QString &path, const QString &address, QObject *parent = nullptr)
        : QDBusVirtualObject(parent), m_service(service), m_path(path),
          m_bus(QDBusConnection::connectToBus(address, service))
    {
    }
    ~FakeObject() override
    {
        m_bus.unregisterObject(m_path);
        m_bus.unregisterService(m_service);
    }
    bool start()
    {
        return m_bus.registerService(m_service) && m_bus.registerVirtualObject(m_path, this, QDBusConnection::SingleNode);
    }
    void stop() { m_bus.unregisterService(m_service); }
    QString introspect(const QString &) const override { return QString(); }
    bool handleMessage(const QDBusMessage &msg, const QDBusConnection &conn) override
    {
        if (msg.interface() == kProps) {
            if (msg.member() == QLatin1String("GetAll")) {
                QDBusMessage r = msg.createReply();
                r << m_props.value(msg.arguments().value(0).toString());
                return conn.send(r);
            }
            if (msg.member() == QLatin1String("Get")) {
                const QVariantMap p = m_props.value(msg.arguments().value(0).toString());
                if (!p.contains(msg.arguments().value(1).toString()))
                    return conn.send(msg.createErrorReply(QDBusError::InvalidArgs, QStringLiteral("no such property")));
                QDBusMessage r = msg.createReply();
                r << QVariant::fromValue(QDBusVariant(p.value(msg.arguments().value(1).toString())));
                return conn.send(r);
            }
        }
        m_calls.append({msg.interface(), msg.member(), msg.arguments()});
        if (m_onCall)
            m_onCall(msg);
        return conn.send(msg.createReply());
    }
    void setProps(const QString &iface, const QVariantMap &p)
    {
        QVariantMap &mine = m_props[iface];
        for (auto it = p.begin(); it != p.end(); ++it)
            mine.insert(it.key(), it.value());
        QDBusMessage s = QDBusMessage::createSignal(m_path, kProps, QStringLiteral("PropertiesChanged"));
        s << iface << p << QStringList();
        m_bus.send(s);
    }
    void init(const QString &iface, const QVariantMap &p) { m_props[iface] = p; }
    int count(const QString &member) const
    {
        int n = 0;
        for (const Call &c : m_calls)
            n += c.member == member;
        return n;
    }
    QString m_service, m_path;
    QDBusConnection m_bus;
    QMap<QString, QVariantMap> m_props;
    QList<Call> m_calls;
    std::function<void(const QDBusMessage &)> m_onCall;
};

class TestSystemBackends : public QObject
{
    Q_OBJECT
    QProcess m_daemon;
    QString m_address;
    QTemporaryDir m_tmp;
    QDBusConnection m_bus = QDBusConnection(QStringLiteral("fake"));

    QString sys(const QString &rel) const { return m_tmp.path() + QLatin1Char('/') + rel; }

private Q_SLOTS:
    void initTestCase()
    {
        g_prevHandler = qInstallMessageHandler(filterHandler);
        m_daemon.start(QStringLiteral("dbus-daemon"),
                       {QStringLiteral("--session"), QStringLiteral("--nofork"), QStringLiteral("--print-address=1"),
                        QStringLiteral("--address=unix:tmpdir=/tmp")});
        if (!m_daemon.waitForStarted() || !m_daemon.waitForReadyRead(5000))
            QSKIP("dbus-daemon not available");
        m_address = QString::fromUtf8(m_daemon.readLine()).trimmed();
        QVERIFY(m_address.startsWith(QLatin1String("unix:")));
        qputenv("TESSERA_SYSTEM_BUS", m_address.toUtf8());
        qputenv("TESSERA_SESSION_BUS", m_address.toUtf8());
        qputenv("TESSERA_SYSFS_ROOT", sys(QStringLiteral("sys")).toUtf8());
        m_bus = QDBusConnection::connectToBus(m_address, QStringLiteral("fake"));
        QVERIFY(m_bus.isConnected());
        QVERIFY(m_tmp.isValid());
    }
    void cleanupTestCase()
    {
        m_daemon.terminate();
        m_daemon.waitForFinished(3000);
    }

    // ---------------------------------------------------------------- battery

    void batteryWithoutUPowerIsGraceful()
    {
        Battery *b = Battery::instance();
        QCOMPARE(b->backend(), QStringLiteral("mock"));
        b->startReal();
        QTest::qWait(150);
        QCOMPARE(b->backend(), QStringLiteral("none"));
        QVERIFY(!b->property("present").toBool());
        QCOMPARE(b->property("level").toDouble(), 0.0);
    }

    void batteryFollowsUPower()
    {
        FakeObject up(kUPower, kUPowerPath, m_address);
        up.init(kUPowerDev, {{"Percentage", 42.0}, {"State", uint(2)}, {"TimeToEmpty", qlonglong(7200)},
                             {"TimeToFull", qlonglong(0)}, {"IsPresent", true}});
        QVERIFY(up.start());
        Battery *b = Battery::instance();
        b->startReal();
        QTRY_COMPARE(b->backend(), QStringLiteral("upower"));
        QTRY_COMPARE(b->property("level").toDouble(), 0.42);
        QVERIFY(b->property("present").toBool());
        QVERIFY(!b->property("charging").toBool());
        QVERIFY(!b->property("pluggedIn").toBool());
        QCOMPARE(b->property("timeToEmpty").toInt(), 7200);

        up.setProps(kUPowerDev, {{"Percentage", 43.5}, {"State", uint(1)}, {"TimeToEmpty", qlonglong(0)},
                                 {"TimeToFull", qlonglong(1800)}});
        QTRY_VERIFY(b->property("charging").toBool());
        QVERIFY(b->property("pluggedIn").toBool());
        QCOMPARE(b->property("level").toDouble(), 0.435);
        QCOMPARE(b->property("timeToFull").toInt(), 1800);
        QCOMPARE(b->property("timeToEmpty").toInt(), 0);

        up.setProps(kUPowerDev, {{"State", uint(4)}});  // fully charged: plugged in, not charging
        QTRY_VERIFY(!b->property("charging").toBool());
        QVERIFY(b->property("pluggedIn").toBool());

        up.stop();  // UPower goes away: no crash, battery reported absent
        QTRY_COMPARE(b->backend(), QStringLiteral("none"));
        QVERIFY(!b->property("present").toBool());
    }

    // ---------------------------------------------------------------- display

    void displayWithoutAnythingIsGraceful()
    {
        DisplayService *d = DisplayService::instance();
        d->startReal();
        QCOMPARE(d->backend(), QStringLiteral("none"));
        QVERIFY(!d->property("available").toBool());
        d->setBrightness(0.3);  // must not crash or write anywhere
        d->setAutoBrightness(true);
        d->setAutoBrightness(false);
    }

    void displayWritesSysfsDirectlyWithoutLogind()
    {
        writeFile(sys(QStringLiteral("sys/class/backlight/panel/max_brightness")), "200\n");
        writeFile(sys(QStringLiteral("sys/class/backlight/panel/brightness")), "100\n");
        writeFile(sys(QStringLiteral("sys/class/backlight/panel/type")), "raw\n");
        DisplayService *d = DisplayService::instance();
        d->startReal();
        QCOMPARE(d->backend(), QStringLiteral("sysfs"));
        QVERIFY(d->property("available").toBool());
        QCOMPARE(d->brightness(), 0.5);
        d->setBrightness(0.25);
        QTRY_COMPARE(readFile(sys(QStringLiteral("sys/class/backlight/panel/brightness"))), QStringLiteral("50"));
        d->setBrightness(0.0);  // never fully dark: the panel would be unreadable
        QTRY_COMPARE(readFile(sys(QStringLiteral("sys/class/backlight/panel/brightness"))), QStringLiteral("1"));
    }

    void displayGoesThroughLogindAndAutoBrightness()
    {
        const QString bl = sys(QStringLiteral("sys/class/backlight/panel/brightness"));
        FakeObject logind(kLogind, kLogindPath, m_address);
        logind.m_onCall = [&](const QDBusMessage &m) {
            if (m.member() == QLatin1String("SetBrightness"))
                writeFile(bl, QByteArray::number(m.arguments().value(2).toUInt()));
        };
        QVERIFY(logind.start());
        FakeObject sensor(kSensor, kSensorPath, m_address);
        sensor.init(kSensor, {{"HasAmbientLight", true}, {"LightLevel", 0.0}, {"LightLevelUnit", "lux"}});
        QVERIFY(sensor.start());

        DisplayService *d = DisplayService::instance();
        d->startReal();
        QTRY_VERIFY(d->lightSensor());

        d->setBrightness(0.5);
        QTRY_COMPARE(readFile(bl), QStringLiteral("100"));
        QVERIFY(logind.count(QStringLiteral("SetBrightness")) >= 1);
        const auto &c = logind.m_calls.last();
        QCOMPARE(c.args.value(0).toString(), QStringLiteral("backlight"));
        QCOMPARE(c.args.value(1).toString(), QStringLiteral("panel"));

        QCOMPARE(sensor.count(QStringLiteral("ClaimLight")), 0);
        d->setAutoBrightness(true);
        QTRY_COMPARE(sensor.count(QStringLiteral("ClaimLight")), 1);
        sensor.setProps(kSensor, {{"LightLevel", 3000.0}});
        QTRY_VERIFY(d->brightness() > 0.95);   // glides up in daylight
        QCOMPARE(d->ambientLux(), 3000.0);
        ShellState::instance()->setProperty("lowPowerMode", true);
        QTRY_VERIFY(d->brightness() < 0.85);   // Low Power Mode: 20 % dimmer curve
        QVERIFY(d->brightness() > 0.7);
        ShellState::instance()->setProperty("lowPowerMode", false);
        QTRY_VERIFY(d->brightness() > 0.95);
        sensor.setProps(kSensor, {{"LightLevel", 0.0}});
        QTRY_VERIFY(d->brightness() < 0.15);   // and down in the dark
        // A manual change sticks through small light flicker, and the sensor resumes after a big change.
        d->setBrightness(0.7);
        sensor.setProps(kSensor, {{"LightLevel", 2.0}});
        QTest::qWait(300);
        QCOMPARE(d->brightness(), 0.7);
        sensor.setProps(kSensor, {{"LightLevel", 3000.0}});
        QTRY_VERIFY(d->brightness() > 0.95);
        sensor.setProps(kSensor, {{"LightLevel", 0.0}});
        QTRY_VERIFY(d->brightness() < 0.15);
        // External brightness changes are picked up (file watcher / poll).
        d->setAutoBrightness(false);
        QTest::qWait(1500);   // let in-flight logind writes land first
        writeFile(bl, "200");
        QTRY_COMPARE_WITH_TIMEOUT(d->brightness(), 1.0, 7000);
        QTRY_COMPARE(sensor.count(QStringLiteral("ReleaseLight")), 1);
        sensor.setProps(kSensor, {{"LightLevel", 0.0}});
        QTest::qWait(200);
        QCOMPARE(d->brightness(), 1.0);       // manual again: sensor ignored
    }

    void displayStaysQuietWhileScreenIsOff()
    {
        const QString bl = sys(QStringLiteral("sys/class/backlight/panel/brightness"));
        writeFile(bl, "100");
        FakeObject sensor(kSensor, kSensorPath, m_address);
        sensor.init(kSensor, {{"HasAmbientLight", true}, {"LightLevel", 3000.0}, {"LightLevelUnit", "lux"}});
        QVERIFY(sensor.start());
        DisplayService *d = DisplayService::instance();
        d->startReal();
        QTRY_VERIFY(d->lightSensor());
        d->setAutoBrightness(true);
        QTRY_VERIFY(d->brightness() > 0.95);
        QTRY_COMPARE(readFile(bl), QStringLiteral("200"));

        // Screen off: no polling, gliding or writes, even when the light changes.
        ShellState::instance()->setProperty("screenOn", false);
        sensor.setProps(kSensor, {{"LightLevel", 0.0}});
        QTest::qWait(400);
        QVERIFY(d->brightness() > 0.95);
        QCOMPARE(readFile(bl), QStringLiteral("200"));

        // Power asks Display to blank: the panel goes to 0 but our level is kept.
        d->setPanelBlanked(true);
        QTRY_COMPARE(readFile(bl), QStringLiteral("0"));
        QTest::qWait(300);
        QVERIFY(d->brightness() > 0.95);   // never adopts the 0 as the user's level

        // Wake: the fresh sensor evaluation (dark room) wins over the pre-blank level.
        ShellState::instance()->setProperty("screenOn", true);
        d->setPanelBlanked(false);
        QTRY_VERIFY(d->brightness() < 0.15);
        QTRY_VERIFY(readFile(bl).toInt() < 30 && readFile(bl).toInt() > 0);
        d->setAutoBrightness(false);
    }

    void luxCurveIsMonotonic()
    {
        qreal last = 0;
        for (qreal lux : {0.0, 1.0, 10.0, 100.0, 1000.0, 5000.0}) {
            const qreal b = DisplayService::brightnessForLux(lux);
            QVERIFY(b >= last);
            QVERIFY(b > 0.0 && b <= 1.0);
            last = b;
        }
        QCOMPARE(DisplayService::brightnessForLux(1e6), 1.0);
    }

    // --------------------------------------------------------------- rotation

    void rotationWithoutSensorIsGraceful()
    {
        Rotation *r = Rotation::instance();
        r->startReal();
        QTest::qWait(150);
        QCOMPARE(r->backend(), QStringLiteral("none"));
        QVERIFY(!r->property("available").toBool());
    }

    void rotationFollowsSensorAndLock()
    {
        ShellState *s = ShellState::instance();
        s->setProperty("rotationLocked", false);
        s->setProperty("orientation", 0);
        FakeObject sensor(kSensor, kSensorPath, m_address);
        sensor.init(kSensor, {{"HasAccelerometer", true}, {"AccelerometerOrientation", "normal"}});
        QVERIFY(sensor.start());
        Rotation *r = Rotation::instance();
        r->startReal();
        QTRY_COMPARE(r->backend(), QStringLiteral("sensorproxy"));
        QTRY_COMPARE(sensor.count(QStringLiteral("ClaimAccelerometer")), 1);

        sensor.setProps(kSensor, {{"AccelerometerOrientation", "left-up"}});
        QTRY_COMPARE(s->property("orientation").toInt(), 270);
        QCOMPARE(r->property("orientation").toInt(), 270);
        sensor.setProps(kSensor, {{"AccelerometerOrientation", "bottom-up"}});
        QTRY_COMPARE(s->property("orientation").toInt(), 180);
        sensor.setProps(kSensor, {{"AccelerometerOrientation", "undefined"}});
        QTest::qWait(100);
        QCOMPARE(s->property("orientation").toInt(), 180);  // unknown keeps the last one

        // Orientation lock: sensor released, rotations ignored.
        s->setProperty("rotationLocked", true);
        QTRY_COMPARE(sensor.count(QStringLiteral("ReleaseAccelerometer")), 1);
        sensor.setProps(kSensor, {{"AccelerometerOrientation", "right-up"}});
        QTest::qWait(150);
        QCOMPARE(s->property("orientation").toInt(), 180);

        // Unlock: sensor claimed again and the current posture applied.
        s->setProperty("rotationLocked", false);
        QTRY_COMPARE(sensor.count(QStringLiteral("ClaimAccelerometer")), 2);
        QTRY_COMPARE(s->property("orientation").toInt(), 90);
        s->setProperty("orientation", 0);
    }

    // ------------------------------------------------------------- flashlight

    void flashlightWithoutLedIsGraceful()
    {
        Flashlight *f = Flashlight::instance();
        f->startReal();
        QCOMPARE(f->backend(), QStringLiteral("none"));
        QVERIFY(!f->property("available").toBool());
        f->setOn(true);
        QVERIFY(!f->on());
    }

    void flashlightWritesLed()
    {
        const QString led = sys(QStringLiteral("sys/class/leds/white:flash/"));
        writeFile(led + QStringLiteral("max_brightness"), "3\n");
        writeFile(led + QStringLiteral("brightness"), "0\n");
        writeFile(sys(QStringLiteral("sys/class/leds/phy0-led/max_brightness")), "1\n");
        Flashlight *f = Flashlight::instance();
        f->startReal();
        QCOMPARE(f->backend(), QStringLiteral("sysfs"));
        QVERIFY(f->property("available").toBool());
        QCOMPARE(f->property("levels").toInt(), 3);
        QSignalSpy spy(f, &Flashlight::onChanged);
        f->setOn(true);
        QCOMPARE(spy.count(), 1);
        QTRY_COMPARE(readFile(led + QStringLiteral("brightness")), QStringLiteral("3"));
        f->setIntensity(0.4);  // 0.4 * 3 = 1.2 -> 1
        QTRY_COMPARE(readFile(led + QStringLiteral("brightness")), QStringLiteral("1"));
        f->setIntensity(0.0);  // lowest step, never "on but dark"
        QTRY_COMPARE(readFile(led + QStringLiteral("brightness")), QStringLiteral("1"));
        f->setIntensity(1.0);
        f->setOn(false);
        QTRY_COMPARE(readFile(led + QStringLiteral("brightness")), QStringLiteral("0"));
        QVERIFY(!f->on());
    }

    // ------------------------------------------------------------------ media

    void mediaWithoutPlayersIsGraceful()
    {
        Media *m = Media::instance();
        m->startReal();
        QCOMPARE(m->backend(), QStringLiteral("mpris"));
        QTest::qWait(100);
        QVERIFY(!m->property("hasPlayer").toBool());
        m->playPause();  // no player: no-ops
        m->next();
        m->previous();
    }

    void mediaTracksActivePlayer()
    {
        auto meta = [](const QString &title, const QString &artist, qlonglong len) {
            return QVariantMap{{"xesam:title", title}, {"xesam:artist", QStringList{artist}},
                               {"xesam:album", "Album"}, {"mpris:artUrl", "file:///tmp/art.png"},
                               {"mpris:length", len}, {"mpris:trackid", QVariant::fromValue(QDBusObjectPath("/t/1"))}};
        };
        FakeObject a(QStringLiteral("org.mpris.MediaPlayer2.alpha"), kMprisPath, m_address);
        a.init(kMprisPlayer, {{"PlaybackStatus", "Paused"}, {"Metadata", meta("Song A", "Artist A", 200000000)},
                              {"CanGoNext", true}, {"CanGoPrevious", false}, {"Position", qlonglong(5000000)}});
        a.init(kMprisRoot, {{"Identity", "Alpha Player"}});
        QVERIFY(a.start());

        Media *m = Media::instance();
        m->startReal();
        QTRY_VERIFY(m->property("hasPlayer").toBool());
        QTRY_COMPARE(m->property("title").toString(), QStringLiteral("Song A"));
        QCOMPARE(m->property("artist").toString(), QStringLiteral("Artist A"));
        QCOMPARE(m->property("album").toString(), QStringLiteral("Album"));
        QCOMPARE(m->property("artUrl").toString(), QStringLiteral("file:///tmp/art.png"));
        QTRY_COMPARE(m->property("playerName").toString(), QStringLiteral("Alpha Player"));
        QCOMPARE(m->property("length").toDouble(), 200.0);
        QTRY_COMPARE(m->property("position").toDouble(), 5.0);
        QVERIFY(!m->property("playing").toBool());
        QVERIFY(m->property("canGoNext").toBool());
        QVERIFY(!m->property("canGoPrevious").toBool());

        m->playPause();
        QTRY_COMPARE(a.count(QStringLiteral("PlayPause")), 1);
        m->next();
        QTRY_COMPARE(a.count(QStringLiteral("Next")), 1);
        m->previous();
        QTRY_COMPARE(a.count(QStringLiteral("Previous")), 1);
        m->seek(60);
        QTRY_COMPARE(a.count(QStringLiteral("SetPosition")), 1);
        QCOMPARE(a.m_calls.last().args.value(1).toLongLong(), qlonglong(60000000));

        a.setProps(kMprisPlayer, {{"PlaybackStatus", "Playing"}, {"Metadata", meta("Song A2", "Artist A", 100000000)}});
        QTRY_VERIFY(m->property("playing").toBool());
        QTRY_COMPARE(m->property("title").toString(), QStringLiteral("Song A2"));

        // A second player starts playing and takes over; when it leaves, the first is back.
        FakeObject b(QStringLiteral("org.mpris.MediaPlayer2.beta"), kMprisPath, m_address);
        b.init(kMprisPlayer, {{"PlaybackStatus", "Paused"}, {"Metadata", meta("Song B", "Artist B", 1000000)},
                              {"CanGoNext", false}, {"CanGoPrevious", false}});
        QVERIFY(b.start());
        QTest::qWait(150);
        QCOMPARE(m->property("title").toString(), QStringLiteral("Song A2"));  // paused newcomer does not steal focus
        a.setProps(kMprisPlayer, {{"PlaybackStatus", "Paused"}});
        b.setProps(kMprisPlayer, {{"PlaybackStatus", "Playing"}});
        QTRY_COMPARE(m->property("title").toString(), QStringLiteral("Song B"));
        m->playPause();
        QTRY_COMPARE(b.count(QStringLiteral("PlayPause")), 1);
        b.stop();
        QTRY_COMPARE(m->property("title").toString(), QStringLiteral("Song A2"));
        a.stop();
        QTRY_VERIFY(!m->property("hasPlayer").toBool());
        QVERIFY(m->property("title").toString().isEmpty());
    }

    // A misbehaving player must not crash the shell with wrongly typed properties.
    void mediaSurvivesWronglyTypedMetadata()
    {
        // Metadata as a{ss} instead of a{sv}; artist as ai instead of as.
        QDBusArgument bad;
        bad.beginMap(QMetaType::QString, QMetaType::QString);
        bad.beginMapEntry();
        bad << QStringLiteral("xesam:title") << QStringLiteral("boom");
        bad.endMapEntry();
        bad.endMap();
        FakeObject e(QStringLiteral("org.mpris.MediaPlayer2.evil"), kMprisPath, m_address);
        e.init(kMprisPlayer, {{"PlaybackStatus", "Playing"}, {"Metadata", QVariant::fromValue(bad)}});
        e.init(kMprisRoot, {{"Identity", "Evil"}});
        QVERIFY(e.start());

        Media *m = Media::instance();
        m->startReal();
        QTRY_VERIFY(m->property("hasPlayer").toBool());
        QTRY_COMPARE(m->property("playerName").toString(), QStringLiteral("Evil"));
        QVERIFY(m->property("title").toString().isEmpty());

        QDBusArgument badArr;
        badArr.beginArray(QMetaType::Int);
        badArr << 1 << 2;
        badArr.endArray();
        e.setProps(kMprisPlayer, {{"Metadata", QVariantMap{{"xesam:artist", QVariant::fromValue(badArr)},
                                                           {"xesam:title", "ok"}}}});
        QTRY_COMPARE(m->property("title").toString(), QStringLiteral("ok"));
        QVERIFY(m->property("artist").toString().isEmpty());
        e.stop();
        QTRY_VERIFY(!m->property("hasPlayer").toBool());
    }

    // ------------------------------------------------------------------ audio

    void audioParsers()
    {
        qreal v = 0;
        bool muted = false;
        QVERIFY(Audio::parseWpctlVolume(QStringLiteral("Volume: 0.45\n"), &v, &muted));
        QCOMPARE(v, 0.45);
        QVERIFY(!muted);
        QVERIFY(Audio::parseWpctlVolume(QStringLiteral("Volume: 0.30 [MUTED]\n"), &v, &muted));
        QVERIFY(muted);
        QVERIFY(!Audio::parseWpctlVolume(QStringLiteral("garbage"), &v, &muted));

        const QString status = QStringLiteral(
            "PipeWire 'pipewire-0' [1.0.5]\n"
            " └─ Clients:\n"
            "        33. WirePlumber                         [1.0.5]\n"
            "\n"
            "Audio\n"
            " ├─ Devices:\n"
            " │      45. Built-in Audio                      [alsa]\n"
            " │\n"
            " ├─ Sinks:\n"
            " │  *   47. Built-in Audio Analog Stereo        [vol: 0.40]\n"
            " │      52. Headset                             [vol: 1.00 MUTED]\n"
            " │\n"
            " ├─ Sources:\n"
            " │  *   48. Built-in Microphone                 [vol: 1.00]\n"
            " │\n"
            "Video\n");
        const QVariantList sinks = Audio::parseWpctlSinks(status);
        QCOMPARE(sinks.size(), 2);
        QCOMPARE(sinks[0].toMap().value("id").toString(), QStringLiteral("47"));
        QCOMPARE(sinks[0].toMap().value("name").toString(), QStringLiteral("Built-in Audio Analog Stereo"));
        QVERIFY(sinks[0].toMap().value("active").toBool());
        QCOMPARE(sinks[1].toMap().value("name").toString(), QStringLiteral("Headset"));
        QVERIFY(!sinks[1].toMap().value("active").toBool());
    }

    void pactlSinksParse()
    {
        const QString list = QStringLiteral(
            "47\talsa_output.platform-sound.stereo\tPipeWire\ts32le 2ch 48000Hz\tRUNNING\n"
            "52\tbluez_output.AA.1\tPipeWire\ts16le 2ch 44100Hz\tSUSPENDED\n");
        const QVariantList o = Audio::parsePactlSinks(list, QStringLiteral("bluez_output.AA.1\n"));
        QCOMPARE(o.size(), 2);
        QVERIFY(!o[0].toMap().value("active").toBool());
        QVERIFY(o[1].toMap().value("active").toBool());
        QCOMPARE(o[1].toMap().value("id").toString(), QStringLiteral("bluez_output.AA.1"));
        QVERIFY(Audio::parsePactlSinks(QString(), QString()).isEmpty());
    }

    void audioWithoutToolsIsGraceful()
    {
        qputenv("TESSERA_WPCTL", "");
        qputenv("TESSERA_PACTL", "");
        const QByteArray oldPath = qgetenv("PATH");
        qputenv("PATH", "/nonexistent");
        Audio *a = Audio::instance();
        a->startReal();
        qputenv("PATH", oldPath);
        QCOMPARE(a->backend(), QStringLiteral("none"));
        QVERIFY(!a->available());
        a->volumeUp();   // keys stay harmless
        a->setMuted(true);
        a->setOutput(QStringLiteral("1"));
    }

    void audioDrivesWpctl()
    {
        const QString state = sys(QStringLiteral("wpctl-state"));
        const QString log = sys(QStringLiteral("wpctl-log"));
        writeFile(state, "0.40 0\n");
        const QString script = sys(QStringLiteral("wpctl"));
        writeFile(script, QStringLiteral(
            "#!/bin/sh\n"
            "S=%1\nL=%2\nD=%3\n"
            "echo \"$@\" >> \"$L\"\n"
            "case \"$1\" in\n"
            "get-volume)\n  read v m < \"$S\"\n  if [ \"$m\" = 1 ]; then echo \"Volume: $v [MUTED]\"; else echo \"Volume: $v\"; fi\n  ;;\n"
            "set-volume)\n  read v m < \"$S\"\n  echo \"$3 $m\" > \"$S\"\n  ;;\n"
            "set-mute)\n  read v m < \"$S\"\n  echo \"$v $3\" > \"$S\"\n  ;;\n"
            "set-default)\n  echo \"$2\" > \"$D\"\n  ;;\n"
            "status)\n  echo 'Audio'\n  echo ' ├─ Sinks:'\n  echo ' │  *   47. Speaker   [vol: 0.40]'\n  echo ' │      52. Headset   [vol: 1.00]'\n  echo ' │'\n  echo ' ├─ Sources:'\n  ;;\n"
            "esac\n").arg(state, log, sys(QStringLiteral("default"))).toUtf8());
        QFile::setPermissions(script, QFile::permissions(script) | QFile::ExeUser);
        qputenv("TESSERA_WPCTL", script.toUtf8());
        qputenv("TESSERA_PACTL", "/bin/false");

        Audio *a = Audio::instance();
        a->startReal();
        QCOMPARE(a->backend(), QStringLiteral("wpctl"));
        QTRY_COMPARE(a->volume(), 0.4);
        QTRY_COMPARE(a->property("outputName").toString(), QStringLiteral("Speaker"));
        QCOMPARE(a->outputs().size(), 2);

        a->setVolume(0.7);
        QTRY_COMPARE(readFile(state), QStringLiteral("0.700 0"));
        // A burst of changes is coalesced into the last value.
        for (int i = 1; i <= 5; ++i)
            a->setVolume(0.7 + i * 0.02);
        QTRY_COMPARE(readFile(state), QStringLiteral("0.800 0"));
        a->setMuted(true);
        QTRY_COMPARE(readFile(state), QStringLiteral("0.800 1"));
        a->volumeUp();  // the volume key also unmutes
        QVERIFY(!a->muted());
        QTRY_VERIFY(readFile(state).startsWith(QLatin1String("0.86")) && readFile(state).endsWith(QLatin1String(" 0")));
        a->setOutput(QStringLiteral("52"));
        QTRY_COMPARE(readFile(sys(QStringLiteral("default"))), QStringLiteral("52"));

        // External change (e.g. headset buttons) is picked up by refresh().
        writeFile(state, "0.10 1\n");
        a->refresh();
        QTRY_COMPARE(a->volume(), 0.1);
        QTRY_VERIFY(a->muted());

        // Silent mode is shell-level and independent of the sink.
        a->setSilentMode(true);
        QVERIFY(a->silentMode());
        a->setSilentMode(false);
        qputenv("TESSERA_WPCTL", "");
    }

    void audioRestartsPactlSubscribe()
    {
        const QString state = sys(QStringLiteral("rs-state"));
        const QString starts = sys(QStringLiteral("rs-starts"));
        writeFile(state, "0.40 0\n");
        writeFile(starts, "");
        const QString wp = sys(QStringLiteral("rs-wpctl"));
        writeFile(wp, QStringLiteral(
            "#!/bin/sh\nS=%1\n"
            "case \"$1\" in\n"
            "get-volume)\n  read v m < \"$S\"\n  echo \"Volume: $v\"\n  ;;\n"
            "status)\n  echo 'Audio'\n  echo ' ├─ Sinks:'\n  echo ' │  *   47. Speaker   [vol: 0.40]'\n  echo ' ├─ Sources:'\n  ;;\n"
            "esac\n").arg(state).toUtf8());
        QFile::setPermissions(wp, QFile::permissions(wp) | QFile::ExeUser);
        // Fake `pactl subscribe`: exits at once on its first run (as when
        // pipewire-pulse restarts), stays up afterwards.
        const QString pa = sys(QStringLiteral("rs-pactl"));
        writeFile(pa, QStringLiteral(
            "#!/bin/sh\necho x >> %1\n"
            "[ \"$(wc -l < %1)\" -le 1 ] && exit 0\n"
            "sleep 30\n").arg(starts).toUtf8());
        QFile::setPermissions(pa, QFile::permissions(pa) | QFile::ExeUser);
        qputenv("TESSERA_WPCTL", wp.toUtf8());
        qputenv("TESSERA_PACTL", pa.toUtf8());

        const QByteArray oldPath = qgetenv("PATH");
        Audio *a = Audio::instance();
        a->startReal();
        QTRY_COMPARE(a->volume(), 0.4);
        // The volume changes while the watcher is dead (before its 1 s restart)...
        writeFile(state, "0.10 0\n");
        // ...the watcher is relaunched...
        QTRY_VERIFY_WITH_TIMEOUT(readFile(starts).count('x') >= 2, 4000);
        // ...and a refresh follows the reconnect.
        QTRY_COMPARE_WITH_TIMEOUT(a->volume(), 0.1, 4000);
        qputenv("TESSERA_WPCTL", "");
        qputenv("TESSERA_PACTL", "");
        qputenv("PATH", "/nonexistent");
        a->startReal();   // backend none: tears the fake watcher down
        qputenv("PATH", oldPath);
    }
};

QTEST_GUILESS_MAIN(TestSystemBackends)
#include "tst_systembackends.moc"
