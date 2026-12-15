// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QByteArray>
#include <QStringList>

// Which Qt Wayland compositor client-buffer integrations tessera asks for.
//
// Mesa 26 dropped EGL_WL_bind_wayland_display, so Qt's default "wayland-egl"
// integration fails on the FP4 ("Failed to initialize EGL display. There is no
// EGL_WL_bind_wayland_display extension.") and GL clients lose zero-copy buffer
// sharing. The fix is zwp_linux_dmabuf_v1: Qt ships it as the integration
// "linux-dmabuf-v1" (v4, with dmabuf feedback, no bind-display needed; Qt >= 6.12),
// older Qt only as "linux-dmabuf-unstable-v1" (v3; Ubuntu 26.04 has Qt 6.10, and
// packaging/deb/qt6-wayland builds this plugin, which Ubuntu leaves out). The v3 plugin
// stops without bind-display unless QT_WAYLAND_IGNORE_BIND_DISPLAY is set, so
// configureEnvironment sets it when it chooses v3, and v3 comes without wayland-egl,
// which crashes with that variable set. wl_shm is
// always served by the compositor itself (the fallback for shm clients).
//
// main.cpp sets QT_WAYLAND_HARDWARE_INTEGRATION to choose(...) before the
// compositor is created, unless the user set it (or the older
// QT_WAYLAND_CLIENT_BUFFER_INTEGRATION) already.
namespace ClientBuffers {

// Integration keys whose server plugins exist in `pluginDirs` (each a Qt plugin
// root that may contain wayland-graphics-integration-server/).
QStringList available(const QStringList &pluginDirs);

// The value for QT_WAYLAND_HARDWARE_INTEGRATION ("a;b"), or empty to leave Qt's
// default. `platform` is the QPA name (dmabuf needs a real EGL display: eglfs,
// wayland, xcb; never offscreen/minimal/linuxfb or the software renderer).
QByteArray choose(const QStringList &available, const QByteArray &platform, bool softwareRenderer);

// Applies choose() to the environment if nothing is set (and, for the v3 plugin,
// QT_WAYLAND_IGNORE_BIND_DISPLAY=1 unless set); returns what tessera asked for
// ("" = Qt's default / user's choice).
QByteArray configureEnvironment(const QStringList &pluginDirs, const QByteArray &platform,
                                bool softwareRenderer);

} // namespace ClientBuffers
