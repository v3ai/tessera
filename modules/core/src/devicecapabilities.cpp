// SPDX-License-Identifier: GPL-3.0-or-later
#include "devicecapabilities.h"

#include "cputopology.h"
#include "session.h"
#include "settingsstore.h"
#include "shellstate.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusServiceWatcher>
#include <QDir>
#include <QFile>
#include <QJSEngine>
#include <QJsonDocument>
#include <QJsonObject>
#include <QPointer>
#include <QRegularExpression>
#include <QThread>
#include <QThreadPool>

static const QStringList kBoolKeys = {QStringLiteral("camera"), QStringLiteral("modem"), QStringLiteral("haptics"),
                                      QStringLiteral("ambientLight"), QStringLiteral("proximity"),
                                      QStringLiteral("accelerometer"), QStringLiteral("cutout")};

static QString readTrimmed(const QString &path)
{
    QFile f(path);
    return f.open(QIODevice::ReadOnly) ? QString::fromUtf8(f.readAll()).trimmed() : QString();
}

DeviceCapabilities *DeviceCapabilities::instance()
{
    static DeviceCapabilities *s = new DeviceCapabilities;
    return s;
}

DeviceCapabilities *DeviceCapabilities::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

DeviceCapabilities::DeviceCapabilities(QObject *parent)
    : QObject(parent)
{
    Session *session = Session::instance();
    if (session->mock()) {
        // A capable phone with everything: tests and screenshots never depend on the host.
        m_probed = {{QStringLiteral("gpu"), QStringLiteral("Mock renderer")},
                    {QStringLiteral("gpuClass"), QStringLiteral("high")},
                    {QStringLiteral("gpuDriver"), QStringLiteral("mock")},
                    {QStringLiteral("ramMb"), 6144},
                    {QStringLiteral("cpus"), 8},
                    {QStringLiteral("bigCores"), QStringLiteral("6-7")}};
        for (const QString &k : kBoolKeys)
            if (k != QLatin1String("cutout"))
                m_probed.insert(k, true);
    } else {
        probeSync();
    }
    connect(session, &Session::deviceChanged, this, &DeviceCapabilities::reloadOverrides);
    reloadOverrides(); // computes the tier and publishes its defaults
    qInfo("tessera: device capabilities: tier %s (%s), gpu %s [%s], %d MiB, %d cpus, big cores %s",
          qPrintable(m_tier), qPrintable(m_tierReason), qPrintable(gpuRenderer()), qPrintable(gpuClass()), memoryMb(),
          cpuCount(), qPrintable(value(QStringLiteral("bigCores")).toString().isEmpty() ? QStringLiteral("none")
                                                                                         : value(QStringLiteral("bigCores")).toString()));
    if (!session->mock())
        probeAsync();
}

// ---- layers

QVariant DeviceCapabilities::value(const QString &key) const
{
    for (const QVariantMap *layer : {&m_env, &m_profile, &m_probed}) {
        auto it = layer->constFind(key);
        if (it != layer->constEnd())
            return *it;
    }
    return QVariant();
}

bool DeviceCapabilities::flag(const QString &key) const
{
    const QVariant v = value(key);
    return !v.isValid() || v.toBool();
}

QString DeviceCapabilities::gpuClass() const
{
    // The highest layer that says anything about the GPU decides: an explicit class, else its renderer.
    for (const QVariantMap *layer : {&m_env, &m_profile, &m_probed}) {
        if (layer->contains(QStringLiteral("gpuClass")))
            return layer->value(QStringLiteral("gpuClass")).toString();
        if (layer->contains(QStringLiteral("gpu")))
            return gpuClassFor(layer->value(QStringLiteral("gpu")).toString());
    }
    return QStringLiteral("unknown");
}

QList<int> DeviceCapabilities::bigCores() const
{
    return CpuTopology::parseCpuList(value(QStringLiteral("bigCores")).toString());
}

QVariantList DeviceCapabilities::bigCoresVariant() const
{
    QVariantList out;
    for (int c : bigCores())
        out << c;
    return out;
}

QString DeviceCapabilities::capsString() const
{
    QStringList parts{QStringLiteral("tier=") + m_tier};
    for (const QString &k : kBoolKeys)
        parts << k + (flag(k) ? QStringLiteral("=1") : QStringLiteral("=0"));
    return parts.join(QLatin1Char(','));
}

void DeviceCapabilities::reloadOverrides()
{
    m_env = parseCaps(qEnvironmentVariable("TESSERA_FAKE_CAPS"));
    m_profile = profileLayer(Session::instance()->device());
    recompute();
    Q_EMIT changed();
}

void DeviceCapabilities::setGpuRenderer(const QString &renderer)
{
    if (QThread::currentThread() != thread()) {
        QMetaObject::invokeMethod(this, [this, renderer] { setGpuRenderer(renderer); }, Qt::QueuedConnection);
        return;
    }
    if (renderer.isEmpty() || m_probed.value(QStringLiteral("gpu")).toString() == renderer)
        return;
    m_probed.insert(QStringLiteral("gpu"), renderer);
    m_probed.remove(QStringLiteral("gpuClass")); // the real renderer is classified, not the mock/driver guess
    recompute();
    Q_EMIT changed();
}

void DeviceCapabilities::setProbed(const QVariantMap &values)
{
    for (auto it = values.cbegin(); it != values.cend(); ++it)
        m_probed.insert(it.key(), it.value());
    recompute();
    Q_EMIT changed();
}

void DeviceCapabilities::recompute()
{
    QString tier;
    QString reason;
    const QStringList known = tiers();
    if (known.contains(m_env.value(QStringLiteral("tier")).toString())) {
        tier = m_env.value(QStringLiteral("tier")).toString();
        reason = QStringLiteral("env");
    } else if (known.contains(m_profile.value(QStringLiteral("tier")).toString())) {
        tier = m_profile.value(QStringLiteral("tier")).toString();
        reason = QStringLiteral("profile");
    } else {
        const QString cls = gpuClass();
        tier = tierFor(cls, memoryMb());
        reason = QStringLiteral("gpu %1, %2 MiB").arg(cls).arg(memoryMb());
    }
    const bool first = m_tier.isEmpty();
    if (tier == m_tier && reason == m_tierReason)
        return;
    const bool tierMoved = tier != m_tier;
    m_tier = tier;
    m_tierReason = reason;
    if (tierMoved || first) {
        const QVariantMap defaults = tierDefaults(tier);
        SettingsStore::instance()->setDefaults(defaults);
        ShellState::instance()->setTierDefaults(defaults);
        if (!first)
            qInfo("tessera: performance tier now %s (%s)", qPrintable(m_tier), qPrintable(m_tierReason));
    }
    Q_EMIT tierChanged();
}

// ---- probes

void DeviceCapabilities::probeSync()
{
    QFile mem(QStringLiteral("/proc/meminfo"));
    if (mem.open(QIODevice::ReadOnly))
        m_probed.insert(QStringLiteral("ramMb"), memoryMbFrom(QString::fromLatin1(mem.read(4096))));
    const QList<CpuCluster> clusters = CpuTopology::probe();
    int cpus = 0;
    for (const CpuCluster &c : clusters)
        cpus += int(c.cpus.size());
    if (cpus <= 0)
        cpus = QThread::idealThreadCount();
    m_probed.insert(QStringLiteral("cpus"), cpus);
    m_probed.insert(QStringLiteral("bigCores"), CpuTopology::cpuListString(CpuTopology::bigCores(clusters)));
    // GL_RENDERER needs a context; until the scene graph has one, the bound kernel driver tells the family.
    // QT_QUICK_BACKEND=software / LIBGL_ALWAYS_SOFTWARE mean nobody uses that GPU.
    const Gpu gpu = probeGpuSysfs();
    const bool forcedSoftware = qgetenv("QT_QUICK_BACKEND") == "software" || qgetenv("LIBGL_ALWAYS_SOFTWARE") == "1"
                                || qgetenv("LIBGL_ALWAYS_SOFTWARE") == "true";
    m_probed.insert(QStringLiteral("gpu"), forcedSoftware ? QStringLiteral("software (forced)") : gpu.renderer);
    m_probed.insert(QStringLiteral("gpuDriver"), gpu.driver);
    // Cheap enough to do here and needed for haptics defaults right away.
    m_probed.insert(QStringLiteral("haptics"), probeHapticsSysfs());
}

void DeviceCapabilities::probeAsync()
{
    // Camera and sensors walk sysfs directories (dozens of entries on a phone): off the GUI thread.
    ++m_pending;
    QPointer<DeviceCapabilities> self(this);
    QThreadPool::globalInstance()->start([self] {
        const bool camera = probeCameraSysfs();
        const Sensors s = probeSensorsSysfs();
        const QVariantMap found{{QStringLiteral("camera"), camera},
                                {QStringLiteral("ambientLight"), s.ambientLight},
                                {QStringLiteral("proximity"), s.proximity},
                                {QStringLiteral("accelerometer"), s.accelerometer}};
        if (!self)
            return;
        QMetaObject::invokeMethod(self.data(), [self, found] {
            if (!self)
                return;
            --self->m_pending;
            self->setProbed(found);
            qInfo("tessera: device capabilities: %s", qPrintable(self->capsString()));
        }, Qt::QueuedConnection);
    });
    probeModem();
}

void DeviceCapabilities::probeModem()
{
    // ModemManager lists modems as children of /org/freedesktop/ModemManager1/Modem. Modems of
    // qcom phones show up some seconds after boot: re-ask when the service appears or a modem is added.
    QDBusConnection bus = QDBusConnection::systemBus();
    if (!bus.isConnected()) {
        setProbed({{QStringLiteral("modem"), false}});
        return;
    }
    static const QString service = QStringLiteral("org.freedesktop.ModemManager1");
    static bool watching = false;
    if (!watching) {
        watching = true;
        auto *watcher = new QDBusServiceWatcher(service, bus, QDBusServiceWatcher::WatchForOwnerChange, this);
        connect(watcher, &QDBusServiceWatcher::serviceOwnerChanged, this, [this] { probeModem(); });
        bus.connect(service, QStringLiteral("/org/freedesktop/ModemManager1"), QStringLiteral("org.freedesktop.DBus.ObjectManager"),
                    QStringLiteral("InterfacesAdded"), this, SLOT(modemObjectsChanged()));
        bus.connect(service, QStringLiteral("/org/freedesktop/ModemManager1"), QStringLiteral("org.freedesktop.DBus.ObjectManager"),
                    QStringLiteral("InterfacesRemoved"), this, SLOT(modemObjectsChanged()));
    }
    QDBusMessage m = QDBusMessage::createMethodCall(service, QStringLiteral("/org/freedesktop/ModemManager1/Modem"),
                                                    QStringLiteral("org.freedesktop.DBus.Introspectable"), QStringLiteral("Introspect"));
    m.setAutoStartService(false);
    ++m_pending;
    auto *w = new QDBusPendingCallWatcher(bus.asyncCall(m, 3000), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *call) {
        call->deleteLater();
        const QDBusPendingReply<QString> reply = *call;
        --m_pending;
        setProbed({{QStringLiteral("modem"), reply.isValid() && reply.value().contains(QLatin1String("<node name="))}});
    });
}

void DeviceCapabilities::modemObjectsChanged()
{
    probeModem();
}

// ---- pure helpers

QString DeviceCapabilities::gpuClassFor(const QString &renderer)
{
    const QString r = renderer.toLower();
    if (r.isEmpty())
        return QStringLiteral("unknown");
    if (r.contains(QLatin1String("llvmpipe")) || r.contains(QLatin1String("softpipe")) || r.contains(QLatin1String("swrast"))
        || r.contains(QLatin1String("lavapipe")) || r.contains(QLatin1String("software")))
        return QStringLiteral("software");
    QRegularExpressionMatch m;
    // Adreno: "Adreno (TM) 618", "FD618" (freedreno), "Adreno 619". The first digit is the generation.
    static const QRegularExpression adreno(QStringLiteral("(?:adreno\\D{0,8}|\\bfd)(\\d)(\\d{2})\\b"));
    if ((m = adreno.match(r)).hasMatch()) {
        const int gen = m.captured(1).toInt();
        return gen >= 6 ? QStringLiteral("high") : gen >= 4 ? QStringLiteral("mid") : QStringLiteral("low");
    }
    if (r.contains(QLatin1String("adreno")))
        return QStringLiteral("mid");
    // Mali: Valhall (G57, G68, G77, G610, G710, ...) high; Bifrost (G31, G51, G52, G72, G76) mid;
    // Midgard T7xx/T8xx mid, T6xx and Utgard (400/450) low.
    static const QRegularExpression maliG(QStringLiteral("mali-?\\s?g(\\d+)"));
    if ((m = maliG.match(r)).hasMatch()) {
        const int n = m.captured(1).toInt();
        return (n == 57 || n == 68 || n == 77 || n == 78 || n >= 300) ? QStringLiteral("high") : QStringLiteral("mid");
    }
    if (r.contains(QLatin1String("valhall")))
        return QStringLiteral("high");
    if (r.contains(QLatin1String("bifrost")))
        return QStringLiteral("mid");
    static const QRegularExpression maliT(QStringLiteral("mali-?\\s?t(\\d+)"));
    if ((m = maliT.match(r)).hasMatch())
        return m.captured(1).toInt() >= 700 ? QStringLiteral("mid") : QStringLiteral("low");
    if (r.contains(QRegularExpression(QStringLiteral("mali-?\\s?4\\d\\d"))) || r.contains(QLatin1String("utgard")))
        return QStringLiteral("low");
    // Vivante (etnaviv): GC7000 (i.MX8M) mid, older cores low.
    static const QRegularExpression vivante(QStringLiteral("\\bgc\\s?(\\d{3,4})"));
    if (r.contains(QLatin1String("vivante")) || vivante.match(r).hasMatch()) {
        m = vivante.match(r);
        if (m.hasMatch())
            return m.captured(1).toInt() >= 7000 ? QStringLiteral("mid") : QStringLiteral("low");
        return QStringLiteral("mid");
    }
    if (r.contains(QLatin1String("v3d")) || r.contains(QLatin1String("virgl")) || r.contains(QLatin1String("virtio")))
        return QStringLiteral("mid");
    if (r.contains(QLatin1String("vc4")) || r.contains(QLatin1String("powervr")) || r.contains(QLatin1String("sgx"))
        || r.contains(QLatin1String("tegra")))
        return QStringLiteral("low");
    // Desktop GPUs (developer machines).
    if (r.contains(QLatin1String("intel")) || r.contains(QLatin1String("radeon")) || r.contains(QLatin1String("amd"))
        || r.contains(QLatin1String("geforce")) || r.contains(QLatin1String("nvidia")))
        return QStringLiteral("high");
    return QStringLiteral("unknown");
}

QString DeviceCapabilities::tierFor(const QString &gpuClass, int memoryMb)
{
    // docs/DEVICE.md "Tier rule".
    if (gpuClass == QLatin1String("software") || gpuClass == QLatin1String("low"))
        return QStringLiteral("minimal");
    if (memoryMb > 0 && memoryMb < 1536)
        return QStringLiteral("minimal");
    if (gpuClass == QLatin1String("high") && (memoryMb <= 0 || memoryMb >= 3584))
        return QStringLiteral("full");
    return QStringLiteral("lite");
}

int DeviceCapabilities::memoryMbFrom(const QString &meminfo)
{
    static const QRegularExpression re(QStringLiteral("^MemTotal:\\s+(\\d+)\\s*kB"), QRegularExpression::MultilineOption);
    const QRegularExpressionMatch m = re.match(meminfo);
    return m.hasMatch() ? int(m.captured(1).toLongLong() / 1024) : 0;
}

QVariantMap DeviceCapabilities::tierDefaults(const QString &tier)
{
    static const QJsonObject all = [] {
        QFile f(QStringLiteral(":/qt/qml/Tessera/Core/assets/tiers.json"));
        return f.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(f.readAll()).object() : QJsonObject();
    }();
    const QJsonValue v = all.value(tier);
    return (v.isObject() ? v : all.value(QStringLiteral("full"))).toObject().toVariantMap();
}

QVariantMap DeviceCapabilities::parseCaps(const QString &spec)
{
    QVariantMap out;
    QString lastKey;
    const QStringList pieces = spec.split(QLatin1Char(','));
    for (const QString &piece : pieces) {
        const int eq = piece.indexOf(QLatin1Char('='));
        if (eq <= 0) {
            if (!lastKey.isEmpty())
                out[lastKey] = out.value(lastKey).toString() + QLatin1Char(',') + piece;
            continue;
        }
        lastKey = piece.left(eq).trimmed();
        out[lastKey] = piece.mid(eq + 1).trimmed();
    }
    for (auto it = out.begin(); it != out.end(); ++it) {
        const QString v = it.value().toString().trimmed();
        if (kBoolKeys.contains(it.key()))
            *it = !(v == QLatin1String("0") || v.compare(QLatin1String("false"), Qt::CaseInsensitive) == 0
                    || v.compare(QLatin1String("no"), Qt::CaseInsensitive) == 0);
        else if (it.key() == QLatin1String("ramMb") || it.key() == QLatin1String("cpus"))
            *it = v.toInt();
        else
            *it = v;
    }
    return out;
}

QVariantMap DeviceCapabilities::profileLayer(const QVariantMap &device)
{
    QVariantMap out;
    const QVariantMap caps = device.value(QStringLiteral("capabilities")).toMap();
    for (auto it = caps.cbegin(); it != caps.cend(); ++it)
        out.insert(it.key(), it.value());
    if (device.contains(QStringLiteral("tier")))
        out.insert(QStringLiteral("tier"), device.value(QStringLiteral("tier")));
    if (device.contains(QStringLiteral("hasCutout"))) {
        out.insert(QStringLiteral("cutout"), device.value(QStringLiteral("hasCutout")).toBool());
    } else if (!caps.contains(QStringLiteral("cutout"))) {
        const QVariantMap c = device.value(QStringLiteral("cutout")).toMap();
        const QString shape = c.value(QStringLiteral("shape"), QStringLiteral("none")).toString();
        out.insert(QStringLiteral("cutout"), shape != QLatin1String("none") && c.value(QStringLiteral("width")).toDouble() > 0);
    }
    return out;
}

DeviceCapabilities::Gpu DeviceCapabilities::probeGpuSysfs(const QString &root)
{
    // Driver -> how to name what it drives. The DT compatible of the bound device refines it.
    static const char *const drivers[] = {"adreno", "panfrost", "panthor", "lima", "etnaviv-gpu", "v3d", "vc4_v3d", "powervr"};
    for (const char *drv : drivers) {
        const QDir dir(root + QStringLiteral("/sys/bus/platform/drivers/") + QLatin1String(drv));
        if (!dir.exists())
            continue;
        const QFileInfoList entries = dir.entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot | QDir::System);
        for (const QFileInfo &e : entries) {
            QByteArray compatRaw;
            QFile cf(e.filePath() + QStringLiteral("/of_node/compatible"));
            if (!cf.open(QIODevice::ReadOnly))
                continue; // module, bind, uevent ... are not devices
            compatRaw = cf.readAll();
            const QStringList compat = Session::parseCompatible(compatRaw);
            const QString d = QLatin1String(drv);
            QString name;
            if (d == QLatin1String("adreno")) {
                static const QRegularExpression re(QStringLiteral("qcom,adreno-(\\d{3})"));
                for (const QString &c : compat)
                    if (const auto m = re.match(c); m.hasMatch())
                        name = QStringLiteral("Adreno %1").arg(m.captured(1));
                if (name.isEmpty())
                    name = QStringLiteral("Adreno");
            } else if (d == QLatin1String("panfrost") || d == QLatin1String("panthor")) {
                static const QRegularExpression re(QStringLiteral("arm,mali-([gt]\\d+)"));
                for (const QString &c : compat)
                    if (const auto m = re.match(c); m.hasMatch() && name.isEmpty())
                        name = QStringLiteral("Mali-%1").arg(m.captured(1).toUpper());
                if (name.isEmpty())
                    name = compat.join(QLatin1Char(' ')).contains(QLatin1String("bifrost")) ? QStringLiteral("Mali-G (bifrost)")
                                                                                             : QStringLiteral("Mali-G (valhall)");
            } else if (d == QLatin1String("lima")) {
                name = compat.join(QLatin1Char(' ')).contains(QLatin1String("450")) ? QStringLiteral("Mali-450") : QStringLiteral("Mali-400");
            } else if (d == QLatin1String("etnaviv-gpu")) {
                name = QStringLiteral("Vivante GC");
            } else if (d.startsWith(QLatin1String("v3d")) || d == QLatin1String("vc4_v3d")) {
                name = d == QLatin1String("v3d") ? QStringLiteral("V3D") : QStringLiteral("VC4");
            } else {
                name = QStringLiteral("PowerVR");
            }
            return {name, d};
        }
    }
    return {};
}

bool DeviceCapabilities::probeCameraSysfs(const QString &root)
{
    // Image sensors register a V4L2 subdevice named after the chip ("imx582 1-001a", "ov5640 3-004c",
    // "s5k3l6xx", "hi846", "gc2145"); USB cameras are uvcvideo. Capture nodes of the SoC's camera
    // interface (camss, rkisp, sun6i-csi) exist without any sensor and do not count.
    static const QRegularExpression sensor(QStringLiteral("^(imx|ov|s5k|gc|hi|ar|mt9|sr|t4k|ov|ak|et|sp|bf)\\d{2,4}"),
                                           QRegularExpression::CaseInsensitiveOption);
    const QDir dir(root + QStringLiteral("/sys/class/video4linux"));
    const QStringList nodes = dir.entryList(QDir::Dirs | QDir::NoDotAndDotDot | QDir::System);
    for (const QString &n : nodes) {
        const QString name = readTrimmed(dir.filePath(n + QStringLiteral("/name")));
        if (sensor.match(name).hasMatch())
            return true;
        const QString driver = QFileInfo(dir.filePath(n + QStringLiteral("/device/driver"))).symLinkTarget();
        if (driver.endsWith(QLatin1String("/uvcvideo")))
            return true;
    }
    return false;
}

bool DeviceCapabilities::probeHapticsSysfs(const QString &root)
{
    // Vibra motors are input devices with force feedback (capabilities/ff non-zero) on mainline,
    // or legacy timed_output / leds "vibrator" devices.
    const QDir input(root + QStringLiteral("/sys/class/input"));
    const QStringList devs = input.entryList({QStringLiteral("input*")}, QDir::Dirs | QDir::NoDotAndDotDot | QDir::System);
    for (const QString &d : devs) {
        const QString ff = readTrimmed(input.filePath(d + QStringLiteral("/capabilities/ff")));
        if (!ff.isEmpty() && ff.split(QLatin1Char(' ')).join(QString()).remove(QLatin1Char('0')).size() > 0)
            return true;
    }
    return QFileInfo::exists(root + QStringLiteral("/sys/class/timed_output/vibrator"))
           || QFileInfo::exists(root + QStringLiteral("/sys/class/leds/vibrator"));
}

DeviceCapabilities::Sensors DeviceCapabilities::probeSensorsSysfs(const QString &root)
{
    // What iio-sensor-proxy reads: IIO devices with illuminance, proximity or acceleration channels.
    Sensors s;
    const QDir iio(root + QStringLiteral("/sys/bus/iio/devices"));
    const QStringList devs = iio.entryList({QStringLiteral("iio:device*")}, QDir::Dirs | QDir::NoDotAndDotDot | QDir::System);
    for (const QString &d : devs) {
        const QStringList files = QDir(iio.filePath(d)).entryList(QDir::Files);
        for (const QString &f : files) {
            if (f.startsWith(QLatin1String("in_illuminance")) || f.startsWith(QLatin1String("in_intensity")))
                s.ambientLight = true;
            else if (f.startsWith(QLatin1String("in_proximity")))
                s.proximity = true;
            else if (f.startsWith(QLatin1String("in_accel")))
                s.accelerometer = true;
        }
    }
    return s;
}
