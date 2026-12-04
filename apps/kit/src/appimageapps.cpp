#include "appimageapps.h"

#include "appimagestore.h"

#include <QCoreApplication>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QStandardPaths>
#include <QTimer>

AppImageApps::AppImageApps(QObject *parent)
    : AppImageApps(qEnvironmentVariable("TESSERA_MOCK") == QLatin1String("1") || qEnvironmentVariableIsSet("TESSERA_APP_SHOT"),
                   findTool(), parent)
{
}

AppImageApps::AppImageApps(bool mock, const QString &tool, QObject *parent)
    : QObject(parent), m_mock(mock), m_tool(tool)
{
}

QString AppImageApps::findTool()
{
    if (!qEnvironmentVariableIsEmpty("TESSERA_APPIMAGE_TOOL"))
        return qEnvironmentVariable("TESSERA_APPIMAGE_TOOL");
    const QString name = QStringLiteral("tessera-appimage");
    QString t = QStandardPaths::findExecutable(name, {QCoreApplication::applicationDirPath()});
    if (t.isEmpty())
        t = QStandardPaths::findExecutable(name);
    return t;
}

QString AppImageApps::statusText() const
{
    return available() ? QString() : QStringLiteral("Installing apps is not available on this phone (tessera-appimage is missing).");
}

bool AppImageApps::isAppImage(const QString &path) const
{
    if (path.endsWith(QLatin1String(".AppImage"), Qt::CaseInsensitive))
        return QFileInfo(path).isFile() || m_mock;
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return false;
    const QByteArray h = f.read(11);
    return h.size() == 11 && h.startsWith("\x7f" "ELF") && h.at(8) == 'A' && h.at(9) == 'I' && h.at(10) == 2;
}

QVariantMap AppImageApps::info(const QString &path) const
{
    const QString host = AppImageStore::hostArch();
    if (m_mock) {
        const bool pc = path.contains(QLatin1String("x86_64"));
        const QString arch = pc ? QStringLiteral("x86_64") : host;
        return {{QStringLiteral("appImage"), true}, {QStringLiteral("arch"), arch}, {QStringLiteral("compatible"), !pc},
                {QStringLiteral("message"), pc ? QStringLiteral("This AppImage is built for %1. This phone needs one built for %2.")
                                                      .arg(AppImageStore::archLabel(arch), AppImageStore::archLabel(host))
                                               : QString()}};
    }
    const AppImageStore::Inspection in = AppImageStore::inspect(path);
    const bool ok = in.error == AppImageStore::Ok;
    const bool compatible = ok && (in.arch.isEmpty() || in.arch == host);
    QString message = in.message;
    if (ok && !compatible)
        message = QStringLiteral("This AppImage is built for %1. This phone needs one built for %2.")
                      .arg(AppImageStore::archLabel(in.arch), AppImageStore::archLabel(host));
    return {{QStringLiteral("appImage"), ok}, {QStringLiteral("arch"), in.arch}, {QStringLiteral("compatible"), compatible},
            {QStringLiteral("message"), message}};
}

bool AppImageApps::install(const QString &path)
{
    if (!canInstall() || !isAppImage(path))
        return false;
    m_installing = true;
    Q_EMIT installingChanged();
    if (m_mock) {
        QTimer::singleShot(mockDelayMs, this, [this, path] {
            const QString base = QFileInfo(path).completeBaseName();
            if (path.contains(QLatin1String("broken"), Qt::CaseInsensitive))
                finish(path, false, QStringLiteral("This AppImage is damaged (no file system after its runtime)."), QString());
            else if (path.contains(QLatin1String("x86_64")))
                finish(path, false, info(path).value(QStringLiteral("message")).toString(), QString());
            else
                finish(path, true, QStringLiteral("%1 is on your Home Screen.").arg(base), base);
        });
        return true;
    }
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc, path](int code, QProcess::ExitStatus status) {
        proc->deleteLater();
        const QByteArray err = proc->readAllStandardError().trimmed();
        if (status != QProcess::NormalExit || code != 0) {
            const QString line = QString::fromUtf8(err.split('\n').last()).trimmed();
            finish(path, false, line.isEmpty() ? QStringLiteral("The app could not be installed.") : line, QString());
            return;
        }
        const QJsonObject m = QJsonDocument::fromJson(proc->readAllStandardOutput()).object();
        const QString name = m.value(QStringLiteral("name")).toString(QFileInfo(path).completeBaseName());
        finish(path, true, QStringLiteral("%1 is on your Home Screen.").arg(name), name);
    });
    connect(proc, &QProcess::errorOccurred, this, [this, proc, path](QProcess::ProcessError e) {
        if (e != QProcess::FailedToStart)
            return;
        proc->deleteLater();
        finish(path, false, QStringLiteral("tessera-appimage could not be started."), QString());
    });
    proc->start(m_tool, {QStringLiteral("install"), path, QStringLiteral("--json")});
    return true;
}

void AppImageApps::finish(const QString &path, bool ok, const QString &message, const QString &appName)
{
    m_installing = false;
    Q_EMIT installingChanged();
    Q_EMIT installFinished(path, ok, message, appName);
}
