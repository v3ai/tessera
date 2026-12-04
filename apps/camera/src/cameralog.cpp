// SPDX-License-Identifier: GPL-3.0-or-later
#include "cameralog.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QMutex>
#include <QMutexLocker>
#include <cstdio>

namespace cameralog {

namespace {

constexpr qint64 kMaxBytes = 512 * 1024;

QMutex g_lock;
QFile g_file;
QtMessageHandler g_previous = nullptr;
bool g_enabled = false;
QString g_path;

void handler(QtMsgType type, const QMessageLogContext &ctx, const QString &msg)
{
    if (ctx.category && qstrncmp(ctx.category, "tessera.camera", 14) == 0) {
        QMutexLocker lock(&g_lock);
        if (g_file.isOpen()) {
            const char *level = type == QtDebugMsg ? "debug" : type == QtInfoMsg ? "info"
                                : type == QtWarningMsg ? "warning" : "error";
            const QByteArray line = QDateTime::currentDateTime().toString(Qt::ISODateWithMs).toUtf8() + ' '
                                    + level + ' ' + ctx.category + ": " + msg.toUtf8() + '\n';
            g_file.write(line);
            g_file.flush();
        }
    }
    if (g_previous) {
        g_previous(type, ctx, msg);
    } else {
        std::fprintf(stderr, "%s\n", qPrintable(qFormatLogMessage(type, ctx, msg)));
    }
}

void setIfUnset(const char *name, const QByteArray &value)
{
    if (!qEnvironmentVariableIsSet(name))
        qputenv(name, value);
}

} // namespace

QString defaultPath()
{
    const QString env = qEnvironmentVariable("TESSERA_CAMERA_LOG_FILE");
    if (env == QLatin1String("0") || env == QLatin1String("off"))
        return QString();
    if (!env.isEmpty())
        return env;
    QString base = qEnvironmentVariable("XDG_STATE_HOME");
    if (base.isEmpty())
        base = QDir::homePath() + QStringLiteral("/.local/state");
    return base + QStringLiteral("/tessera/camera.log");
}

bool enable(const QString &requested)
{
    QMutexLocker lock(&g_lock);
    if (g_enabled)
        return g_file.isOpen();
    const QString file = requested.isEmpty() ? defaultPath() : requested;
    if (file.isEmpty())
        return false;
    g_enabled = true;
    const QFileInfo info(file);
    if (!QDir().mkpath(info.absolutePath()))
        return false;
    // Keep the previous run: the failure is often in the one before the user tried again.
    if (info.exists() && info.size() > kMaxBytes) {
        QFile::remove(file + QStringLiteral(".1"));
        QFile::rename(file, file + QStringLiteral(".1"));
    }
    g_file.setFileName(file);
    if (!g_file.open(QIODevice::Append | QIODevice::Text))
        return false;
    g_path = file;
    g_file.write("---- " + QDateTime::currentDateTime().toString(Qt::ISODate).toUtf8() + " camera app, pid "
                 + QByteArray::number(QCoreApplication::applicationPid()) + '\n');
    g_file.flush();
    // The libraries read these when they start, which is later (device probing).
    const QString dir = info.absolutePath();
    setIfUnset("LIBCAMERA_LOG_FILE", QFile::encodeName(dir + QStringLiteral("/camera-libcamera.log")));
    setIfUnset("LIBCAMERA_LOG_LEVELS", "*:INFO");
    setIfUnset("GST_DEBUG_FILE", QFile::encodeName(dir + QStringLiteral("/camera-gst.log")));
    setIfUnset("GST_DEBUG", "2");
    setIfUnset("GST_DEBUG_NO_COLOR", "1");
    g_previous = qInstallMessageHandler(handler);
    return true;
}

QString path()
{
    QMutexLocker lock(&g_lock);
    return g_file.isOpen() ? g_path : QString();
}

QString displayPath()
{
    QString p = path();
    const QString home = QDir::homePath();
    if (!p.isEmpty() && p.startsWith(home + QLatin1Char('/')))
        p = QStringLiteral("~") + p.mid(home.size());
    return p;
}

} // namespace cameralog
