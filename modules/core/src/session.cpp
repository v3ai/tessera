// SPDX-License-Identifier: GPL-3.0-or-later
#include "session.h"

#include "settingsstore.h"

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QScreen>
#include <QtMath>
#include <QDirIterator>
#include <QJSEngine>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QStandardPaths>
#include <QTimer>

#include <fcntl.h>
#include <sys/file.h>
#include <unistd.h>

static bool envFlag(const char *name)
{
    const QByteArray v = qgetenv(name).toLower();
    return !v.isEmpty() && v != "0" && v != "false" && v != "no";
}

Session *Session::instance()
{
    static Session *s = new Session;
    return s;
}

Session *Session::create(QQmlEngine *, QJSEngine *)
{
    auto *s = instance();
    QJSEngine::setObjectOwnership(s, QJSEngine::CppOwnership);
    return s;
}

Session::Session(QObject *parent)
    : QObject(parent)
{
    m_mock = envFlag("TESSERA_MOCK");
    m_ephemeral = m_mock || envFlag("TESSERA_EPHEMERAL");
    const QString slotList = qEnvironmentVariable("TESSERA_DISABLE_SLOTS");
    if (!slotList.isEmpty())
        m_disabledSlots = slotList.split(QLatin1Char(','), Qt::SkipEmptyParts);
    m_showTouches = envFlag("TESSERA_SHOW_TOUCHES");
    m_fakeTime = qEnvironmentVariable("TESSERA_FAKE_TIME");
    m_timeoutScale = qMax(1, qEnvironmentVariableIntValue("TESSERA_TEST_TIMEOUT_SCALE"));
    m_instantAnimations = envFlag("TESSERA_INSTANT_ANIMATIONS");
    // Profile: TESSERA_DEVICE, else what the system names (not in mock mode: tests and screenshots must
    // not depend on the machine they run on), else the reference profile (the design canvas). A device
    // session with nothing named derives "auto" instead (shell main.cpp, profileSource() == "default").
    const QString dev = qEnvironmentVariable("TESSERA_DEVICE");
    if (!dev.isEmpty()) {
        loadDevice(dev);
        m_profileSource = QStringLiteral("env");
    } else {
        QString source;
        const QString sys = m_mock ? QString() : systemDeviceName(QString(), &source);
        loadDevice(sys.isEmpty() ? QStringLiteral("reference") : sys);
        m_profileSource = sys.isEmpty() ? QStringLiteral("default") : source;
    }
    m_locale = QLocale().bcp47Name();
    if (QCoreApplication::instance())
        QTimer::singleShot(0, this, &Session::warnAboutInputMethod);
}

QString Session::inputMethodProblem(const QString &imModule, const QStringList &pluginDirs)
{
    const QString wanted = imModule.trimmed();
    if (!wanted.contains(QLatin1String("qtvirtualkeyboard")))
        return QString();
    for (const QString &dir : pluginDirs) {
        const QDir d(dir + QStringLiteral("/platforminputcontexts"));
        if (!d.entryList({QStringLiteral("*qtvirtualkeyboard*")}, QDir::Files).isEmpty())
            return QString();
    }
    return QStringLiteral("QT_IM_MODULE=%1 but the qtvirtualkeyboard input-context plugin is not installed "
                          "(searched %2); text fields will show no keyboard. Install the Qt virtual keyboard "
                          "plugin package (see docs/HOST-DEPS.md).")
        .arg(wanted, pluginDirs.join(QLatin1Char(':')));
}

QString Session::inputMethodProblem() const
{
    return inputMethodProblem(qEnvironmentVariable("QT_IM_MODULE"), QCoreApplication::libraryPaths());
}

void Session::warnAboutInputMethod()
{
    if (m_imWarned)
        return;
    m_imWarned = true;
    // Headless platforms (tests, offscreen tools) never show a keyboard: nothing to warn about.
    const QString platform = QGuiApplication::platformName();
    if (platform == QLatin1String("offscreen") || platform == QLatin1String("minimal"))
        return;
    const QString problem = inputMethodProblem();
    if (problem.isEmpty())
        return;
    // A real session gets a warning; mock runs (tests, screenshots on hosts without the plugin)
    // only an info line, so the dependency gap does not fail every test.
    if (m_mock)
        qInfo("tessera: %s", qPrintable(problem));
    else
        qWarning("tessera: %s", qPrintable(problem));
}

QString Session::version() const
{
    return QStringLiteral("0.1.0");
}

QString Session::configDir() const
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + QStringLiteral("/tessera");
}

QString Session::dataDir() const
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + QStringLiteral("/tessera");
}

void Session::setLocale(const QString &tag)
{
    const QLocale l(QString(tag).replace(QLatin1Char('-'), QLatin1Char('_')));
    if (tag.isEmpty() || (l.language() == QLocale::C && tag != QLatin1String("C")))
        return; // not a locale we know
    const QString normalized = l.bcp47Name();
    // bcp47Name() drops the region for the default one of a language; keep what the caller asked for.
    const QString canonical = tag.contains(QLatin1Char('-')) || tag.contains(QLatin1Char('_'))
        ? QString(tag).replace(QLatin1Char('_'), QLatin1Char('-'))
        : normalized;
    QLocale::setDefault(l);
    SettingsStore::instance()->setValue(QStringLiteral("locale"), canonical);
    if (m_locale == canonical)
        return;
    m_locale = canonical;
    Q_EMIT localeChanged();
}

void Session::restoreLocale()
{
    SettingsStore *store = SettingsStore::instance();
    QString tag = store->value(QStringLiteral("locale")).toString();
    if (tag.isEmpty()) {
        const QString lang = store->value(QStringLiteral("setup.language")).toString();
        const QString region = store->value(QStringLiteral("setup.region")).toString();
        if (!lang.isEmpty())
            tag = region.isEmpty() ? lang : lang + QLatin1Char('-') + region;
    }
    if (!tag.isEmpty())
        setLocale(tag);
}

void Session::setCompositor(bool on)
{
    if (m_compositor == on)
        return;
    m_compositor = on;
    Q_EMIT compositorChanged();
}

void Session::setSocketName(const QString &name)
{
    if (m_socketName == name)
        return;
    m_socketName = name;
    Q_EMIT socketNameChanged();
}

void Session::setDisabledSlots(const QStringList &slotNames)
{
    if (m_disabledSlots == slotNames)
        return;
    m_disabledSlots = slotNames;
    Q_EMIT disabledSlotsChanged();
}

void Session::setInstantAnimations(bool on)
{
    if (m_instantAnimations == on)
        return;
    m_instantAnimations = on;
    Q_EMIT instantAnimationsChanged();
}

void Session::setShowTouches(bool on)
{
    if (m_showTouches == on)
        return;
    m_showTouches = on;
    Q_EMIT showTouchesChanged();
}

void Session::setFakeTime(const QString &t)
{
    if (m_fakeTime == t)
        return;
    m_fakeTime = t;
    Q_EMIT fakeTimeChanged();
}

static QString readText(const QString &path)
{
    QFile f(path);
    return f.open(QIODevice::ReadOnly) ? QString::fromUtf8(f.readAll()) : QString();
}

QString Session::codenameFromDeviceinfo(const QString &text)
{
    // Shell syntax: deviceinfo_codename="vendor-board" (quotes optional).
    static const QLatin1String key("deviceinfo_codename=");
    const QStringList lines = text.split(QLatin1Char('\n'));
    for (const QString &raw : lines) {
        const QString line = raw.trimmed();
        if (!line.startsWith(key))
            continue;
        QString v = line.mid(key.size()).trimmed();
        if (v.size() >= 2 && (v.front() == QLatin1Char('"') || v.front() == QLatin1Char('\'')) && v.back() == v.front())
            v = v.mid(1, v.size() - 2);
        return v.trimmed();
    }
    return QString();
}

QStringList Session::parseCompatible(const QByteArray &data)
{
    QStringList out;
    const QList<QByteArray> parts = data.split('\0');
    for (const QByteArray &p : parts) {
        const QString s = QString::fromUtf8(p).trimmed();
        if (!s.isEmpty())
            out << s;
    }
    return out;
}

QString Session::profileForCompatible(const QStringList &compatible, const QMap<QString, QStringList> &profiles)
{
    // A string listed by more than one profile (e.g. the SoC of a generic image shared by many
    // phones) cannot tell them apart: it never selects, so an unknown board gets "auto" rather
    // than another phone's panel geometry.
    for (const QString &c : compatible) {
        QString hit;
        int hits = 0;
        for (auto it = profiles.cbegin(); it != profiles.cend(); ++it) {
            if (it.value().contains(c, Qt::CaseInsensitive)) {
                hit = it.key();
                ++hits;
            }
        }
        if (hits == 1)
            return hit;
    }
    return QString();
}

QMap<QString, QString> Session::profileFiles(const QString &root)
{
    QMap<QString, QString> out;
    for (const QString &dir : {QStringLiteral(":/qt/qml/Tessera/Core/assets/devices"), root + QStringLiteral("/etc/tessera/devices")}) {
        const QFileInfoList files = QDir(dir).entryInfoList({QStringLiteral("*.json")}, QDir::Files, QDir::Name);
        for (const QFileInfo &fi : files)
            out.insert(fi.completeBaseName(), fi.filePath());
    }
    return out;
}

QVariantMap Session::readProfile(const QString &path)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    return QJsonDocument::fromJson(f.readAll()).object().toVariantMap();
}

QString Session::systemDeviceName(const QString &root, QString *source)
{
    const auto give = [source](const QString &name, const char *how) {
        if (source)
            *source = QLatin1String(how);
        return name;
    };
    // An administrator's choice: one word in /etc/tessera/device.
    const QString chosen = readText(root + QStringLiteral("/etc/tessera/device")).trimmed();
    if (!chosen.isEmpty())
        return give(chosen, "file");
    const QMap<QString, QString> files = profileFiles(root);
    // postmarketOS names device packages (and our profiles) by codename.
    for (const QString &info : {QStringLiteral("/usr/share/deviceinfo/deviceinfo"), QStringLiteral("/etc/deviceinfo")}) {
        const QString codename = codenameFromDeviceinfo(readText(root + info));
        if (!codename.isEmpty() && files.contains(codename))
            return give(codename, "deviceinfo");
    }
    // Generic SoC images (one image for many phones) have no per-phone codename: the board's
    // device-tree compatible strings pick the profile.
    QByteArray dt;
    for (const QString &path : {QStringLiteral("/proc/device-tree/compatible"), QStringLiteral("/sys/firmware/devicetree/base/compatible")}) {
        QFile f(root + path);
        if (f.open(QIODevice::ReadOnly)) {
            dt = f.readAll();
            break;
        }
    }
    const QStringList compatible = parseCompatible(dt);
    if (compatible.isEmpty())
        return QString();
    QMap<QString, QStringList> lists;
    for (auto it = files.cbegin(); it != files.cend(); ++it) {
        const QStringList c = readProfile(it.value()).value(QStringLiteral("compatible")).toStringList();
        if (!c.isEmpty())
            lists.insert(it.key(), c);
    }
    const QString match = profileForCompatible(compatible, lists);
    return match.isEmpty() ? QString() : give(match, "compatible");
}

QVariantMap Session::mergeProfile(const QVariantMap &profile, int pxWidth, int pxHeight, double dpi)
{
    const int w = profile.contains(QStringLiteral("physicalWidth")) ? profile.value(QStringLiteral("physicalWidth")).toInt() : pxWidth;
    const int h = profile.contains(QStringLiteral("physicalHeight")) ? profile.value(QStringLiteral("physicalHeight")).toInt() : pxHeight;
    QVariantMap m = deriveAutoProfile(w, h, profile.value(QStringLiteral("dpi"), dpi).toDouble());
    const double scale = profile.value(QStringLiteral("scale")).toDouble();
    if (scale > 0) {
        m[QStringLiteral("scale")] = scale;
        m[QStringLiteral("scaleSource")] = QStringLiteral("profile");
        m[QStringLiteral("logicalWidth")] = qRound(m.value(QStringLiteral("physicalWidth")).toInt() / scale);
        m[QStringLiteral("logicalHeight")] = qRound(m.value(QStringLiteral("physicalHeight")).toInt() / scale);
        m[QStringLiteral("outputScale")] = int(qCeil(scale - 1e-3));
    }
    for (auto it = profile.cbegin(); it != profile.cend(); ++it)
        m.insert(it.key(), it.value());
    if (!profile.contains(QStringLiteral("displayName")))
        m[QStringLiteral("displayName")] = m.value(QStringLiteral("name"));
    return m;
}

bool Session::loadDevice(const QString &name)
{
    // Lookup: explicit .json path, /etc/tessera/devices/<name>.json (local
    // tweaks on a device), then the profiles bundled in Tessera.Core.
    if (name == QLatin1String("auto") || name == QLatin1String("generic-phone")) {
        loadAutoDevice();
        return true;
    }
    QString path = QStringLiteral(":/qt/qml/Tessera/Core/assets/devices/%1.json").arg(name);
    const QString local = QStringLiteral("/etc/tessera/devices/%1.json").arg(name);
    if (name.endsWith(QLatin1String(".json")) || QFileInfo(name).isAbsolute())
        path = name;
    else if (QFileInfo::exists(local))
        path = local;
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly)) {
        qWarning("tessera: unknown device profile '%s', deriving one from the screen", qPrintable(name));
        loadAutoDevice();
        return true;
    }
    QVariantMap profile = QJsonDocument::fromJson(f.readAll()).object().toVariantMap();
    if (!profile.contains(QStringLiteral("name")))
        profile[QStringLiteral("name")] = QFileInfo(path).completeBaseName();
    // A partial profile (no panel size) takes the probed panel; a complete one never probes.
    Panel panel;
    QString src = QStringLiteral("profile");
    if (!profile.contains(QStringLiteral("physicalWidth")) || !profile.contains(QStringLiteral("physicalHeight")))
        panel = probePanel(&src);
    m_device = mergeProfile(profile, panel.width, panel.height, panel.dpi);
    m_deviceName = m_device.value(QStringLiteral("name")).toString();
    m_auto = false;
    qInfo("tessera: device profile %s (panel from %s): scale %g -> %dx%d pt, output scale %d", qPrintable(m_deviceName),
          qPrintable(src), m_device.value(QStringLiteral("scale")).toDouble(), m_device.value(QStringLiteral("logicalWidth")).toInt(),
          m_device.value(QStringLiteral("logicalHeight")).toInt(), m_device.value(QStringLiteral("outputScale")).toInt());
    Q_EMIT deviceChanged();
    return true;
}

QVariantMap Session::deriveAutoProfile(int pxWidth, int pxHeight, double dpi)
{
    // Portrait, whatever the panel reports.
    const int w = qMax(1, qMin(pxWidth, pxHeight));
    const int h = qMax(1, qMax(pxWidth, pxHeight));
    const auto round025 = [](double v) { return qRound(v * 4.0) / 4.0; };
    // Scale: physical density / 160 (the usual "1x = 160 dpi" convention) rounded to 0.25. It is only
    // trusted when the logical width lands in a phone range (360-430 pt); a missing/odd DPI (EDID
    // without size, virtual panels) or a tablet falls back to a width guess aiming at ~393 pt.
    double scale = 0;
    QString how;
    if (dpi > 0) {
        const double s = qBound(1.0, round025(dpi / 160.0), 4.0);
        if (w / s >= 360.0 && w / s <= 430.0) {
            scale = s;
            how = QStringLiteral("dpi");
        }
    }
    if (scale <= 0) {
        scale = qBound(1.0, round025(w / 393.0), 4.0);
        how = QStringLiteral("width");
    }
    const int lw = qRound(w / scale);
    const int lh = qRound(h / scale);
    QVariantMap m;
    m[QStringLiteral("name")] = QStringLiteral("auto");
    m[QStringLiteral("displayName")] = QStringLiteral("Auto (%1x%2)").arg(w).arg(h);
    m[QStringLiteral("physicalWidth")] = w;
    m[QStringLiteral("physicalHeight")] = h;
    m[QStringLiteral("scale")] = scale;
    m[QStringLiteral("scaleSource")] = how;
    m[QStringLiteral("logicalWidth")] = lw;
    m[QStringLiteral("logicalHeight")] = lh;
    // Clients render at an integer scale >= ours and are downsampled (Compositor.qml: ceil(dpr)).
    m[QStringLiteral("outputScale")] = int(qCeil(scale - 1e-3));
    m[QStringLiteral("cornerRadius")] = 0;
    m[QStringLiteral("cutout")] = QVariantMap{{QStringLiteral("shape"), QStringLiteral("none")}, {QStringLiteral("x"), 0},
                                              {QStringLiteral("y"), 0}, {QStringLiteral("width"), 0}, {QStringLiteral("height"), 0}};
    m[QStringLiteral("statusBarHeight")] = 44;
    m[QStringLiteral("homeIndicatorHeight")] = 21;
    return m;
}

QSize Session::edidSizeMm(const QByteArray &edid)
{
    // Base block: the first detailed timing descriptor starts at byte 54; its image size in mm is at
    // 66 (width low), 67 (height low), 68 (high nibbles). Fall back to the cm size at bytes 21/22.
    if (edid.size() < 128 || quint8(edid[0]) != 0x00 || quint8(edid[1]) != 0xff)
        return {};
    if (quint8(edid[54]) || quint8(edid[55])) {
        const int wmm = quint8(edid[66]) | ((quint8(edid[68]) & 0xF0) << 4);
        const int hmm = quint8(edid[67]) | ((quint8(edid[68]) & 0x0F) << 8);
        if (wmm > 0 && hmm > 0)
            return {wmm, hmm};
    }
    const int wcm = quint8(edid[21]);
    const int hcm = quint8(edid[22]);
    return wcm > 0 && hcm > 0 ? QSize(wcm * 10, hcm * 10) : QSize();
}

Session::Panel Session::probeDrmPanel(const QString &drmDir)
{
    Panel best;
    int bestRank = -1;
    QDirIterator it(drmDir, {QStringLiteral("card*-*")}, QDir::Dirs | QDir::NoDotAndDotDot);
    while (it.hasNext()) {
        const QString dir = it.next();
        const auto readAll = [&](const char *file) {
            QFile f(dir + QLatin1Char('/') + QLatin1String(file));
            return f.open(QIODevice::ReadOnly) ? f.readAll() : QByteArray();
        };
        if (readAll("status").trimmed() != "connected")
            continue;
        const QList<QByteArray> modes = readAll("modes").split('\n');
        const QList<QByteArray> wh = modes.value(0).trimmed().split('x');
        if (wh.size() != 2)
            continue;
        const int w = wh[0].toInt();
        const int h = wh[1].split('i').value(0).toInt();
        if (w <= 0 || h <= 0)
            continue;
        // Panels (DSI, eDP, LVDS) beat external outputs.
        const QString n = QFileInfo(dir).fileName();
        const int rank = (n.contains(QLatin1String("DSI")) || n.contains(QLatin1String("eDP")) || n.contains(QLatin1String("LVDS"))) ? 2 : 1;
        if (rank <= bestRank)
            continue;
        bestRank = rank;
        best.width = w;
        best.height = h;
        best.dpi = 0;
        const QSize mm = edidSizeMm(readAll("edid"));
        if (!mm.isEmpty()) {
            // DPI along the long side (the panel may be listed landscape).
            best.dpi = qMax(w, h) / (qMax(mm.width(), mm.height()) / 25.4);
        }
    }
    return best;
}

Session::Panel Session::probePanel(QString *source)
{
    Panel p;
    QString src;
    if (const QScreen *scr = qGuiApp ? QGuiApplication::primaryScreen() : nullptr) {
        const double dpr = scr->devicePixelRatio();
        p.width = qRound(scr->size().width() * dpr);
        p.height = qRound(scr->size().height() * dpr);
        p.dpi = scr->physicalDotsPerInch();
        src = QStringLiteral("screen %1").arg(scr->name());
    }
    if (p.width <= 0) {
        p = probeDrmPanel();
        src = QStringLiteral("drm panel");
    }
    if (p.width <= 0) {
        p = Panel{1080, 2340, 0};
        src = QStringLiteral("no screen information, assuming 1080x2340");
    }
    if (source)
        *source = src;
    return p;
}

void Session::loadAutoDevice()
{
    QString src;
    const Panel p = probePanel(&src);
    m_device = deriveAutoProfile(p.width, p.height, p.dpi);
    m_deviceName = QStringLiteral("auto");
    m_auto = true;
    qInfo("tessera: device profile auto (%s): %dx%d px at %.0f dpi -> scale %g (%s) -> %dx%d pt, output scale %d",
          qPrintable(src), p.width, p.height, p.dpi, m_device.value(QStringLiteral("scale")).toDouble(),
          qPrintable(m_device.value(QStringLiteral("scaleSource")).toString()), m_device.value(QStringLiteral("logicalWidth")).toInt(),
          m_device.value(QStringLiteral("logicalHeight")).toInt(), m_device.value(QStringLiteral("outputScale")).toInt());
    Q_EMIT deviceChanged();
}

QString Session::findFreeSocketName(const QString &prefix)
{
    QString runtime = qEnvironmentVariable("XDG_RUNTIME_DIR");
    if (runtime.isEmpty())
        runtime = QDir::tempPath();
    for (int i = 0; i < 64; ++i) {
        const QString name = QStringLiteral("%1-%2").arg(prefix).arg(i);
        // Same rule as libwayland: a name is in use only while its owner holds
        // the flock on <name>.lock. Socket files left by a crashed compositor
        // are stale and get replaced, so a restart keeps the same name.
        const QByteArray lockPath = QFile::encodeName(runtime + QLatin1Char('/') + name + QStringLiteral(".lock"));
        const int fd = ::open(lockPath.constData(), O_CREAT | O_RDWR | O_CLOEXEC, 0660);
        if (fd < 0)
            continue;
        const bool free = ::flock(fd, LOCK_EX | LOCK_NB) == 0;
        ::close(fd); // releases the lock; the compositor takes it for real
        if (free)
            return name;
    }
    return QStringLiteral("%1-%2").arg(prefix).arg(QCoreApplication::applicationPid());
}
