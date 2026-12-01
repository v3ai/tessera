#pragma once
// File operations on plain paths. No QML, no state: everything is unit tested on a temp dir.
#include <QDateTime>
#include <QLocale>
#include <QString>
#include <QVariantMap>

namespace filesapp {

struct OpResult {
    bool ok = false;
    QString error;   // user-readable, empty when ok
    QString path;    // resulting path (new name, copy, ...)
};

// "folder", "image", "text", "pdf", "audio", "video", "archive", "other"
QString kindOf(const QString &path, bool isDir);
// KitIcon name and a theme colour name ("blue", "green", ...) for a kind.
QString iconForKind(const QString &kind);
QString colorForKind(const QString &kind);
QString kindLabel(const QString &kind);

// "report.txt" -> "report copy.txt", "report copy 2.txt" when taken; folders: "Pics copy".
QString uniqueName(const QString &dir, const QString &name, const QString &suffix = QStringLiteral(" copy"));
bool validName(const QString &name, QString *why = nullptr);

OpResult makeFolder(const QString &parentDir, const QString &name);
OpResult rename(const QString &path, const QString &newName);
OpResult duplicate(const QString &path);
OpResult copyTo(const QString &path, const QString &destDir);
OpResult moveTo(const QString &path, const QString &destDir);
OpResult trash(const QString &path);          // freedesktop trash
OpResult removePermanently(const QString &path);

// Natural, case-insensitive order of file names ("a2" before "a10"), KitCollation::naturalCompare.
// Not QCollator's numeric mode: it needs ICU and a non-C locale, and the packaged app runs with
// C.UTF-8 on the phone.
int compareNames(const QString &a, const QString &b);

qint64 treeSize(const QString &path, int limit = 20000);
QVariantMap info(const QString &path);
QString formatSize(qint64 bytes);
QString formatDate(const QDateTime &t, const QDateTime &now = QDateTime::currentDateTime());

} // namespace filesapp
