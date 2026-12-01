// SPDX-License-Identifier: GPL-3.0-or-later
#include "browserenv.h"

#include "urlutil.h"

#include <QClipboard>
#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDesktopServices>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QLocale>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QSysInfo>
#include <QUrl>

#include <unistd.h>

namespace {
const QString kService = QStringLiteral("org.tessera.Browser");

bool mockMode()
{
    return qEnvironmentVariable("TESSERA_MOCK") == QLatin1String("1") || qEnvironmentVariableIsSet("TESSERA_APP_SHOT");
}

// The switch name of "--name=value" / "--name".
QString switchName(const QString &s)
{
    return s.section(QLatin1Char('='), 0, 0);
}
}

#ifdef BROWSER_HAS_WEBENGINE
#include <QtWebEngineQuick/qtwebenginequickglobal.h>
namespace {
// QtWebEngine must be initialised before the QGuiApplication exists. This library is linked
// into the executable, so a static initialiser runs early enough and the shared app runner
// needs no browser-specific hook. The Chromium switches must be in the environment by then too.
struct EngineInit {
    EngineInit()
    {
        qputenv("QTWEBENGINE_CHROMIUM_FLAGS",
                BrowserEnv::mergedChromiumFlags(qEnvironmentVariable("QTWEBENGINE_CHROMIUM_FLAGS"),
                                                BrowserEnv::mobileChromiumSwitches()
                                                    + BrowserEnv::environmentChromiumSwitches())
                    .toUtf8());
        QtWebEngineQuick::initialize();
    }
} engineInit;
}
#endif

bool BrowserEnv::busEnabled()
{
    return !mockMode() || qEnvironmentVariable("TESSERA_BROWSER_DBUS") == QLatin1String("1");
}

// Runs while QCoreApplication is being constructed, before any QML is loaded: a second instance
// started with URLs hands them to the running one and exits without building a window.
static void forwardToRunningInstance()
{
    if (!BrowserEnv::busEnabled())
        return;
    const QStringList urls = BrowserEnv::urlsFromArguments(QCoreApplication::arguments());
    if (urls.isEmpty())
        return;
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected() || !bus.interface() || !bus.interface()->isServiceRegistered(kService))
        return;
    bool ok = true;
    for (const QString &u : urls) {
        QDBusMessage m = QDBusMessage::createMethodCall(kService, QStringLiteral("/"), kService, QStringLiteral("Open"));
        m << u;
        ok = bus.call(m, QDBus::Block, 2000).type() != QDBusMessage::ErrorMessage && ok;
    }
    if (ok)
        _exit(0);
}
Q_COREAPP_STARTUP_FUNCTION(forwardToRunningInstance)

BrowserEnv::BrowserEnv(QObject *parent)
    : QObject(parent)
{
    m_mock = mockMode();
    m_startUrls = urlsFromArguments(QCoreApplication::arguments());
    if (busEnabled()) {
        QDBusConnection bus = QDBusConnection::sessionBus();
        if (bus.isConnected() && bus.registerService(kService))
            bus.registerObject(QStringLiteral("/"), this, QDBusConnection::ExportScriptableSlots);
    }
    if (m_mock) {
        m_downloads = QDir::tempPath() + QStringLiteral("/tessera-browser-mock-downloads");
    } else {
        m_downloads = QStandardPaths::writableLocation(QStandardPaths::DownloadLocation);
        if (m_downloads.isEmpty())
            m_downloads = QDir::homePath() + QStringLiteral("/Downloads");
    }
    QDir().mkpath(m_downloads);
}

QStringList BrowserEnv::mobileChromiumSwitches()
{
    return { QStringLiteral("--enable-viewport"), QStringLiteral("--enable-features=OverlayScrollbar"),
             QStringLiteral("--touch-events=enabled"), QStringLiteral("--enable-pinch") };
}

QStringList BrowserEnv::environmentChromiumSwitches(const QString &shmDir)
{
    const QByteArray dir = QFile::encodeName(shmDir);
    if (::access(dir.constData(), W_OK | X_OK) == 0)
        return {};
    return { QStringLiteral("--disable-dev-shm-usage") };
}

QString BrowserEnv::mergedChromiumFlags(const QString &existing, const QStringList &add)
{
    QStringList out = existing.split(QLatin1Char(' '), Qt::SkipEmptyParts);
    const QString features = QStringLiteral("--enable-features");
    for (const QString &sw : add) {
        const QString name = switchName(sw);
        int at = -1;
        for (int i = 0; i < out.size(); ++i)
            if (switchName(out.at(i)) == name)
                at = i;
        if (at < 0) {
            out.append(sw);
        } else if (name == features) {
            // Both sides list features: keep the user's and add ours that are missing.
            QStringList have = out.at(at).section(QLatin1Char('='), 1).split(QLatin1Char(','), Qt::SkipEmptyParts);
            const QStringList ours = sw.section(QLatin1Char('='), 1).split(QLatin1Char(','), Qt::SkipEmptyParts);
            for (const QString &f : ours)
                if (!have.contains(f))
                    have.append(f);
            out[at] = features + QLatin1Char('=') + have.join(QLatin1Char(','));
        }
    }
    return out.join(QLatin1Char(' '));
}

QString BrowserEnv::mobileUserAgent(const QString &engineDefault)
{
    QString ua = engineDefault.trimmed();
    if (ua.isEmpty() || ua.contains(QLatin1String(" Mobile")))
        return ua;
    // Platform token: the first "( ... )" group, e.g. "(X11; Linux aarch64)".
    static const QRegularExpression platform(QStringLiteral("\\(([^)]*)\\)"));
    const QRegularExpressionMatch m = platform.match(ua);
    if (m.hasMatch()) {
        QString arch = QSysInfo::currentCpuArchitecture();
        static const QRegularExpression archRe(QStringLiteral("Linux ([A-Za-z0-9_]+)"));
        const QRegularExpressionMatch a = archRe.match(m.captured(1));
        if (a.hasMatch())
            arch = a.captured(1);
        ua.replace(m.capturedStart(0), m.capturedLength(0), QStringLiteral("(Linux %1; Mobile)").arg(arch));
    }
    // "Mobile" before the last product token (the convention sites look for).
    const int last = ua.lastIndexOf(QLatin1Char(' '));
    if (last > 0)
        ua.insert(last, QStringLiteral(" Mobile"));
    else
        ua += QStringLiteral(" Mobile");
    return ua;
}

QStringList BrowserEnv::urlsFromArguments(const QStringList &args)
{
    QStringList out;
    for (int i = 1; i < args.size(); ++i) {
        const QString a = args.at(i).trimmed();
        if (a.isEmpty() || a.startsWith(QLatin1Char('-')))
            continue;
        QString u;
        if (a.startsWith(QLatin1String("http://"), Qt::CaseInsensitive) || a.startsWith(QLatin1String("https://"), Qt::CaseInsensitive)
            || a.startsWith(QLatin1String("file:"), Qt::CaseInsensitive))
            u = a;
        else if (QFileInfo::exists(a)) {
            // Local documents only (a test runner's own .qml arguments are not pages).
            static const QStringList docs = { QStringLiteral("html"), QStringLiteral("htm"), QStringLiteral("xhtml"),
                                              QStringLiteral("shtml"), QStringLiteral("svg"), QStringLiteral("txt"),
                                              QStringLiteral("pdf") };
            const QFileInfo fi(a);
            if (docs.contains(fi.suffix().toLower()))
                u = QUrl::fromLocalFile(fi.absoluteFilePath()).toString();
        } else if (!isExternalScheme(a) && UrlUtil::looksLikeUrl(a))
            u = UrlUtil::resolve(a);
        if (!u.isEmpty())
            out.append(u);
    }
    return out;
}

bool BrowserEnv::isExternalScheme(const QString &url)
{
    static const QRegularExpression scheme(QStringLiteral("^([a-zA-Z][a-zA-Z0-9+.-]*):"));
    const QRegularExpressionMatch m = scheme.match(url.trimmed());
    if (!m.hasMatch())
        return false;
    const QString s = m.captured(1).toLower();
    // "example.org:8080/x" and "localhost:8080" are addresses, not schemes.
    if (s.contains(QLatin1Char('.')) || s == QLatin1String("localhost"))
        return false;
    static const QStringList web = { QStringLiteral("http"), QStringLiteral("https"), QStringLiteral("file"),
                                     QStringLiteral("about"), QStringLiteral("data"), QStringLiteral("blob"),
                                     QStringLiteral("tessera"), QStringLiteral("view-source") };
    return !web.contains(s);
}

QString BrowserEnv::externalAppName(const QString &url)
{
    const QString s = url.trimmed().section(QLatin1Char(':'), 0, 0).toLower();
    if (s == QLatin1String("tel"))
        return QStringLiteral("Phone");
    if (s == QLatin1String("sms"))
        return QStringLiteral("Messages");
    if (s == QLatin1String("mailto"))
        return QStringLiteral("Mail");
    if (s == QLatin1String("tessera-settings"))
        return QStringLiteral("Settings");
    if (s == QLatin1String("geo"))
        return QStringLiteral("Maps");
    return QStringLiteral("another app");
}

bool BrowserEnv::openExternally(const QString &url)
{
    if (m_mock)
        return true;
    return QDesktopServices::openUrl(QUrl(url));
}

void BrowserEnv::request(const QString &url)
{
    const QString u = url.trimmed();
    if (u.isEmpty())
        return;
    Q_EMIT openRequested(UrlUtil::looksLikeUrl(u) ? UrlUtil::resolve(u) : u);
}

void BrowserEnv::Open(const QString &url)
{
    request(url);
}

QString BrowserEnv::dataDir() const
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + QStringLiteral("/tessera/browser");
}

bool BrowserEnv::engineAvailable()
{
#ifdef BROWSER_HAS_WEBENGINE
    return true;
#else
    return false;
#endif
}

QString BrowserEnv::sanitizedFileName(const QString &name)
{
    QString n = name;
    n.replace(QLatin1Char('/'), QLatin1Char('_')).replace(QLatin1Char('\\'), QLatin1Char('_'));
    QString out;
    for (const QChar c : std::as_const(n))
        if (c.unicode() >= 0x20 && c.unicode() != 0x7f)
            out += c;
    out = out.trimmed();
    while (out.startsWith(QLatin1Char('.')))
        out.remove(0, 1);
    return out.isEmpty() ? QStringLiteral("download") : out;
}

QString BrowserEnv::uniquePath(const QString &dir, const QString &fileName)
{
    const QString clean = sanitizedFileName(fileName);
    const QFileInfo fi(clean);
    const QString base = fi.completeBaseName();
    const QString suffix = fi.suffix().isEmpty() ? QString() : QStringLiteral(".") + fi.suffix();
    QString path = dir + QLatin1Char('/') + clean;
    for (int i = 1; QFileInfo::exists(path); ++i)
        path = dir + QLatin1Char('/') + base + QStringLiteral(" (%1)").arg(i) + suffix;
    return path;
}

QString BrowserEnv::uniqueName(const QString &dir, const QString &fileName)
{
    return QFileInfo(uniquePath(dir, fileName)).fileName();
}

QString BrowserEnv::writeMockDownload(const QString &fileName)
{
    const QString path = uniquePath(m_downloads, fileName);
    QFile f(path);
    if (!f.open(QIODevice::WriteOnly))
        return QString();
    f.write("Sample file written by the Tessera browser in mock mode.\n");
    return path;
}

void BrowserEnv::copyText(const QString &text)
{
    if (QGuiApplication::clipboard())
        QGuiApplication::clipboard()->setText(text);
}

QString BrowserEnv::humanSize(qint64 bytes)
{
    return QLocale::c().formattedDataSize(bytes, 1, QLocale::DataSizeSIFormat);
}
