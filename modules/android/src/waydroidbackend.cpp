// SPDX-License-Identifier: GPL-3.0-or-later
#include "waydroidbackend.h"

#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusServiceWatcher>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QFileSystemWatcher>
#include <QLoggingCategory>
#include <QRegularExpression>
#include <QSet>
#include <QSaveFile>
#include <QStandardPaths>
#include <cmath>
#include <memory>

#include "appmodel.h"
#include "desktopentry.h"
#include "session.h"

Q_LOGGING_CATEGORY(lcWaydroid, "tessera.android")

namespace {
const QString kPrefix = QStringLiteral("waydroid.");
const QString kSessionName = QStringLiteral("id.waydro.Session");
const QString kContainerName = QStringLiteral("id.waydro.Container");

QString envOr(const char *name, const QString &fallback)
{
    return qEnvironmentVariableIsSet(name) ? qEnvironmentVariable(name) : fallback;
}
} // namespace

WaydroidBackend::WaydroidBackend(QObject *parent)
    : AndroidBackend(parent)
{
    m_bin = envOr("TESSERA_WAYDROID_BIN", QStandardPaths::findExecutable(QStringLiteral("waydroid")));
    m_devDir = envOr("TESSERA_ANDROID_DEV_DIR", QStringLiteral("/dev"));
    m_cfgPath = envOr("TESSERA_WAYDROID_CFG", QStringLiteral("/var/lib/waydroid/waydroid.cfg"));
    m_appsDir = envOr("TESSERA_ANDROID_APPS_DIR",
                      QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + QStringLiteral("/applications"));
    m_helper = envOr("TESSERA_ANDROID_SETUP_HELPER", QStringLiteral("/usr/libexec/tessera/tessera-android-setup"));
    m_pkexec = envOr("TESSERA_ANDROID_PKEXEC", QStringLiteral("pkexec"));
    m_checkContainer = qEnvironmentVariable("TESSERA_ANDROID_CONTAINER_CHECK") != u"0";
    if (qEnvironmentVariableIntValue("TESSERA_ANDROID_START_TIMEOUT_MS") > 0)
        m_startTimeoutMs = qEnvironmentVariableIntValue("TESSERA_ANDROID_START_TIMEOUT_MS");
    if (qEnvironmentVariableIntValue("TESSERA_ANDROID_SETUP_STALL_MS") > 0)
        m_setupStallMs = qEnvironmentVariableIntValue("TESSERA_ANDROID_SETUP_STALL_MS");
    m_storeApk = envOr("TESSERA_ANDROID_STORE_APK", QStringLiteral("/var/lib/tessera/android/store/F-Droid.apk"));
    m_bundledStoreApk = envOr("TESSERA_ANDROID_BUNDLED_STORE_APK",
                              QStringLiteral("/usr/share/tessera/android/store/F-Droid.apk"));
    m_bundledDir = envOr("TESSERA_ANDROID_BUNDLED_DIR", QStringLiteral("/usr/share/waydroid-extra/images"));
    // The boot estimate: how long the last boot took on this phone.
    if (qEnvironmentVariableIntValue("TESSERA_ANDROID_BOOT_MS") > 0) {
        m_expectedBootMs = qEnvironmentVariableIntValue("TESSERA_ANDROID_BOOT_MS");
    } else if (!bootTimeFile().isEmpty()) {
        QFile f(bootTimeFile());
        if (f.open(QIODevice::ReadOnly)) {
            const int ms = f.readAll().trimmed().toInt();
            if (ms > 0)
                m_expectedBootMs = qBound(3000, ms, 180000);
        }
    }
    m_bootTick.setInterval(250);
    connect(&m_bootTick, &QTimer::timeout, this, [this] {
        if (state() != u"starting") {
            m_bootTick.stop();
            return;
        }
        Q_EMIT startProgress(bootPercent(m_bootClock.elapsed(), m_expectedBootMs), m_bootMessage);
    });
    // The helper prints at least one line a second while it downloads; unpacking a 1 GB image is
    // the longest silence. Past this it hangs: say so instead of showing a frozen bar for ever.
    m_setupFlush.setSingleShot(true);
    m_setupFlush.setInterval(150);
    connect(&m_setupFlush, &QTimer::timeout, this, [this] {
        if (!m_setup || !m_setupBuf.startsWith("[Downloading]"))
            return;
        const QString line = QString::fromUtf8(m_setupBuf);
        m_setupBuf.clear();
        if (m_setupProgress.feed(line))
            Q_EMIT setupProgress(m_setupProgress.percent, m_setupProgress.message);
    });
    m_setupStall.setSingleShot(true);
    connect(&m_setupStall, &QTimer::timeout, this, [this] {
        if (m_setup)
            finishSetup(-1, QStringLiteral("Android setup stopped responding. Check the internet connection and try again."));
    });

    m_pollTimer.setInterval(2000);
    connect(&m_pollTimer, &QTimer::timeout, this, &WaydroidBackend::pollReady);
    m_startTimeout.setSingleShot(true);
    connect(&m_startTimeout, &QTimer::timeout, this, [this] {
        if (state() != u"starting")
            return;
        qCWarning(lcWaydroid) << "Android did not finish starting in" << m_startTimeoutMs << "ms";
        stopSession();
        setState(QStringLiteral("error"), QStringLiteral("Android did not finish starting"));
    });
    m_stopKill.setSingleShot(true);
    m_stopKill.setInterval(15000);
    connect(&m_stopKill, &QTimer::timeout, this, [this] {
        if (!m_session)
            return;
        m_session->terminate();
        QTimer::singleShot(5000, m_session, [p = m_session] {
            if (p)
                p->kill();
        });
    });
    m_rescanTimer.setSingleShot(true);
    m_rescanTimer.setInterval(250);
    connect(&m_rescanTimer, &QTimer::timeout, this, &WaydroidBackend::rescanApps);

    QDBusConnection bus = QDBusConnection::sessionBus();
    if (bus.isConnected()) {
        m_sessionWatcher = new QDBusServiceWatcher(kSessionName, bus,
                                                   QDBusServiceWatcher::WatchForRegistration
                                                       | QDBusServiceWatcher::WatchForUnregistration,
                                                   this);
        connect(m_sessionWatcher, &QDBusServiceWatcher::serviceRegistered, this, [this] {
            m_sessionOnBus = true;
            if (state() == u"stopped" || state() == u"error")
                enterStarting(); // adopt a session started outside the shell
        });
        connect(m_sessionWatcher, &QDBusServiceWatcher::serviceUnregistered, this, [this] {
            m_sessionOnBus = false;
            if (!m_session && (state() == u"starting" || state() == u"running")) {
                m_pollTimer.stop();
                m_startTimeout.stop();
                setState(QStringLiteral("stopped"));
            }
        });
        if (bus.interface())
            m_sessionOnBus = bus.interface()->isServiceRegistered(kSessionName);
    }
    probe();
}

WaydroidBackend::~WaydroidBackend()
{
    // Our session, the setup helper and any CLI call still running.
    const auto processes = findChildren<QProcess *>(Qt::FindDirectChildrenOnly);
    for (QProcess *p : processes) {
        p->disconnect(this);
        if (p->state() != QProcess::NotRunning) {
            p->kill();
            p->waitForFinished(1000);
        }
    }
}

// ------------------------------------------------------------------ pure helpers

QString WaydroidBackend::variantFromConfig(const QString &cfgText)
{
    static const QRegularExpression re(QStringLiteral("^\\s*system_ota\\s*=\\s*(.*)$"),
                                       QRegularExpression::MultilineOption);
    const QString ota = re.match(cfgText).captured(1).toLower();
    if (ota.contains(u"gapps"))
        return QStringLiteral("gapps");
    if (ota.contains(u"vanilla"))
        return QStringLiteral("vanilla");
    // Preinstalled images have no channel ("None"); the ones Tessera ships are without Google apps.
    if (imagesPathFromConfig(cfgText).contains(u"waydroid-extra/images"))
        return QStringLiteral("vanilla");
    return QString();
}

QStringList WaydroidBackend::packagesFromAppList(const QString &output)
{
    QStringList out;
    static const QRegularExpression re(QStringLiteral("^\\s*packageName:\\s*(\\S+)\\s*$"),
                                       QRegularExpression::MultilineOption);
    auto it = re.globalMatch(output);
    while (it.hasNext())
        out << it.next().captured(1);
    return out;
}

int WaydroidBackend::bootPercent(qint64 elapsedMs, int expectedMs)
{
    if (elapsedMs <= 0)
        return 0;
    const double x = double(elapsedMs) / double(qMax(1, expectedMs));
    return qBound(0, qRound(95.0 * (1.0 - std::exp(-3.0 * x))), 95);
}

QString WaydroidBackend::bootTimeFile() const
{
    // Ephemeral sessions (tests, screenshots) remember nothing.
    if (Session::instance()->ephemeral())
        return QString();
    return Session::instance()->dataDir() + QStringLiteral("/android-boot-ms");
}

bool WaydroidBackend::bundledImages() const
{
    const QDir d(m_bundledDir);
    return d.exists(QStringLiteral("system.img")) && d.exists(QStringLiteral("vendor.img"));
}

QString WaydroidBackend::imagesPathFromConfig(const QString &cfgText)
{
    static const QRegularExpression re(QStringLiteral("^\\s*images_path\\s*=\\s*(\\S.*?)\\s*$"),
                                       QRegularExpression::MultilineOption);
    return re.match(cfgText).captured(1);
}

QHash<QString, QString> WaydroidBackend::parseStatus(const QString &output)
{
    QHash<QString, QString> out;
    for (const QString &line : output.split(QLatin1Char('\n'))) {
        const int colon = line.indexOf(QLatin1Char(':'));
        if (colon <= 0)
            continue;
        const QString key = line.left(colon).trimmed();
        if (key.isEmpty())
            continue;
        out.insert(key, line.mid(colon + 1).trimmed());
    }
    return out;
}

WaydroidBackend::SetupLine WaydroidBackend::parseSetupLine(const QString &line)
{
    SetupLine r;
    const QString t = line.trimmed();
    // The packaged helper (packaging/android/tessera-android-setup) reports stages and errors with
    // its own prefix and passes waydroid's download progress through; spec 5's PROGRESS / ERROR
    // lines are understood as well.
    static const QString kHelper = QStringLiteral("tessera-android-setup: ");
    if (t.startsWith(kHelper)) {
        const QString rest = t.mid(kHelper.size());
        if (rest.startsWith(u"stage=init")) {
            r.progress = true;
            r.percent = 2;
            r.message = QStringLiteral("Downloading Android");
        } else if (rest.startsWith(u"stage=container")) {
            r.progress = true;
            r.percent = 95;
            r.message = QStringLiteral("Starting Android");
        } else if (rest.startsWith(u"stage=done")) {
            r.progress = true;
            r.percent = 100;
            r.message = QStringLiteral("Done");
        } else if (rest.startsWith(u"error=")) {
            r.error = true;
            r.message = rest.section(QLatin1Char(' '), 1).trimmed();
        }
        return r;
    }
    if (t.startsWith(u"[Downloading]")) {
        // "[Downloading] 120.54 MB/1007.42 MB" (waydroid init): 2..90 % of the whole setup.
        static const QRegularExpression dl(QStringLiteral("^\\[Downloading\\]\\s+([0-9.]+)\\s*MB\\s*/\\s*([0-9.]+)\\s*MB"));
        const auto m = dl.match(t);
        const double done = m.hasMatch() ? m.captured(1).toDouble() : 0;
        const double total = m.hasMatch() ? m.captured(2).toDouble() : 0;
        if (total > 0) {
            r.progress = true;
            r.percent = 2 + int(88.0 * qBound(0.0, done / total, 1.0));
            r.message = QStringLiteral("Downloading Android (%1 of %2 MB)").arg(qRound(done)).arg(qRound(total));
        }
        return r;
    }
    if (t.startsWith(u"PROGRESS ")) {
        static const QRegularExpression re(QStringLiteral("^PROGRESS\\s+(\\d+)\\s*(.*)$"));
        const auto m = re.match(t);
        if (!m.hasMatch())
            return r;
        r.progress = true;
        r.percent = qBound(0, m.captured(1).toInt(), 100);
        r.message = m.captured(2).trimmed();
    } else if (t.startsWith(u"ERROR")) {
        r.error = true;
        r.message = t.mid(5).trimmed();
    }
    return r;
}

bool WaydroidBackend::isPackageName(const QString &name)
{
    static const QRegularExpression re(QStringLiteral("^[A-Za-z][A-Za-z0-9_]*(\\.[A-Za-z0-9_]+)+$"));
    return re.match(name).hasMatch();
}

QList<AndroidApp> WaydroidBackend::scanApps(const QString &dir)
{
    QList<AndroidApp> apps;
    const QDir d(dir);
    if (!d.exists())
        return apps;
    for (const QString &file : d.entryList({QStringLiteral("waydroid.*.desktop")}, QDir::Files, QDir::Name)) {
        const QString id = file.chopped(int(sizeof(".desktop") - 1));
        const QString pkg = id.mid(kPrefix.size());
        if (!isPackageName(pkg))
            continue;
        const DesktopEntry e = DesktopEntry::parse(d.filePath(file), id);
        if (!e.valid || e.noDisplay || e.hidden)
            continue;
        apps << AndroidApp{pkg, e.name.isEmpty() ? pkg : e.name, id, e.icon, QString()};
    }
    std::sort(apps.begin(), apps.end(), [](const AndroidApp &a, const AndroidApp &b) {
        return a.label.compare(b.label, Qt::CaseInsensitive) < 0;
    });
    return apps;
}

QString WaydroidBackend::lastLine(const QString &text) const
{
    const QStringList lines = text.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
    for (auto it = lines.crbegin(); it != lines.crend(); ++it) {
        QString l = it->trimmed();
        // waydroid prefixes log lines with "[hh:mm:ss] "
        static const QRegularExpression stamp(QStringLiteral("^\\[[0-9:]+\\]\\s*"));
        l.remove(stamp);
        if (!l.isEmpty())
            return l;
    }
    return QString();
}

// ------------------------------------------------------------------ probing

QString WaydroidBackend::unsupportedReason() const
{
    if (m_bin.isEmpty() || !QFileInfo(m_bin).isExecutable())
        return QStringLiteral("Waydroid is not installed");
    const QDir dev(m_devDir);
    const bool binder = dev.exists(QStringLiteral("binder")) || dev.exists(QStringLiteral("anbox-binder"))
        || dev.exists(QStringLiteral("binderfs"));
    if (!binder)
        return QStringLiteral("This kernel has no binder support");
    return QString();
}

void WaydroidBackend::probe()
{
    if (m_setup)
        return; // the helper is still writing images
    const QString unsupported = unsupportedReason();
    if (!unsupported.isEmpty()) {
        setVariant(QString());
        setState(QStringLiteral("unsupported"), unsupported);
        return;
    }
    QFile cfg(m_cfgPath);
    QString text;
    if (cfg.open(QIODevice::ReadOnly))
        text = QString::fromUtf8(cfg.readAll());
    QString images = imagesPathFromConfig(text);
    if (images.isEmpty())
        images = QFileInfo(m_cfgPath).absolutePath() + QStringLiteral("/images");
    const QDir imgDir(images);
    if (text.isEmpty() || !imgDir.exists(QStringLiteral("system.img")) || !imgDir.exists(QStringLiteral("vendor.img"))) {
        setVariant(QString());
        setState(QStringLiteral("not-installed"));
        return;
    }
    setVariant(variantFromConfig(text));
    rescanApps();
    if (m_session || state() == u"starting" || state() == u"running")
        return;
    if (m_sessionOnBus)
        enterStarting();
    else
        setState(QStringLiteral("stopped"));
}

bool WaydroidBackend::containerServiceUp() const
{
    if (!m_checkContainer)
        return true;
    QDBusConnection sys = QDBusConnection::systemBus();
    return sys.isConnected() && sys.interface() && sys.interface()->isServiceRegistered(kContainerName);
}

// ------------------------------------------------------------------ CLI

QProcess *WaydroidBackend::runCli(const QStringList &args, std::function<void(int, const QString &)> done, int timeoutMs)
{
    auto *p = new QProcess(this);
    p->setProgram(m_bin);
    p->setArguments(args);
    p->setEnvironment(AppModel::childEnvironment());
    p->setProcessChannelMode(QProcess::MergedChannels);
    p->setStandardInputFile(QProcess::nullDevice());
    auto finished = std::make_shared<bool>(false);
    auto finish = [p, done, finished](int code) {
        if (*finished)
            return;
        *finished = true;
        const QString out = QString::fromUtf8(p->readAll());
        p->deleteLater();
        if (done)
            done(code, out);
    };
    connect(p, &QProcess::finished, this, [finish](int code, QProcess::ExitStatus status) {
        finish(status == QProcess::NormalExit ? code : -1);
    });
    connect(p, &QProcess::errorOccurred, this, [finish](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart)
            finish(-1);
    });
    QTimer::singleShot(timeoutMs, p, [p] { p->kill(); });
    p->start();
    return p;
}

// ------------------------------------------------------------------ session

void WaydroidBackend::enterStarting()
{
    m_bootMessage = QStringLiteral("Starting Android…");
    m_bootClock.start();
    m_bootTick.start();
    setState(QStringLiteral("starting"));
    Q_EMIT startProgress(0, m_bootMessage);
    m_startTimeout.start(m_startTimeoutMs);
    m_pollTimer.start();
}

void WaydroidBackend::startSession()
{
    const QString s = state();
    if (s != u"stopped" && s != u"error")
        return;
    if (variant().isEmpty() && s == u"error") {
        // A failed setup: nothing to start.
        probe();
        if (state() != u"stopped")
            return;
    }
    if (!containerServiceUp()) {
        setState(QStringLiteral("error"), QStringLiteral("The Android container service is not running"));
        return;
    }
    m_stopRequested = false;
    m_sessionTail.clear();
    m_sessionBuf.clear();
    m_session = new QProcess(this);
    m_session->setProgram(m_bin);
    m_session->setArguments({QStringLiteral("session"), QStringLiteral("start")});
    // WAYLAND_DISPLAY = our socket: Android windows map on this compositor.
    m_session->setEnvironment(AppModel::childEnvironment());
    m_session->setProcessChannelMode(QProcess::MergedChannels);
    m_session->setStandardInputFile(QProcess::nullDevice());
    connect(m_session, &QProcess::readyRead, this, &WaydroidBackend::onSessionOutput);
    connect(m_session, &QProcess::finished, this, [this](int code, QProcess::ExitStatus st) {
        onSessionFinished(st == QProcess::NormalExit ? code : -1);
    });
    connect(m_session, &QProcess::errorOccurred, this, [this](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart)
            onSessionFinished(-1);
    });
    qCInfo(lcWaydroid) << "starting Android session";
    enterStarting();
    m_session->start();
}

void WaydroidBackend::onSessionOutput()
{
    if (!m_session)
        return;
    m_sessionBuf += m_session->readAll();
    int nl;
    while ((nl = m_sessionBuf.indexOf('\n')) >= 0) {
        const QString line = QString::fromUtf8(m_sessionBuf.left(nl)).trimmed();
        m_sessionBuf.remove(0, nl + 1);
        if (line.isEmpty())
            continue;
        qCInfo(lcWaydroid).noquote() << "session:" << line;
        m_sessionTail = lastLine(line);
        if (line.contains(u"is ready"))
            becomeRunning();
    }
}

void WaydroidBackend::onSessionFinished(int exitCode)
{
    if (!m_session)
        return;
    onSessionOutput();
    m_session->deleteLater();
    m_session = nullptr;
    m_stopKill.stop();
    qCInfo(lcWaydroid) << "Android session process ended, exit" << exitCode;
    if (m_stopRequested || state() == u"stopped") {
        m_pollTimer.stop();
        m_startTimeout.stop();
        if (state() != u"error") // a boot timeout stops the session but stays an error
            setState(QStringLiteral("stopped"));
        return;
    }
    if (m_sessionTail.contains(u"already running")) {
        // Someone else (waydroid app launch) won the race: adopt their session.
        if (state() != u"running")
            enterStarting();
        return;
    }
    m_pollTimer.stop();
    m_startTimeout.stop();
    if (state() == u"starting")
        setState(QStringLiteral("error"), m_sessionTail.isEmpty() ? QStringLiteral("Android session ended unexpectedly")
                                                                  : m_sessionTail);
    else
        setState(QStringLiteral("stopped"));
}

void WaydroidBackend::pollReady()
{
    if (state() != u"starting" || m_probeProc)
        return;
    m_probeProc = runCli({QStringLiteral("status")}, [this](int, const QString &out) {
        m_probeProc = nullptr;
        if (state() != u"starting")
            return;
        if (parseStatus(out).value(QStringLiteral("Session")) != u"RUNNING")
            return;
        // The container is up; what is left is Android's own boot.
        m_bootMessage = QStringLiteral("Loading Android…");
        // The platform service answers only after Android has booted.
        m_probeProc = runCli({QStringLiteral("app"), QStringLiteral("list")}, [this](int code, const QString &list) {
            m_probeProc = nullptr;
            if (code == 0 && list.contains(u"packageName"))
                becomeRunning();
        }, 10000);
    }, 10000);
}

void WaydroidBackend::becomeRunning()
{
    if (state() != u"starting")
        return;
    m_pollTimer.stop();
    m_startTimeout.stop();
    m_bootTick.stop();
    const qint64 took = m_bootClock.isValid() ? m_bootClock.elapsed() : 0;
    qCInfo(lcWaydroid) << "Android is running after" << took << "ms";
    if (took > 0) {
        m_expectedBootMs = int(qBound(qint64(3000), took, qint64(180000)));
        if (!bootTimeFile().isEmpty()) {
            QDir().mkpath(QFileInfo(bootTimeFile()).absolutePath());
            QSaveFile f(bootTimeFile());
            if (f.open(QIODevice::WriteOnly)) {
                f.write(QByteArray::number(m_expectedBootMs));
                f.commit();
            }
        }
    }
    Q_EMIT startProgress(100, QStringLiteral("Android is running"));
    setState(QStringLiteral("running"));
    rescanApps();
    checkMultiWindow();
}

void WaydroidBackend::checkMultiWindow()
{
    const QString key = QStringLiteral("persist.waydroid.multi_windows");
    runCli({QStringLiteral("prop"), QStringLiteral("get"), key}, [this, key](int code, const QString &out) {
        if (code != 0 || lastLine(out) == u"true")
            return;
        qCInfo(lcWaydroid) << "enabling multi-window mode; applies from the next session";
        runCli({QStringLiteral("prop"), QStringLiteral("set"), key, QStringLiteral("true")}, nullptr);
    });
}

void WaydroidBackend::stopSession()
{
    if (state() != u"starting" && state() != u"running")
        return;
    m_stopRequested = true;
    m_pollTimer.stop();
    m_startTimeout.stop();
    qCInfo(lcWaydroid) << "stopping Android session";
    runCli({QStringLiteral("session"), QStringLiteral("stop")}, [this](int, const QString &) {
        if (!m_session && (state() == u"starting" || state() == u"running"))
            setState(QStringLiteral("stopped"));
    }, 20000);
    if (m_session)
        m_stopKill.start();
}

void WaydroidBackend::shutdown()
{
    if (!m_session)
        return;
    m_stopRequested = true;
    QProcess p;
    p.setProgram(m_bin);
    p.setArguments({QStringLiteral("session"), QStringLiteral("stop")});
    p.setEnvironment(AppModel::childEnvironment());
    p.startDetached();
}

// ------------------------------------------------------------------ apps

void WaydroidBackend::rescanApps()
{
    if (!m_appsWatcher) {
        m_appsWatcher = new QFileSystemWatcher(this);
        connect(m_appsWatcher, &QFileSystemWatcher::directoryChanged, this, [this] { m_rescanTimer.start(); });
    }
    if (QFileInfo(m_appsDir).isDir() && !m_appsWatcher->directories().contains(m_appsDir))
        m_appsWatcher->addPath(m_appsDir);
    setApps(scanApps(m_appsDir));
}

void WaydroidBackend::queryPackage(const QString &packageName, std::function<void(bool)> done)
{
    runCli({QStringLiteral("app"), QStringLiteral("list")}, [done, packageName](int code, const QString &out) {
        done(code == 0 && packagesFromAppList(out).contains(packageName));
    }, 20000);
}

void WaydroidBackend::ensureLauncher(const QString &packageName, const QString &label)
{
    if (!isPackageName(packageName) || m_appsDir.isEmpty())
        return;
    // The file waydroid itself writes once the app is installed (same name, same Exec): it
    // replaces this one then, and removes it at a boot that finds the app missing.
    const QString path = m_appsDir + QLatin1Char('/') + kPrefix + packageName + QStringLiteral(".desktop");
    if (QFileInfo::exists(path))
        return;
    QDir().mkpath(m_appsDir);
    QSaveFile f(path);
    if (!f.open(QIODevice::WriteOnly))
        return;
    f.write(QStringLiteral("[Desktop Entry]\nType=Application\nName=%1\nExec=waydroid app launch %2\n"
                           "Categories=X-WayDroid-App;\nX-Purism-FormFactor=Workstation;Mobile;\n")
                .arg(label, packageName)
                .toUtf8());
    if (f.commit())
        qCInfo(lcWaydroid).noquote() << "launcher for" << packageName << "written ahead of its installation";
    rescanApps();
}

void WaydroidBackend::launchApp(const QString &packageName)
{
    if (!isPackageName(packageName))
        return;
    QProcess p;
    p.setProgram(m_bin);
    p.setArguments({QStringLiteral("app"), QStringLiteral("launch"), packageName});
    p.setEnvironment(AppModel::childEnvironment());
    p.setStandardInputFile(QProcess::nullDevice());
    if (!p.startDetached())
        qCWarning(lcWaydroid) << "could not run" << m_bin << "app launch" << packageName;
}

void WaydroidBackend::installApk(const QString &path, Done done)
{
    const QFileInfo fi(path);
    if (!fi.isFile() || !fi.isReadable() || fi.suffix().compare(u"apk", Qt::CaseInsensitive) != 0) {
        done(false, QStringLiteral("No such APK: %1").arg(path));
        return;
    }
    QSet<QString> before;
    for (const AndroidApp &a : apps())
        before.insert(a.packageName);
    runCli({QStringLiteral("app"), QStringLiteral("install"), fi.absoluteFilePath()},
           [this, done, before, fi](int code, const QString &out) {
        if (code != 0) {
            const QString why = lastLine(out);
            done(false, why.isEmpty() ? QStringLiteral("Install failed (exit %1)").arg(code) : why);
            return;
        }
        rescanApps();
        QString label = fi.completeBaseName();
        for (const AndroidApp &a : apps())
            if (!before.contains(a.packageName))
                label = a.label;
        // The launcher may appear a moment later; the watcher picks it up.
        QTimer::singleShot(1000, this, &WaydroidBackend::rescanApps);
        done(true, QStringLiteral("Installed %1").arg(label));
    }, 120000);
}

void WaydroidBackend::removeApp(const QString &packageName, Done done)
{
    if (!isPackageName(packageName)) {
        done(false, QStringLiteral("Not a package name: %1").arg(packageName));
        return;
    }
    QString label = packageName;
    for (const AndroidApp &a : apps())
        if (a.packageName == packageName)
            label = a.label;
    runCli({QStringLiteral("app"), QStringLiteral("remove"), packageName},
           [this, done, label](int code, const QString &out) {
        if (code != 0) {
            const QString why = lastLine(out);
            done(false, why.isEmpty() ? QStringLiteral("Remove failed (exit %1)").arg(code) : why);
            return;
        }
        rescanApps();
        QTimer::singleShot(1000, this, &WaydroidBackend::rescanApps);
        done(true, QStringLiteral("Removed %1").arg(label));
    }, 60000);
}

// ------------------------------------------------------------------ setup

bool WaydroidBackend::SetupProgress::set(int p, const QString &m)
{
    p = qMax(percent, qBound(0, p, 100)); // never backwards
    if (p == percent && m == message)
        return false;
    percent = p;
    message = m;
    return true;
}

bool WaydroidBackend::SetupProgress::feed(const QString &rawLine)
{
    const QString t = rawLine.trimmed();
    if (t.isEmpty())
        return false;
    static const QString kHelper = QStringLiteral("tessera-android-setup: ");
    // The two images, as shares of the bar: {from, to, what}.
    struct Range {
        int from, to;
        const char *what;
    };
    static const Range kRanges[] = {{3, 70, "Downloading Android"}, {72, 88, "Downloading device support"}};
    auto startImage = [this](int image) {
        m_image = qBound(0, image, 1);
        m_lastDone = -1;
    };

    if (t.startsWith(kHelper)) {
        const QString rest = t.mid(kHelper.size());
        if (rest.startsWith(u"stage=init")) {
            // The images are part of the system: nothing to download, a few seconds of work.
            if (rest.contains(u"source=bundled"))
                return set(40, QStringLiteral("Preparing Android"));
            return set(2, QStringLiteral("Contacting the download server"));
        }
        if (rest.startsWith(u"stage=download")) {
            m_explicitStages = true;
            startImage(rest.contains(u"image=vendor") ? 1 : rest.contains(u"image=system") ? 0 : qMax(0, m_image));
            return set(kRanges[m_image].from, QString::fromLatin1(kRanges[m_image].what));
        }
        if (rest.startsWith(u"retry=")) {
            // "retry=2/6 the connection stalled"
            static const QRegularExpression re(QStringLiteral("^retry=(\\d+)/(\\d+)"));
            const auto m = re.match(rest);
            return set(percent, m.hasMatch() ? QStringLiteral("Connection lost. Trying again (%1 of %2)")
                                                   .arg(m.captured(1), m.captured(2))
                                             : QStringLiteral("Connection lost. Trying again"));
        }
        if (rest.startsWith(u"detail=")) {
            detail = rest.mid(7).trimmed();
            return false;
        }
        if (rest.startsWith(u"stage=container"))
            return set(92, QStringLiteral("Starting the Android service"));
        if (rest.startsWith(u"stage=store"))
            return set(95, QStringLiteral("Getting the app store"));
        if (rest.startsWith(u"store=ready")) {
            storeApk = rest.mid(11).trimmed();
            storeError.clear();
            return false;
        }
        if (rest.startsWith(u"store=failed")) {
            storeError = rest.mid(12).trimmed();
            storeApk.clear();
            return false;
        }
        if (rest.startsWith(u"stage=done"))
            return set(100, QStringLiteral("Done"));
        if (rest.startsWith(u"error=")) {
            error = rest.section(QLatin1Char(' '), 1).trimmed();
            return false;
        }
        return false;
    }
    if (t.startsWith(u"[Downloading]")) {
        // "[Downloading]  120.54 MB/1007.42 MB    1.2 MB/s(approx.)" (waydroid, or our wrapper).
        static const QRegularExpression dl(QStringLiteral("^\\[Downloading\\]\\s+([0-9.]+)\\s*MB\\s*/\\s*([0-9.]+)\\s*MB"));
        const auto m = dl.match(t);
        if (!m.hasMatch())
            return false;
        const double done = m.captured(1).toDouble();
        const double total = m.captured(2).toDouble();
        if (m_image < 0)
            startImage(0);
        else if (!m_explicitStages && done + 1 < m_lastDone)
            startImage(m_image + 1); // plain waydroid: the counter starting over is the next file
        m_lastDone = done;
        const Range &r = kRanges[m_image];
        bool changed;
        if (total <= 0) // no Content-Length: no fraction to show
            changed = set(r.from, QStringLiteral("%1 (%2 MB)").arg(QString::fromLatin1(r.what)).arg(qRound(done)));
        else
            changed = set(r.from + int((r.to - r.from) * qBound(0.0, done / total, 1.0)),
                          QStringLiteral("%1 (%2 of %3 MB)").arg(QString::fromLatin1(r.what)).arg(qRound(done)).arg(qRound(total)));
        // waydroid's progress has no line end: its next log line ("[12:01:00] Validating system
        // image") continues this one.
        const qsizetype next = t.indexOf(QLatin1Char('['), m.capturedEnd());
        if (next > 0 && feed(t.mid(next)))
            changed = true;
        return changed;
    }
    // waydroid's log lines: "[12:00:00] Validating system image".
    if (t.contains(u"Validating system image"))
        return set(70, QStringLiteral("Checking the download"));
    if (t.contains(u"Validating vendor image"))
        return set(88, QStringLiteral("Checking the download"));
    if (t.contains(u"Extracting to"))
        return set(m_image >= 1 ? 89 : 71, QStringLiteral("Unpacking Android"));
    const qsizetype err = t.indexOf(u"ERROR: ");
    if (err >= 0) {
        detail = t.mid(err + 7).trimmed();
        return false;
    }
    const SetupLine l = parseSetupLine(t); // spec 5: PROGRESS <n> <msg> / ERROR <msg>
    if (l.error) {
        error = l.message;
        return false;
    }
    if (l.progress)
        return set(l.percent, l.message);
    return false;
}

QString WaydroidBackend::setupFailureText(int code, bool viaPkexec, const SetupProgress &progress)
{
    if (viaPkexec && code == 126)
        return QStringLiteral("Authorisation was cancelled");
    if (viaPkexec && code == 127)
        return QStringLiteral("Not authorised to set up Android");
    // The helper's own sentence, unless it had nothing better than "waydroid init failed".
    if (!progress.error.isEmpty() && (progress.detail.isEmpty() || progress.error != u"waydroid init failed"))
        return progress.error;
    if (!progress.detail.isEmpty())
        return progress.detail;
    if (code < 0)
        return QStringLiteral("Could not run the setup helper");
    return QStringLiteral("Setup failed (exit %1)").arg(code);
}

QString WaydroidBackend::storeApk() const
{
    // A downloaded one (a newer pin than the package's) first, then the packaged one.
    for (const QString &apk : {m_storeApk, m_bundledStoreApk}) {
        const QFileInfo fi(apk);
        if (fi.isFile() && fi.isReadable())
            return apk;
    }
    return QString();
}

void WaydroidBackend::finishSetup(int code, const QString &forcedError)
{
    if (!m_setup)
        return;
    m_setupStall.stop();
    m_setupFlush.stop();
    QProcess *p = m_setup;
    m_setup = nullptr;
    p->disconnect(this);
    if (p->state() != QProcess::NotRunning) {
        // Gave up on it. A helper running as root (pkexec) does not take our signal; it ends by
        // itself (its downloads time out) or is replaced by the next setup run.
        p->kill();
        connect(p, &QProcess::finished, p, &QObject::deleteLater);
        QTimer::singleShot(5000, p, &QObject::deleteLater);
    } else {
        p->deleteLater();
    }
    if (code == 0 && forcedError.isEmpty()) {
        if (!m_setupProgress.storeError.isEmpty())
            qCWarning(lcWaydroid).noquote() << "app store not fetched:" << m_setupProgress.storeError;
        Q_EMIT setupProgress(100, QStringLiteral("Done"));
        probe();
        if (state() == u"not-installed")
            setState(QStringLiteral("error"), QStringLiteral("Setup finished but Android is still not set up"));
        return;
    }
    const QString msg = forcedError.isEmpty() ? setupFailureText(code, m_setupViaPkexec, m_setupProgress) : forcedError;
    qCWarning(lcWaydroid).noquote() << "Android setup failed:" << msg;
    setState(QStringLiteral("error"), msg);
}

void WaydroidBackend::setup(const QString &variant)
{
    if (state() == u"unsupported" || state() == u"installing" || m_setup)
        return;
    m_setupProgress = SetupProgress();
    m_setupBuf.clear();
    m_setup = new QProcess(this);
    m_setupViaPkexec = !m_pkexec.isEmpty();
    if (m_setupViaPkexec) {
        m_setup->setProgram(m_pkexec);
        m_setup->setArguments({m_helper, variant});
    } else {
        m_setup->setProgram(m_helper);
        m_setup->setArguments({variant});
    }
    // Merged: the packaged helper reports its error on stderr.
    m_setup->setProcessChannelMode(QProcess::MergedChannels);
    m_setup->setStandardInputFile(QProcess::nullDevice());
    auto drain = [this](bool atEnd) {
        if (!m_setup)
            return;
        // waydroid separates its download progress with '\r'.
        m_setupBuf += m_setup->readAllStandardOutput().replace('\r', '\n');
        if (atEnd && !m_setupBuf.isEmpty() && !m_setupBuf.endsWith('\n'))
            m_setupBuf += '\n';
        int nl;
        while ((nl = m_setupBuf.indexOf('\n')) >= 0) {
            const QString line = QString::fromUtf8(m_setupBuf.left(nl));
            m_setupBuf.remove(0, nl + 1);
            if (line.trimmed().isEmpty())
                continue;
            if (m_setupProgress.feed(line))
                Q_EMIT setupProgress(m_setupProgress.percent, m_setupProgress.message);
            else if (!line.startsWith(u"[Downloading]"))
                qCInfo(lcWaydroid).noquote() << "setup:" << line.trimmed();
        }
    };
    connect(m_setup, &QProcess::readyReadStandardOutput, this, [this, drain] {
        m_setupStall.start(m_setupStallMs); // it is alive
        drain(false);
        // waydroid ends a progress update with a space, not a line end: the line would only count
        // when the next one starts, two seconds later. Take it once the pipe is quiet.
        if (m_setupBuf.startsWith("[Downloading]"))
            m_setupFlush.start();
        else
            m_setupFlush.stop();
    });
    connect(m_setup, &QProcess::finished, this, [this, drain](int code, QProcess::ExitStatus st) {
        drain(true);
        finishSetup(st == QProcess::NormalExit ? code : -1);
    });
    connect(m_setup, &QProcess::errorOccurred, this, [this](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart)
            finishSetup(-1);
    });
    setState(QStringLiteral("installing"));
    Q_EMIT setupProgress(0, QStringLiteral("Preparing"));
    m_setupStall.start(m_setupStallMs);
    m_setup->start();
}
