// SPDX-License-Identifier: GPL-3.0-or-later
#include "clientbuffers.h"

#include <QDir>
#include <QFileInfo>

namespace ClientBuffers {

static const char *const kDmabuf = "linux-dmabuf-v1";
static const char *const kDmabufLegacy = "linux-dmabuf-unstable-v1";
static const char *const kWaylandEgl = "wayland-egl";

QStringList available(const QStringList &pluginDirs)
{
    QStringList keys;
    for (const QString &root : pluginDirs) {
        const QDir dir(root + QStringLiteral("/wayland-graphics-integration-server"));
        if (!dir.exists())
            continue;
        // libqt-wayland-compositor-<key>.so (the plugin's metadata key equals the suffix
        // for every integration tessera asks for).
        const QStringList files = dir.entryList({QStringLiteral("libqt-wayland-compositor-*.so")}, QDir::Files);
        for (const QString &f : files) {
            QString key = f.mid(int(qstrlen("libqt-wayland-compositor-")));
            key.chop(3);
            if (!key.isEmpty() && !keys.contains(key))
                keys << key;
        }
    }
    return keys;
}

QByteArray choose(const QStringList &available, const QByteArray &platform, bool softwareRenderer)
{
    if (softwareRenderer)
        return {};
    const bool egl = platform.startsWith("eglfs") || platform.startsWith("wayland") || platform.startsWith("xcb");
    if (!egl)
        return {};
    // One zwp_linux_dmabuf_v1 global only: both plugins register it.
    if (available.contains(QLatin1String(kDmabuf))) {
        // Keep wl_drm for older Mesa and clients that still look for it; it fails
        // harmlessly where bind-display is gone.
        if (available.contains(QLatin1String(kWaylandEgl)))
            return QByteArray(kDmabuf) + ';' + kWaylandEgl;
        return kDmabuf;
    }
    // The v3 plugin alone: it needs QT_WAYLAND_IGNORE_BIND_DISPLAY (configureEnvironment),
    // and with that set wayland-egl starts half way, without eglQueryWaylandBufferWL, and
    // crashes on the first buffer it is asked about (Qt 6.10, Mesa 26).
    if (available.contains(QLatin1String(kDmabufLegacy)))
        return kDmabufLegacy;
    return {}; // nothing better than Qt's default
}

QByteArray configureEnvironment(const QStringList &pluginDirs, const QByteArray &platform, bool softwareRenderer)
{
    if (!qEnvironmentVariableIsEmpty("QT_WAYLAND_HARDWARE_INTEGRATION")
        || !qEnvironmentVariableIsEmpty("QT_WAYLAND_CLIENT_BUFFER_INTEGRATION"))
        return {};
    const QByteArray value = choose(available(pluginDirs), platform, softwareRenderer);
    if (value.isEmpty())
        return value;
    qputenv("QT_WAYLAND_HARDWARE_INTEGRATION", value);
    // The v3 plugin gives up without eglBindWaylandDisplayWL, which Mesa 26 no longer has,
    // although dma-buf import does not need it. Qt reads this variable for that case.
    if (value == kDmabufLegacy && !qEnvironmentVariableIsSet("QT_WAYLAND_IGNORE_BIND_DISPLAY"))
        qputenv("QT_WAYLAND_IGNORE_BIND_DISPLAY", "1");
    return value;
}

} // namespace ClientBuffers
