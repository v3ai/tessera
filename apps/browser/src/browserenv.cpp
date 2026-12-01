// SPDX-License-Identifier: GPL-3.0-or-later
#include "browserenv.h"

#include <QClipboard>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QLocale>
#include <QStandardPaths>

#ifdef BROWSER_HAS_WEBENGINE
#include <QtWebEngineQuick/qtwebenginequickglobal.h>
namespace {
// QtWebEngine must be initialised before the QGuiApplication exists. This library is linked
// into the executable, so a static initialiser runs early enough and the shared app runner
// needs no browser-specific hook.
struct EngineInit {
    EngineInit() { QtWebEngineQuick::initialize(); }
} engineInit;
}
#endif

BrowserEnv::BrowserEnv(QObject *parent)
    : QObject(parent)
{
    m_mock = qEnvironmentVariable("TESSERA_MOCK") == QLatin1String("1") || qEnvironmentVariableIsSet("TESSERA_APP_SHOT");
    if (m_mock) {
        m_downloads = QDir::tempPath() + QStringLiteral("/tessera-browser-mock-downloads");
    } else {
        m_downloads = QStandardPaths::writableLocation(QStandardPaths::DownloadLocation);
        if (m_downloads.isEmpty())
            m_downloads = QDir::homePath() + QStringLiteral("/Downloads");
    }
    QDir().mkpath(m_downloads);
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
