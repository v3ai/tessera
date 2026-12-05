// SPDX-License-Identifier: GPL-3.0-or-later
#include "cameramemory.h"

#include <QDateTime>
#include <QDir>
#include <QMap>
#include <QSettings>
#include <QStandardPaths>

namespace {

// One group per camera; characters that mean something in a settings key become '_'.
QString token(const QString &key)
{
    QString t = key;
    for (QChar &c : t)
        if (!c.isLetterOrNumber() && c != QLatin1Char('-') && c != QLatin1Char('_') && c != QLatin1Char('.'))
            c = QLatin1Char('_');
    return QStringLiteral("state/") + t;
}

qint64 now() { return QDateTime::currentSecsSinceEpoch(); }

} // namespace

CameraMemory::CameraMemory(const QString &file)
    : m_file(file.isEmpty() ? defaultFile() : file)
{
}

QString CameraMemory::defaultFile()
{
    const QString env = qEnvironmentVariable("TESSERA_CAMERA_SETTINGS");
    if (!env.isEmpty())
        return env;
    QString base = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation);
    if (base.isEmpty())
        base = QDir::homePath() + QStringLiteral("/.config");
    return base + QStringLiteral("/tessera/camera.conf");
}

CameraMemory::Seed CameraMemory::seed(const QString &key) const
{
    QSettings s(m_file, QSettings::IniFormat);
    const QString g = token(key);
    Seed out;
    out.exposureUs = s.value(g + QStringLiteral("/exposureUs")).toDouble();
    out.gain = s.value(g + QStringLiteral("/gain")).toDouble();
    out.redGain = s.value(g + QStringLiteral("/redGain")).toDouble();
    out.blueGain = s.value(g + QStringLiteral("/blueGain")).toDouble();
    return out.valid() ? out : Seed();
}

void CameraMemory::saveSeed(const QString &key, const Seed &seed)
{
    if (!seed.valid())
        return;
    QSettings s(m_file, QSettings::IniFormat);
    const QString g = token(key);
    s.setValue(g + QStringLiteral("/exposureUs"), seed.exposureUs);
    s.setValue(g + QStringLiteral("/gain"), seed.gain);
    s.setValue(g + QStringLiteral("/redGain"), seed.redGain);
    s.setValue(g + QStringLiteral("/blueGain"), seed.blueGain);
}

QString CameraMemory::goodAttempt(const QString &key) const
{
    QSettings s(m_file, QSettings::IniFormat);
    return s.value(token(key) + QStringLiteral("/goodAttempt")).toString();
}

int CameraMemory::goodFirstFrameMs(const QString &key) const
{
    QSettings s(m_file, QSettings::IniFormat);
    return s.value(token(key) + QStringLiteral("/goodFirstFrameMs")).toInt();
}

void CameraMemory::noteGood(const QString &key, const QString &attempt, int firstFrameMs)
{
    QSettings s(m_file, QSettings::IniFormat);
    const QString g = token(key);
    s.setValue(g + QStringLiteral("/goodAttempt"), attempt);
    s.setValue(g + QStringLiteral("/goodFirstFrameMs"), firstFrameMs);
    // It works now: whatever was held against it is forgiven.
    QStringList failed = s.value(g + QStringLiteral("/failed")).toStringList();
    const int before = int(failed.size());
    failed.removeIf([&](const QString &e) { return e.section(QLatin1Char('@'), 0, -2) == attempt; });
    if (failed.size() != before)
        s.setValue(g + QStringLiteral("/failed"), failed);
}

QStringList CameraMemory::failedAttempts(const QString &key, int minCount, qint64 nowSecs) const
{
    QSettings s(m_file, QSettings::IniFormat);
    const qint64 t = nowSecs > 0 ? nowSecs : now();
    QMap<QString, int> counts;
    QStringList order;
    for (const QString &e : s.value(token(key) + QStringLiteral("/failed")).toStringList()) {
        const qint64 when = e.section(QLatin1Char('@'), -1).toLongLong();
        if (t - when > kFailureMaxAgeSecs)
            continue;
        const QString id = e.section(QLatin1Char('@'), 0, -2);
        if (++counts[id] == minCount)
            order << id;
    }
    return order;
}

void CameraMemory::noteFailed(const QString &key, const QString &attempt, qint64 nowSecs)
{
    QSettings s(m_file, QSettings::IniFormat);
    const QString g = token(key);
    QStringList failed = s.value(g + QStringLiteral("/failed")).toStringList();
    failed << attempt + QLatin1Char('@') + QString::number(nowSecs > 0 ? nowSecs : now());
    while (failed.size() > 24)
        failed.removeFirst();
    s.setValue(g + QStringLiteral("/failed"), failed);
}
