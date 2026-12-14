// SPDX-License-Identifier: GPL-3.0-or-later
#include "iconpacks.h"

#include "safefile.h"

#include <QRegularExpression>
#include <QStandardPaths>

namespace IconPacks {

QString root()
{
    const QString env = qEnvironmentVariable("TESSERA_ICON_PACKS");
    return env.isEmpty() ? QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation)
                               + QStringLiteral("/tessera/icon-packs")
                         : env;
}

bool isSafeName(const QString &name)
{
    static const QRegularExpression re(QStringLiteral("\\A[A-Za-z0-9_][A-Za-z0-9._-]{0,199}\\z"));
    return re.match(name).hasMatch();
}

QString iconPath(const QString &pack, const QString &appId, const QString &variant)
{
    if (!isSafeName(pack) || !isSafeName(appId))
        return {};
    // The mock apps (tests, screenshots) stand for the real ones.
    QString id = appId;
    static const QString mock = QStringLiteral("org.tessera.mock.");
    if (id.startsWith(mock) && id.size() > mock.size())
        id = QStringLiteral("org.tessera.") + id.at(mock.size()).toUpper() + id.mid(mock.size() + 1);
    QString base = root() + QLatin1Char('/') + pack + QLatin1Char('/') + id;
    if (!variant.isEmpty())
        base += QLatin1Char('-') + variant;
    for (const char *ext : {".svg", ".png"}) {
        const QString path = base + QLatin1String(ext);
        if (SafeFile::isRegular(path))
            return path;
    }
    return {};
}

} // namespace IconPacks
