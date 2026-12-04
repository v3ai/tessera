// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <cstdint>

struct wl_display;
struct wl_global;

// org_kde_kwin_server_decoration_manager v1 (KDE's server-decoration protocol), always answering
// "server side". GTK 3 reads only this protocol (not xdg-decoration, which Compositor.qml offers
// for Qt and Chromium clients) to decide whether to draw its own title bar: without it every GTK 3
// app - most AppImages, e.g. Flutter apps - shows a desktop title bar with a close button above
// its content. With it they fill the app area like Vera's own apps. We draw no decorations
// either; an app that insists on its own header bar (gtk_window_set_titlebar) keeps it.
//
// Written against libwayland-server directly (the protocol is two tiny interfaces, defined
// below without wayland-scanner). TESSERA_SERVER_DECORATION=0 leaves it out.
class ServerDecoration
{
public:
    // Creates the global on `display`; nullptr when `display` is null.
    static wl_global *install(wl_display *display);

    // Mode values of the protocol.
    enum Mode : uint32_t { None = 0, Client = 1, Server = 2 };
};
