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
#include <QStandardPaths>
#include <memory>

#include "appmodel.h"
#include "desktopentry.h"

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
    return QString();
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
    setState(QStringLiteral("starting"));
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
    qCInfo(lcWaydroid) << "Android is running";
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

void WaydroidBackend::setup(const QString &variant)
{
    if (state() == u"unsupported" || state() == u"installing" || m_setup)
        return;
    m_setupError.clear();
    m_setupBuf.clear();
    m_setup = new QProcess(this);
    const bool viaPkexec = !m_pkexec.isEmpty();
    if (viaPkexec) {
        m_setup->setProgram(m_pkexec);
        m_setup->setArguments({m_helper, variant});
    } else {
        m_setup->setProgram(m_helper);
        m_setup->setArguments({variant});
    }
    // Merged: the packaged helper reports its error on stderr.
    m_setup->setProcessChannelMode(QProcess::MergedChannels);
    m_setup->setStandardInputFile(QProcess::nullDevice());
    connect(m_setup, &QProcess::readyReadStandardOutput, this, [this] {
        if (!m_setup)
            return;
        // waydroid separates its download progress with '\r'.
        m_setupBuf += m_setup->readAllStandardOutput().replace('\r', '\n');
        int nl;
        while ((nl = m_setupBuf.indexOf('\n')) >= 0) {
            const QString line = QString::fromUtf8(m_setupBuf.left(nl));
            m_setupBuf.remove(0, nl + 1);
            const SetupLine l = parseSetupLine(line);
            if (l.progress)
                Q_EMIT setupProgress(l.percent, l.message);
            else if (l.error)
                m_setupError = l.message;
            else if (!line.trimmed().isEmpty())
                qCInfo(lcWaydroid).noquote() << "setup:" << line.trimmed();
        }
    });
    auto finish = [this, viaPkexec](int code) {
        if (!m_setup)
            return;
        m_setup->deleteLater();
        m_setup = nullptr;
        if (code == 0) {
            Q_EMIT setupProgress(100, QStringLiteral("Done"));
            probe();
            if (state() == u"not-installed")
                setState(QStringLiteral("error"), QStringLiteral("Setup finished but Android is still not set up"));
            return;
        }
        QString msg;
        if (viaPkexec && code == 126)
            msg = QStringLiteral("Authorisation was cancelled");
        else if (viaPkexec && code == 127)
            msg = QStringLiteral("Not authorised to set up Android");
        else if (!m_setupError.isEmpty())
            msg = m_setupError;
        else if (code < 0)
            msg = QStringLiteral("Could not run the setup helper");
        else
            msg = QStringLiteral("Setup failed (exit %1)").arg(code);
        qCWarning(lcWaydroid).noquote() << "Android setup failed:" << msg;
        setState(QStringLiteral("error"), msg);
    };
    connect(m_setup, &QProcess::finished, this, [finish](int code, QProcess::ExitStatus st) {
        finish(st == QProcess::NormalExit ? code : -1);
    });
    connect(m_setup, &QProcess::errorOccurred, this, [finish](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart)
            finish(-1);
    });
    setState(QStringLiteral("installing"));
    Q_EMIT setupProgress(0, QStringLiteral("Preparing"));
    m_setup->start();
}
