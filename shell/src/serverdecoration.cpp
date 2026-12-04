// SPDX-License-Identifier: GPL-3.0-or-later
#include "serverdecoration.h"

#include <algorithm>
#include <wayland-server-core.h>
#include <wayland-server-protocol.h>

// The protocol's wire description, as wayland-scanner would generate it from KDE's
// server-decoration.xml (plasma-wayland-protocols):
//   org_kde_kwin_server_decoration_manager v1
//     request create(id: new_id org_kde_kwin_server_decoration, surface: object wl_surface)
//     event   default_mode(mode: uint)
//   org_kde_kwin_server_decoration v1
//     request release()                       (destructor)
//     request request_mode(mode: uint)
//     event   mode(mode: uint)
extern "C" {
extern const wl_interface org_kde_kwin_server_decoration_interface;

static const wl_interface *createTypes[] = {&org_kde_kwin_server_decoration_interface, &wl_surface_interface};
static const wl_interface *noTypes[] = {nullptr};

static const wl_message managerRequests[] = {{"create", "no", createTypes}};
static const wl_message managerEvents[] = {{"default_mode", "u", noTypes}};
const wl_interface org_kde_kwin_server_decoration_manager_interface = {
    "org_kde_kwin_server_decoration_manager", 1, 1, managerRequests, 1, managerEvents};

static const wl_message decorationRequests[] = {{"release", "", noTypes}, {"request_mode", "u", noTypes}};
static const wl_message decorationEvents[] = {{"mode", "u", noTypes}};
const wl_interface org_kde_kwin_server_decoration_interface = {
    "org_kde_kwin_server_decoration", 1, 2, decorationRequests, 1, decorationEvents};
}

namespace {

constexpr uint32_t kManagerDefaultMode = 0; // event opcodes
constexpr uint32_t kDecorationMode = 0;

void release(wl_client *, wl_resource *resource)
{
    wl_resource_destroy(resource);
}

// Whatever the client asks for, the answer is server side (we draw nothing): GTK then
// leaves its title bar out.
void requestMode(wl_client *, wl_resource *resource, uint32_t)
{
    wl_resource_post_event(resource, kDecorationMode, uint32_t(ServerDecoration::Server));
}

struct DecorationImpl {
    void (*release)(wl_client *, wl_resource *);
    void (*requestMode)(wl_client *, wl_resource *, uint32_t);
};
const DecorationImpl decorationImpl{&release, &requestMode};

void create(wl_client *client, wl_resource *manager, uint32_t id, wl_resource *)
{
    wl_resource *r = wl_resource_create(client, &org_kde_kwin_server_decoration_interface,
                                        wl_resource_get_version(manager), id);
    if (!r) {
        wl_client_post_no_memory(client);
        return;
    }
    wl_resource_set_implementation(r, &decorationImpl, nullptr, nullptr);
    wl_resource_post_event(r, kDecorationMode, uint32_t(ServerDecoration::Server));
}

struct ManagerImpl {
    void (*create)(wl_client *, wl_resource *, uint32_t, wl_resource *);
};
const ManagerImpl managerImpl{&create};

void bind(wl_client *client, void *, uint32_t version, uint32_t id)
{
    wl_resource *r = wl_resource_create(client, &org_kde_kwin_server_decoration_manager_interface,
                                        int(std::min<uint32_t>(version, 1)), id);
    if (!r) {
        wl_client_post_no_memory(client);
        return;
    }
    wl_resource_set_implementation(r, &managerImpl, nullptr, nullptr);
    wl_resource_post_event(r, kManagerDefaultMode, uint32_t(ServerDecoration::Server));
}

} // namespace

wl_global *ServerDecoration::install(wl_display *display)
{
    if (!display)
        return nullptr;
    return wl_global_create(display, &org_kde_kwin_server_decoration_manager_interface, 1, nullptr, &bind);
}
