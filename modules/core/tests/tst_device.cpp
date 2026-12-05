// SPDX-License-Identifier: GPL-3.0-or-later
// Device profiles (selection, merge), capabilities (probes, layers) and performance tiers
// (rule, settings defaults). docs/DEVICE.md.
#include <QDir>
#include <QFile>
#include <QGuiApplication>
#include <QSettings>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

#include "cputopology.h"
#include "devicecapabilities.h"
#include "livesettings.h"
#include "session.h"
#include "settingsstore.h"
#include "shellstate.h"

namespace {
// A NUL-separated device-tree string list literal, without the literal's own terminator.
template<std::size_t N>
QByteArray dt(const char (&s)[N])
{
    return QByteArray(s, int(N - 1));
}

bool put(const QString &path, const QByteArray &data)
{
    QDir().mkpath(QFileInfo(path).absolutePath());
    QFile f(path);
    if (!f.open(QIODevice::WriteOnly))
        return false;
    f.write(data);
    return true;
}
} // namespace

class TestDevice : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    // ---- profile selection

    void codenameFromDeviceinfo()
    {
        QCOMPARE(Session::codenameFromDeviceinfo(QStringLiteral("deviceinfo_name=\"X\"\ndeviceinfo_codename=\"vendor-board\"\n")),
                 QStringLiteral("vendor-board"));
        QCOMPARE(Session::codenameFromDeviceinfo(QStringLiteral("  deviceinfo_codename='a-b'  ")), QStringLiteral("a-b"));
        QCOMPARE(Session::codenameFromDeviceinfo(QStringLiteral("deviceinfo_codename=plain")), QStringLiteral("plain"));
        QCOMPARE(Session::codenameFromDeviceinfo(QStringLiteral("deviceinfo_arch=\"aarch64\"")), QString());
        QCOMPARE(Session::codenameFromDeviceinfo(QString()), QString());
    }

    void compatibleMatching()
    {
        const QByteArray list = dt("vendor,phone-a\0qcom,msm8916\0");
        const QStringList c = Session::parseCompatible(list);
        QCOMPARE(c, (QStringList{QStringLiteral("vendor,phone-a"), QStringLiteral("qcom,msm8916")}));
        QMap<QString, QStringList> profiles;
        profiles.insert(QStringLiteral("generic-soc"), {QStringLiteral("qcom,msm8916")});
        profiles.insert(QStringLiteral("phone-a"), {QStringLiteral("vendor,phone-a")});
        // The most specific string (the board) wins over the SoC, whatever the map order.
        QCOMPARE(Session::profileForCompatible(c, profiles), QStringLiteral("phone-a"));
        QCOMPARE(Session::profileForCompatible({QStringLiteral("other,board"), QStringLiteral("qcom,msm8916")}, profiles),
                 QStringLiteral("generic-soc"));
        QCOMPARE(Session::profileForCompatible({QStringLiteral("other,board")}, profiles), QString());
        QCOMPARE(Session::profileForCompatible({}, profiles), QString());

        // Two phones on one generic image both listing the SoC: an unknown board on that SoC
        // must not pick either of them.
        QMap<QString, QStringList> shared;
        shared.insert(QStringLiteral("phone-b"), {QStringLiteral("vendor,phone-b"), QStringLiteral("qcom,msm8916")});
        shared.insert(QStringLiteral("phone-c"), {QStringLiteral("vendor,phone-c"), QStringLiteral("qcom,msm8916")});
        QCOMPARE(Session::profileForCompatible({QStringLiteral("other,board"), QStringLiteral("qcom,msm8916")}, shared),
                 QString());
        QCOMPARE(Session::profileForCompatible({QStringLiteral("vendor,phone-c"), QStringLiteral("qcom,msm8916")}, shared),
                 QStringLiteral("phone-c"));
    }

    void systemDeviceNameOrder()
    {
        QTemporaryDir root;
        QVERIFY(root.isValid());
        const QString r = root.path();
        QString source;
        QCOMPARE(Session::systemDeviceName(r, &source), QString()); // nothing at all

        // compatible only: matches a local profile's list
        QVERIFY(put(r + QStringLiteral("/proc/device-tree/compatible"), dt("acme,rocket\0acme,soc\0")));
        QVERIFY(put(r + QStringLiteral("/etc/tessera/devices/acme-rocket.json"),
                    R"({"name": "acme-rocket", "compatible": ["acme,rocket"], "cornerRadius": 20})"));
        QCOMPARE(Session::systemDeviceName(r, &source), QStringLiteral("acme-rocket"));
        QCOMPARE(source, QStringLiteral("compatible"));

        // a deviceinfo codename without a profile falls through to compatible
        QVERIFY(put(r + QStringLiteral("/usr/share/deviceinfo/deviceinfo"), "deviceinfo_codename=\"acme-generic\"\n"));
        QCOMPARE(Session::systemDeviceName(r, &source), QStringLiteral("acme-rocket"));

        // a codename with a profile (bundled or local) wins over compatible
        QVERIFY(put(r + QStringLiteral("/etc/tessera/devices/acme-generic.json"), R"({"name": "acme-generic"})"));
        QCOMPARE(Session::systemDeviceName(r, &source), QStringLiteral("acme-generic"));
        QCOMPARE(source, QStringLiteral("deviceinfo"));
        QVERIFY(put(r + QStringLiteral("/usr/share/deviceinfo/deviceinfo"), "deviceinfo_codename=\"reference\"\n"));
        QCOMPARE(Session::systemDeviceName(r, &source), QStringLiteral("reference")); // bundled

        // the administrator's file beats everything
        QVERIFY(put(r + QStringLiteral("/etc/tessera/device"), "my-choice\n"));
        QCOMPARE(Session::systemDeviceName(r, &source), QStringLiteral("my-choice"));
        QCOMPARE(source, QStringLiteral("file"));

        QVERIFY(Session::profileFiles(r).contains(QStringLiteral("reference")));
        QVERIFY(Session::profileFiles(r).contains(QStringLiteral("acme-rocket")));
    }

    // ---- profile merge

    void mergePartialProfile()
    {
        // Only the corner radius and the volume keys known: everything else from the panel.
        const QVariantMap m = Session::mergeProfile({{QStringLiteral("name"), QStringLiteral("x")},
                                                     {QStringLiteral("cornerRadius"), 20},
                                                     {QStringLiteral("volumeKeysSide"), QStringLiteral("left")}},
                                                    720, 1440, 300);
        QCOMPARE(m.value(QStringLiteral("scale")).toDouble(), 2.0);
        QCOMPARE(m.value(QStringLiteral("logicalWidth")).toInt(), 360);
        QCOMPARE(m.value(QStringLiteral("logicalHeight")).toInt(), 720);
        QCOMPARE(m.value(QStringLiteral("outputScale")).toInt(), 2);
        QCOMPARE(m.value(QStringLiteral("cornerRadius")).toInt(), 20);
        QCOMPARE(m.value(QStringLiteral("volumeKeysSide")).toString(), QStringLiteral("left"));
        QCOMPARE(m.value(QStringLiteral("statusBarHeight")).toInt(), 44);
        QCOMPARE(m.value(QStringLiteral("displayName")).toString(), QStringLiteral("x"));
        QCOMPARE(m.value(QStringLiteral("name")).toString(), QStringLiteral("x"));

        // A profile scale recomputes the logical size from the profile's own panel.
        const QVariantMap s = Session::mergeProfile({{QStringLiteral("physicalWidth"), 1080},
                                                     {QStringLiteral("physicalHeight"), 2400},
                                                     {QStringLiteral("scale"), 3.0}},
                                                    720, 1440, 300);
        QCOMPARE(s.value(QStringLiteral("logicalWidth")).toInt(), 360);
        QCOMPARE(s.value(QStringLiteral("logicalHeight")).toInt(), 800);
        QCOMPARE(s.value(QStringLiteral("outputScale")).toInt(), 3);
        QCOMPARE(s.value(QStringLiteral("scaleSource")).toString(), QStringLiteral("profile"));
    }

    void mergeKeepsCompleteProfilesIntact()
    {
        // Every bundled profile is complete: merging must not change one value it has.
        const QMap<QString, QString> files = Session::profileFiles();
        QVERIFY(files.size() >= 2);
        for (auto it = files.cbegin(); it != files.cend(); ++it) {
            const QVariantMap p = Session::readProfile(it.value());
            QVERIFY2(!p.isEmpty(), qPrintable(it.value()));
            const QVariantMap m = Session::mergeProfile(p, 100, 200, 0);
            for (auto k = p.cbegin(); k != p.cend(); ++k)
                QVERIFY2(m.value(k.key()) == k.value(), qPrintable(it.key() + QLatin1Char('.') + k.key()));
            QCOMPARE(m.value(QStringLiteral("name")).toString(), it.key()); // file name = profile name
        }
    }

    void loadPartialProfileFile()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath(QStringLiteral("small.json"));
        QVERIFY(put(path, R"({"physicalWidth": 480, "physicalHeight": 854, "scale": 1.5, "hasCutout": false})"));
        Session *s = Session::instance();
        QVERIFY(s->loadDevice(path));
        QCOMPARE(s->deviceName(), QStringLiteral("small"));
        QCOMPARE(s->device().value(QStringLiteral("logicalWidth")).toInt(), 320);
        QCOMPARE(s->device().value(QStringLiteral("logicalHeight")).toInt(), 569);
        QCOMPARE(s->device().value(QStringLiteral("outputScale")).toInt(), 2);
        QCOMPARE(s->device().value(QStringLiteral("cornerRadius")).toInt(), 0);
        QVERIFY(!DeviceCapabilities::instance()->hasCutout());
        QVERIFY(s->loadDevice(QStringLiteral("reference")));
        QVERIFY(DeviceCapabilities::instance()->hasCutout());
    }

    // ---- tier rule

    void gpuClass_data()
    {
        QTest::addColumn<QString>("renderer");
        QTest::addColumn<QString>("cls");
        QTest::newRow("freedreno 618") << "FD618" << "high";
        QTest::newRow("freedreno 619") << "FD619" << "high";
        QTest::newRow("adreno blob") << "Adreno (TM) 618" << "high";
        QTest::newRow("adreno 630") << "Adreno (TM) 630" << "high";
        QTest::newRow("adreno 506") << "FD506" << "mid";
        QTest::newRow("adreno 306") << "FD306" << "low";
        QTest::newRow("adreno sysfs") << "Adreno 619" << "high";
        QTest::newRow("mali-g52") << "Mali-G52" << "mid";
        QTest::newRow("mali-g52 r1") << "Mali-G52 r1 (Panfrost)" << "mid";
        QTest::newRow("mali-g57") << "Mali-G57 (Panfrost)" << "high";
        QTest::newRow("mali-g610") << "Mali-G610 (Panfrost)" << "high";
        QTest::newRow("mali-t860") << "Mali-T860 (Panfrost)" << "mid";
        QTest::newRow("mali-t628") << "Mali-T628" << "low";
        QTest::newRow("mali-400") << "Mali-400 MP" << "low";
        QTest::newRow("mali-450") << "Mali450" << "low";
        QTest::newRow("vivante 7000") << "Vivante GC7000 rev 6214" << "mid";
        QTest::newRow("vivante 2000") << "Vivante GC2000 rev 5108" << "low";
        QTest::newRow("vivante sysfs") << "Vivante GC" << "mid";
        QTest::newRow("llvmpipe") << "llvmpipe (LLVM 17.0.6, 256 bits)" << "software";
        QTest::newRow("softpipe") << "softpipe" << "software";
        QTest::newRow("forced") << "software (forced)" << "software";
        QTest::newRow("powervr") << "PowerVR Rogue GE8320" << "low";
        QTest::newRow("desktop") << "Mesa Intel(R) UHD Graphics 620 (KBL GT2)" << "high";
        QTest::newRow("empty") << "" << "unknown";
        QTest::newRow("odd") << "Some New GPU" << "unknown";
    }
    void gpuClass()
    {
        QFETCH(QString, renderer);
        QFETCH(QString, cls);
        QCOMPARE(DeviceCapabilities::gpuClassFor(renderer), cls);
    }

    void tierRule_data()
    {
        QTest::addColumn<QString>("renderer");
        QTest::addColumn<int>("ramMb");
        QTest::addColumn<QString>("tier");
        QTest::newRow("adreno 618, 6 GB") << "FD618" << 5600 << "full";
        QTest::newRow("adreno 618 blob, 8 GB") << "Adreno (TM) 618" << 7500 << "full";
        QTest::newRow("adreno 618, 3 GB") << "FD618" << 2800 << "lite";
        QTest::newRow("adreno 630, 4 GB") << "FD630" << 3700 << "full";
        QTest::newRow("mali-g52, 4 GB") << "Mali-G52" << 3700 << "lite";
        QTest::newRow("mali-g52, 2 GB") << "Mali-G52" << 1900 << "lite";
        QTest::newRow("mali-t860, 4 GB") << "Mali-T860" << 3800 << "lite";
        QTest::newRow("mali-400, 3 GB") << "Mali-400 MP" << 2900 << "minimal";
        QTest::newRow("mali-400, 2 GB") << "Mali-400 MP" << 1900 << "minimal";
        QTest::newRow("vivante 7000, 3 GB") << "Vivante GC7000" << 2900 << "lite";
        QTest::newRow("adreno 306, 1 GB") << "FD306" << 900 << "minimal";
        QTest::newRow("adreno 506, 1 GB") << "FD506" << 1000 << "minimal";
        QTest::newRow("llvmpipe, 8 GB") << "llvmpipe (LLVM 17.0.6, 256 bits)" << 7800 << "minimal";
        QTest::newRow("unknown gpu, 8 GB") << "" << 7800 << "lite";
        QTest::newRow("adreno 619, ram unknown") << "FD619" << 0 << "full";
    }
    void tierRule()
    {
        QFETCH(QString, renderer);
        QFETCH(int, ramMb);
        QFETCH(QString, tier);
        QCOMPARE(DeviceCapabilities::tierFor(DeviceCapabilities::gpuClassFor(renderer), ramMb), tier);
    }

    void memInfo()
    {
        QCOMPARE(DeviceCapabilities::memoryMbFrom(QStringLiteral("MemTotal:        5734512 kB\nMemFree: 1 kB\n")), 5600);
        QCOMPARE(DeviceCapabilities::memoryMbFrom(QStringLiteral("garbage")), 0);
    }

    // ---- tier defaults reach the settings, user choices win

    void tierDefaultsTable()
    {
        // "full" is exactly what every setting defaulted to before tiers existed.
        const QVariantMap full = DeviceCapabilities::tierDefaults(QStringLiteral("full"));
        QCOMPARE(full.value(QStringLiteral("display.blurQuality")).toString(), QStringLiteral("efficient"));
        QCOMPARE(full.value(QStringLiteral("accessibility.reduceTransparency")).toBool(), false);
        QCOMPARE(full.value(QStringLiteral("reduceMotion")).toBool(), false);
        QCOMPARE(full.value(QStringLiteral("voice.wakeWord")).toBool(), true);
        QCOMPARE(full.value(QStringLiteral("apps.prewarm")).toBool(), true);
        QCOMPARE(full.value(QStringLiteral("face.prewarm")).toBool(), true);
        QCOMPARE(full.value(QStringLiteral("display.parallax")).toBool(), true);
        const QVariantMap minimal = DeviceCapabilities::tierDefaults(QStringLiteral("minimal"));
        QCOMPARE(minimal.value(QStringLiteral("accessibility.reduceTransparency")).toBool(), true);
        QCOMPARE(minimal.value(QStringLiteral("reduceMotion")).toBool(), true);
        QCOMPARE(minimal.value(QStringLiteral("apps.prewarm")).toBool(), false);
        // Every tier sets the same keys, so a tier change never leaves a stale default behind.
        for (const QString &t : DeviceCapabilities::tiers())
            QCOMPARE(DeviceCapabilities::tierDefaults(t).keys(), full.keys());
        QCOMPARE(DeviceCapabilities::tierDefaults(QStringLiteral("nonsense")), full);
    }

    void settingsDefaultsFollowTier_data()
    {
        QTest::addColumn<QString>("tier");
        QTest::addColumn<bool>("reduceTransparency");
        QTest::addColumn<bool>("reduceMotion");
        QTest::addColumn<bool>("wakeWord");
        QTest::addColumn<bool>("parallax");
        QTest::addColumn<bool>("prewarm");
        QTest::addColumn<bool>("facePrewarm");
        QTest::newRow("full") << "full" << false << false << true << true << true << true;
        QTest::newRow("lite") << "lite" << false << false << false << false << true << false;
        QTest::newRow("minimal") << "minimal" << true << true << false << false << false << false;
    }
    void settingsDefaultsFollowTier()
    {
        QFETCH(QString, tier);
        QFETCH(bool, reduceTransparency);
        QFETCH(bool, reduceMotion);
        QFETCH(bool, wakeWord);
        QFETCH(bool, parallax);
        QFETCH(bool, prewarm);
        QFETCH(bool, facePrewarm);
        DeviceCapabilities *caps = DeviceCapabilities::instance();
        LiveSettings *live = LiveSettings::instance();
        ShellState *state = ShellState::instance();
        state->reset();
        qputenv("TESSERA_FAKE_CAPS", "tier=" + tier.toLatin1());
        caps->reloadOverrides();
        QCOMPARE(caps->tier(), tier);
        QCOMPARE(caps->tierReason(), QStringLiteral("env"));
        QCOMPARE(live->reduceTransparency(), reduceTransparency);
        QCOMPARE(live->voiceWakeWord(), wakeWord);
        QCOMPARE(live->parallax(), parallax);
        QCOMPARE(live->appPrewarm(), prewarm);
        QCOMPARE(live->facePrewarm(), facePrewarm);
        QCOMPARE(live->blurQuality(), QStringLiteral("efficient"));
        QCOMPARE(state->property("reduceMotion").toBool(), reduceMotion);
        QCOMPARE(SettingsStore::instance()->defaultValue(QStringLiteral("voice.wakeWord")).toBool(), wakeWord);
        qunsetenv("TESSERA_FAKE_CAPS");
        caps->reloadOverrides();
        QCOMPARE(caps->tier(), QStringLiteral("full"));
        state->reset();
    }

    void userChoiceBeatsTierDefault()
    {
        DeviceCapabilities *caps = DeviceCapabilities::instance();
        SettingsStore *store = SettingsStore::instance();
        LiveSettings *live = LiveSettings::instance();
        ShellState *state = ShellState::instance();
        QTemporaryDir dir;
        // The user turned transparency back on and reduce motion off on a minimal phone.
        store->setValue(QStringLiteral("accessibility.reduceTransparency"), false);
        QSettings conf(dir.filePath(QStringLiteral("shell.conf")), QSettings::IniFormat);
        conf.setValue(QStringLiteral("reduceMotion"), false);
        conf.sync();
        state->setConfigFile(dir.filePath(QStringLiteral("shell.conf")));
        qputenv("TESSERA_FAKE_CAPS", "gpu=Mali-400 MP,ramMb=2048");
        caps->reloadOverrides();
        QCOMPARE(caps->tier(), QStringLiteral("minimal"));
        QCOMPARE(caps->gpuClass(), QStringLiteral("low"));
        QVERIFY(!live->reduceTransparency());       // stored: wins
        QVERIFY(!state->property("reduceMotion").toBool()); // in shell.conf: wins
        QVERIFY(!live->voiceWakeWord());            // not stored: the tier's default
        // Removing the choice brings the default back.
        store->remove(QStringLiteral("accessibility.reduceTransparency"));
        QVERIFY(live->reduceTransparency());
        // The default was never written to the file.
        QSettings check(dir.filePath(QStringLiteral("shell.conf")), QSettings::IniFormat);
        QCOMPARE(check.allKeys(), QStringList{QStringLiteral("reduceMotion")});
        state->setConfigFile(QString());
        qunsetenv("TESSERA_FAKE_CAPS");
        caps->reloadOverrides();
        state->reset();
        QCOMPARE(caps->tier(), QStringLiteral("full"));
        QVERIFY(!live->reduceTransparency());
    }

    // ---- capability layers

    void capsSyntax()
    {
        const QVariantMap m = DeviceCapabilities::parseCaps(
            QStringLiteral("tier=lite,gpu=llvmpipe (LLVM 17.0.6, 256 bits),camera=0,modem=no,haptics=1,ramMb=1024,bigCores=4,6-7"));
        QCOMPARE(m.value(QStringLiteral("tier")).toString(), QStringLiteral("lite"));
        QCOMPARE(m.value(QStringLiteral("gpu")).toString(), QStringLiteral("llvmpipe (LLVM 17.0.6, 256 bits)"));
        QCOMPARE(m.value(QStringLiteral("camera")).toBool(), false);
        QCOMPARE(m.value(QStringLiteral("modem")).toBool(), false);
        QCOMPARE(m.value(QStringLiteral("haptics")).toBool(), true);
        QCOMPARE(m.value(QStringLiteral("ramMb")).toInt(), 1024);
        QCOMPARE(CpuTopology::parseCpuList(m.value(QStringLiteral("bigCores")).toString()), (QList<int>{4, 6, 7}));
        QVERIFY(DeviceCapabilities::parseCaps(QString()).isEmpty());
    }

    void layersEnvProfileProbe()
    {
        DeviceCapabilities *caps = DeviceCapabilities::instance();
        // Mock: a capable phone.
        QVERIFY(caps->hasCamera() && caps->hasModem() && caps->hasHaptics() && caps->probed());
        QCOMPARE(caps->gpuClass(), QStringLiteral("high"));
        QCOMPARE(caps->bigCores(), (QList<int>{6, 7}));
        // Profile layer: capabilities object, tier, cutout.
        QTemporaryDir dir;
        const QString path = dir.filePath(QStringLiteral("nocam.json"));
        QVERIFY(put(path, R"({"physicalWidth": 720, "physicalHeight": 1440, "scale": 2, "tier": "lite",
                             "capabilities": {"camera": false, "modem": false, "gpu": "Mali-400 MP"}})"));
        Session::instance()->loadDevice(path);
        QVERIFY(!caps->hasCamera());
        QVERIFY(!caps->hasModem());
        QVERIFY(caps->hasHaptics()); // probe layer
        QVERIFY(!caps->hasCutout()); // no cutout geometry
        QCOMPARE(caps->tier(), QStringLiteral("lite")); // profile tier beats the low GPU
        QCOMPARE(caps->tierReason(), QStringLiteral("profile"));
        QCOMPARE(caps->gpuClass(), QStringLiteral("low"));
        QVERIFY(caps->capsString().contains(QLatin1String("camera=0")));
        // Env beats the profile.
        qputenv("TESSERA_FAKE_CAPS", "camera=1,tier=minimal");
        caps->reloadOverrides();
        QVERIFY(caps->hasCamera());
        QCOMPARE(caps->tier(), QStringLiteral("minimal"));
        qunsetenv("TESSERA_FAKE_CAPS");
        Session::instance()->loadDevice(QStringLiteral("reference"));
        QCOMPARE(caps->tier(), QStringLiteral("full"));
        QVERIFY(caps->hasCamera());
    }

    void cpuTopology()
    {
        QCOMPARE(CpuTopology::parseCpuList(QStringLiteral("0-5")), (QList<int>{0, 1, 2, 3, 4, 5}));
        QCOMPARE(CpuTopology::parseCpuList(QStringLiteral("0,2-3,2")), (QList<int>{0, 2, 3}));
        QCOMPARE(CpuTopology::parseCpuList(QStringLiteral("x")), QList<int>());
        QCOMPARE(CpuTopology::cpuListString({0, 1, 2, 4, 6, 7}), QStringLiteral("0-2,4,6-7"));

        QTemporaryDir dir;
        const auto policy = [&](const char *name, const char *cpus, const char *khz) {
            QVERIFY(put(dir.filePath(QLatin1String(name) + QStringLiteral("/related_cpus")), cpus));
            QVERIFY(put(dir.filePath(QLatin1String(name) + QStringLiteral("/cpuinfo_max_freq")), khz));
        };
        // 6 little + 2 big (a common mid-range layout)
        policy("policy0", "0 1 2 3 4 5\n", "1804800\n");
        policy("policy6", "6 7\n", "2208000\n");
        QList<CpuCluster> c = CpuTopology::probe(dir.path());
        QCOMPARE(c.size(), 2);
        QCOMPARE(CpuTopology::bigCores(c), (QList<int>{6, 7}));
        // a prime core: everything above the slowest cluster
        QTemporaryDir tri;
        for (const auto &[n, cpus, khz] : {std::tuple{"policy0", "0 1 2 3", "1785600"}, std::tuple{"policy4", "4 5 6", "2419200"},
                                           std::tuple{"policy7", "7", "2841600"}}) {
            QVERIFY(put(tri.filePath(QLatin1String(n) + QStringLiteral("/related_cpus")), cpus));
            QVERIFY(put(tri.filePath(QLatin1String(n) + QStringLiteral("/cpuinfo_max_freq")), khz));
        }
        QCOMPARE(CpuTopology::bigCores(CpuTopology::probe(tri.path())), (QList<int>{4, 5, 6, 7}));
        // one cluster (A53 quad): no big cores, nothing gets pinned
        QCOMPARE(CpuTopology::bigCores({CpuCluster{{0, 1, 2, 3}, 1200000}}), QList<int>());
        QCOMPARE(CpuTopology::bigCores({}), QList<int>());
    }

    void sysfsProbes()
    {
        QTemporaryDir root;
        const QString r = root.path();
        QCOMPARE(DeviceCapabilities::probeGpuSysfs(r).renderer, QString());
        QVERIFY(!DeviceCapabilities::probeCameraSysfs(r));
        QVERIFY(!DeviceCapabilities::probeHapticsSysfs(r));

        QVERIFY(put(r + QStringLiteral("/sys/bus/platform/drivers/adreno/3d00000.gpu/of_node/compatible"),
                    dt("qcom,adreno-619.0\0qcom,adreno\0")));
        QVERIFY(put(r + QStringLiteral("/sys/bus/platform/drivers/adreno/uevent"), ""));
        const DeviceCapabilities::Gpu g = DeviceCapabilities::probeGpuSysfs(r);
        QCOMPARE(g.renderer, QStringLiteral("Adreno 619"));
        QCOMPARE(g.driver, QStringLiteral("adreno"));
        QCOMPARE(DeviceCapabilities::gpuClassFor(g.renderer), QStringLiteral("high"));

        QTemporaryDir lima;
        QVERIFY(put(lima.path() + QStringLiteral("/sys/bus/platform/drivers/lima/1c40000.gpu/of_node/compatible"),
                    dt("allwinner,sun50i-a64-mali\0arm,mali-400\0")));
        QCOMPARE(DeviceCapabilities::gpuClassFor(DeviceCapabilities::probeGpuSysfs(lima.path()).renderer), QStringLiteral("low"));

        // camera: SoC capture nodes alone are no camera, a sensor subdevice is
        QVERIFY(put(r + QStringLiteral("/sys/class/video4linux/video0/name"), "msm_vfe0_rdi0\n"));
        QVERIFY(!DeviceCapabilities::probeCameraSysfs(r));
        QVERIFY(put(r + QStringLiteral("/sys/class/video4linux/v4l-subdev12/name"), "imx582 1-001a\n"));
        QVERIFY(DeviceCapabilities::probeCameraSysfs(r));

        // haptics: an input device with force feedback
        QVERIFY(put(r + QStringLiteral("/sys/class/input/input3/capabilities/ff"), "0\n"));
        QVERIFY(!DeviceCapabilities::probeHapticsSysfs(r));
        QVERIFY(put(r + QStringLiteral("/sys/class/input/input4/capabilities/ff"), "107030000 0\n"));
        QVERIFY(DeviceCapabilities::probeHapticsSysfs(r));

        // sensors
        QVERIFY(put(r + QStringLiteral("/sys/bus/iio/devices/iio:device0/in_illuminance_raw"), "12\n"));
        QVERIFY(put(r + QStringLiteral("/sys/bus/iio/devices/iio:device1/in_accel_x_raw"), "1\n"));
        const DeviceCapabilities::Sensors s = DeviceCapabilities::probeSensorsSysfs(r);
        QVERIFY(s.ambientLight);
        QVERIFY(s.accelerometer);
        QVERIFY(!s.proximity);
    }
};

QTEST_MAIN(TestDevice)
#include "tst_device.moc"
