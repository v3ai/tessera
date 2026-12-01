// SPDX-License-Identifier: GPL-3.0-or-later
// tessera-idleclient: raw Wayland client (xdg-shell, one shm buffer) that holds a
// zwp_idle_inhibitor_v1 on its surface, like a video player. Used by the
// shell.nested_idle_inhibit test. Runs until killed (tessera quits after its screenshot).
#define _GNU_SOURCE
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
#include <wayland-client.h>
#include "idle-inhibit-unstable-v1-client-protocol.h"
#include "xdg-shell-client-protocol.h"

static struct wl_compositor *comp;
static struct wl_shm *shm;
static struct xdg_wm_base *wm;
static struct zwp_idle_inhibit_manager_v1 *mgr;
static int configured;

static void global(void *d, struct wl_registry *r, uint32_t n, const char *i, uint32_t v)
{
    (void)d; (void)v;
    if (!strcmp(i, "wl_compositor")) comp = wl_registry_bind(r, n, &wl_compositor_interface, 1);
    else if (!strcmp(i, "wl_shm")) shm = wl_registry_bind(r, n, &wl_shm_interface, 1);
    else if (!strcmp(i, "xdg_wm_base")) wm = wl_registry_bind(r, n, &xdg_wm_base_interface, 1);
    else if (!strcmp(i, "zwp_idle_inhibit_manager_v1"))
        mgr = wl_registry_bind(r, n, &zwp_idle_inhibit_manager_v1_interface, 1);
}
static void global_remove(void *d, struct wl_registry *r, uint32_t n) { (void)d; (void)r; (void)n; }
static const struct wl_registry_listener reg_l = {global, global_remove};
static void ping(void *d, struct xdg_wm_base *b, uint32_t s) { (void)d; xdg_wm_base_pong(b, s); }
static const struct xdg_wm_base_listener wm_l = {ping};
static void xs_configure(void *d, struct xdg_surface *x, uint32_t s) { (void)d; xdg_surface_ack_configure(x, s); configured = 1; }
static const struct xdg_surface_listener xs_l = {xs_configure};
static void tl_configure(void *d, struct xdg_toplevel *t, int32_t w, int32_t h, struct wl_array *s) { (void)d; (void)t; (void)w; (void)h; (void)s; }
static void tl_close(void *d, struct xdg_toplevel *t) { (void)d; (void)t; _exit(0); }
static const struct xdg_toplevel_listener tl_l = {tl_configure, tl_close, NULL, NULL};

int main(void)
{
    struct wl_display *dpy = wl_display_connect(NULL);
    if (!dpy) { fprintf(stderr, "idleclient: no display\n"); return 1; }
    struct wl_registry *reg = wl_display_get_registry(dpy);
    wl_registry_add_listener(reg, &reg_l, NULL);
    wl_display_roundtrip(dpy);
    if (!comp || !shm || !wm || !mgr) { fprintf(stderr, "idleclient: missing globals\n"); return 1; }
    xdg_wm_base_add_listener(wm, &wm_l, NULL);
    struct wl_surface *surf = wl_compositor_create_surface(comp);
    struct xdg_surface *xs = xdg_wm_base_get_xdg_surface(wm, surf);
    xdg_surface_add_listener(xs, &xs_l, NULL);
    struct xdg_toplevel *tl = xdg_surface_get_toplevel(xs);
    xdg_toplevel_add_listener(tl, &tl_l, NULL);
    xdg_toplevel_set_app_id(tl, "org.tessera.IdleClient");
    xdg_toplevel_set_title(tl, "Idle inhibitor client");
    zwp_idle_inhibit_manager_v1_create_inhibitor(mgr, surf);
    wl_surface_commit(surf);
    while (!configured && wl_display_dispatch(dpy) >= 0) {}
    const int w = 64, h = 64, stride = w * 4, size = stride * h;
    int fd = memfd_create("idleclient", 0);
    if (fd < 0 || ftruncate(fd, size) < 0) return 1;
    uint32_t *px = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    for (int i = 0; i < w * h; ++i) px[i] = 0xff2060c0;
    struct wl_shm_pool *pool = wl_shm_create_pool(shm, fd, size);
    struct wl_buffer *buf = wl_shm_pool_create_buffer(pool, 0, w, h, stride, WL_SHM_FORMAT_XRGB8888);
    wl_surface_attach(surf, buf, 0, 0);
    wl_surface_commit(surf);
    printf("tessera-idleclient: mapped with idle inhibitor\n");
    fflush(stdout);
    while (wl_display_dispatch(dpy) >= 0) {}
    return 0;
}
