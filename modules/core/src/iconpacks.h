// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QString>

// Installed icon packs (docs/ICON-PACKS.md): one folder per pack below root(), one picture per app,
// named by the app's desktop id ("org.tessera.Phone.png"). The Settings app installs them; the shell
// only reads. Thread-safe (used by the image provider on loader threads).
namespace IconPacks {

// $TESSERA_ICON_PACKS, else $XDG_DATA_HOME/tessera/icon-packs.
QString root();
// A folder or file name that cannot leave the pack folder.
bool isSafeName(const QString &name);
// The pack's picture for an app, "" when the pack (or the picture) is not there. `variant` ("dark",
// "tinted") asks for "<appId>-<variant>" only.
QString iconPath(const QString &pack, const QString &appId, const QString &variant = QString());

} // namespace IconPacks
