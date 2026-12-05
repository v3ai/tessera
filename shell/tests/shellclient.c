// SPDX-License-Identifier: GPL-3.0-or-later
// tessera-shellclient: raw Wayland client for the compositor tests in
// shell/CMakeLists.txt (run through scripts/run-nested.sh). Every connection
// binds wl_seat v5 and wl_data_device_manager v3 (what foot and other clients
// require; a compositor with older globals makes it fail at bind time) and prints
// what it sees:
//   "<tag>: keyboard enter"            wl_keyboard.enter on its surface (focus)
//   "<tag>: activated 0|1"             xdg_toplevel activated state changes
//
//   tessera-shellclient --pair TEXT    two connections in one process: "copier"
//       maps, gets focus and puts TEXT on the clipboard (wl_data_source); then
//       "paster" maps, gets focus, receives the selection and prints
//       "paster: pasted 'TEXT'". Exits 0 after the paste (2 on a protocol error).
//   tessera-shellclient --animate      draws a new frame on every frame callback
//       and prints "animator: frames N" every 500 ms (N = callbacks in that span),
//       "animator: frames stalled" when none arrived (window hidden).
//   tessera-shellclient --remap       a keep-alive client: animates like --animate; once its
//       frames stall (window hidden) it unmaps (destroys xdg_toplevel/xdg_surface, attaches no
//       buffer) and maps again on the SAME wl_surface, keeping the frame callback it had pending
//       ("remap: hidden", "remap: mapped 2", "remap: frame after remap" when that callback
//       arrives: the shell must not keep the re-mapped surface paused).
//   tessera-shellclient --globals     prints every registry global once ("globals: NAME vN") and
//       "globals: duplicate NAME" for a name advertised twice, then runs like a plain client.
//   tessera-shellclient --min-size WxH  a desktop app that asks for a minimum size
//       larger than the screen; prints "client: configure WxH" for every
//       non-empty configure (the shell must still give it the app area).
//   tessera-shellclient --linger       on xdg_toplevel.close destroys its window
//       but keeps running ("linger: window closed, still running"); SIGTERM is
//       ignored with --ignore-term (the shell must then SIGKILL it).
//   tessera-shellclient --app-id ID    uses ID as its xdg_toplevel app id.
//   tessera-shellclient --ignore-close keeps its window on xdg_toplevel.close
//       ("client: close ignored").
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>
#include <wayland-client.h>
#include "xdg-shell-client-protocol.h"

#define MIME "text/plain;charset=utf-8"

struct conn {
    const char *tag;
    struct wl_display *dpy;
    struct wl_compositor *comp;
    struct wl_shm *shm;
    struct xdg_wm_base *wm;
    struct wl_seat *seat;
    uint32_t seat_version;
    struct wl_data_device_manager *ddm;
    uint32_t ddm_version;
    struct wl_keyboard *kbd;
    struct wl_data_device *dd;
    struct wl_surface *surf;
    struct xdg_surface *xs;
    struct xdg_toplevel *tl;
    int width, height, configured, activated, mapped, closed;
    uint32_t enter_serial;
    int focused;
    /* copy */
    const char *copy_text;
    int copied;
    int owns; /* the compositor echoed our selection back: it holds it */
    /* paste */
    int paste;
    struct wl_data_offer *pending_offer;
    int offer_has_text;
    int pipe_fd;
    char buf[4096];
    size_t len;
    int pasted;
    /* animate */
    int animate;
    int frames;
    int remapped, wait_frame, got_frame; /* --remap */
    struct wl_callback *frame_cb;
    uint32_t color;
};

static int g_linger;
static int g_ignore_close;
static int g_min_w, g_min_h;
static int g_failed;
static int g_remap;
static int g_globals;
static char g_seen[64][64];
static int g_nseen;

static void say(struct conn *c, const char *fmt, const char *arg)
{
    printf("%s: ", c->tag);
    printf(fmt, arg);
    printf("\n");
    fflush(stdout);
}

/* ------------------------------------------------------------------ buffers */
static void draw(struct conn *c)
{
    const int w = c->width > 0 ? c->width : 360, h = c->height > 0 ? c->height : 640;
    /* --remap: until the pending frame callback arrives the re-mapped window only has a stale,
     * wrong-sized buffer (a real client renders its first frame at the new size from a callback),
     * so the shell cannot show it yet. */
    if (c->wait_frame) {
        const int sw = 100, sh = 100, sstride = sw * 4, ssize = sstride * sh;
        int sfd = memfd_create("shellclient-stale", MFD_CLOEXEC);
        if (sfd < 0 || ftruncate(sfd, ssize) < 0) { g_failed = 1; return; }
        struct wl_shm_pool *sp = wl_shm_create_pool(c->shm, sfd, ssize);
        struct wl_buffer *sb = wl_shm_pool_create_buffer(sp, 0, sw, sh, sstride, WL_SHM_FORMAT_XRGB8888);
        wl_shm_pool_destroy(sp);
        close(sfd);
        wl_surface_attach(c->surf, sb, 0, 0);
        wl_surface_damage(c->surf, 0, 0, sw, sh);
        return;
    }
    const int stride = w * 4, size = stride * h;
    int fd = memfd_create("shellclient", MFD_CLOEXEC);
    if (fd < 0 || ftruncate(fd, size) < 0) { g_failed = 1; return; }
    uint32_t *px = mmap(NULL, (size_t)size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (px == MAP_FAILED) { close(fd); g_failed = 1; return; }
    for (int i = 0; i < w * h; ++i) px[i] = c->color;
    munmap(px, (size_t)size);
    struct wl_shm_pool *pool = wl_shm_create_pool(c->shm, fd, size);
    struct wl_buffer *b = wl_shm_pool_create_buffer(pool, 0, w, h, stride, WL_SHM_FORMAT_XRGB8888);
    wl_shm_pool_destroy(pool);
    close(fd);
    wl_surface_attach(c->surf, b, 0, 0);
    wl_surface_damage(c->surf, 0, 0, w, h);
    /* The buffer is released by the compositor; leaking one per frame is fine for a test. */
}

static void frame_done(void *d, struct wl_callback *cb, uint32_t t);
static const struct wl_callback_listener frame_l = {frame_done};

static void request_frame(struct conn *c)
{
    c->frame_cb = wl_surface_frame(c->surf);
    wl_callback_add_listener(c->frame_cb, &frame_l, c);
}

static void frame_done(void *d, struct wl_callback *cb, uint32_t t)
{
    (void)t;
    struct conn *c = d;
    wl_callback_destroy(cb);
    c->frame_cb = NULL;
    c->frames++;
    if (c->wait_frame) {
        c->wait_frame = 0;
        c->got_frame = 1;
        printf("remap: frame after remap\n");
        fflush(stdout);
    }
    c->color = 0xff000000u | ((c->color + 0x050301u) & 0xffffffu);
    draw(c);
    request_frame(c);
    wl_surface_commit(c->surf);
}

/* ------------------------------------------------------------------ clipboard */
static void src_target(void *d, struct wl_data_source *s, const char *m) { (void)d; (void)s; (void)m; }
static void src_send(void *d, struct wl_data_source *s, const char *mime, int32_t fd)
{
    (void)s; (void)mime;
    struct conn *c = d;
    const size_t n = strlen(c->copy_text);
    if (write(fd, c->copy_text, n) != (ssize_t)n)
        g_failed = 1;
    close(fd);
    say(c, "sent selection (%s)", mime);
}
static void src_cancelled(void *d, struct wl_data_source *s) { (void)d; wl_data_source_destroy(s); }
static void src_dnd_drop(void *d, struct wl_data_source *s) { (void)d; (void)s; }
static void src_dnd_finished(void *d, struct wl_data_source *s) { (void)d; (void)s; }
static void src_action(void *d, struct wl_data_source *s, uint32_t a) { (void)d; (void)s; (void)a; }
static const struct wl_data_source_listener src_l = {src_target, src_send, src_cancelled,
                                                     src_dnd_drop, src_dnd_finished, src_action};

static void offer_offer(void *d, struct wl_data_offer *o, const char *mime)
{
    struct conn *c = d;
    if (o == c->pending_offer && (!strcmp(mime, MIME) || !strcmp(mime, "text/plain")))
        c->offer_has_text = 1;
}
static void offer_actions(void *d, struct wl_data_offer *o, uint32_t a) { (void)d; (void)o; (void)a; }
static void offer_action(void *d, struct wl_data_offer *o, uint32_t a) { (void)d; (void)o; (void)a; }
static const struct wl_data_offer_listener offer_l = {offer_offer, offer_actions, offer_action};

static void dd_data_offer(void *d, struct wl_data_device *dd, struct wl_data_offer *o)
{
    (void)dd;
    struct conn *c = d;
    c->pending_offer = o;
    c->offer_has_text = 0;
    wl_data_offer_add_listener(o, &offer_l, c);
}
static void dd_enter(void *d, struct wl_data_device *dd, uint32_t s, struct wl_surface *sf,
                     wl_fixed_t x, wl_fixed_t y, struct wl_data_offer *o)
{ (void)d; (void)dd; (void)s; (void)sf; (void)x; (void)y; (void)o; }
static void dd_leave(void *d, struct wl_data_device *dd) { (void)d; (void)dd; }
static void dd_motion(void *d, struct wl_data_device *dd, uint32_t t, wl_fixed_t x, wl_fixed_t y)
{ (void)d; (void)dd; (void)t; (void)x; (void)y; }
static void dd_drop(void *d, struct wl_data_device *dd) { (void)d; (void)dd; }
static void dd_selection(void *d, struct wl_data_device *dd, struct wl_data_offer *o)
{
    (void)dd;
    struct conn *c = d;
    if (!c->paste) {
        if (c->copied && o && !c->owns) {
            c->owns = 1;
            say(c, "selection %s", "owned");
        }
        return;
    }
    if (c->pasted || c->pipe_fd >= 0)
        return;
    if (!o) {
        say(c, "selection: %s", "empty");
        return;
    }
    if (o != c->pending_offer || !c->offer_has_text) {
        say(c, "selection: %s", "no text");
        return;
    }
    int p[2];
    if (pipe2(p, O_CLOEXEC) != 0) { g_failed = 1; return; }
    wl_data_offer_receive(o, MIME, p[1]);
    close(p[1]);
    c->pipe_fd = p[0];
    wl_display_flush(c->dpy);
    say(c, "selection: %s", "receiving");
}
static const struct wl_data_device_listener dd_l = {dd_data_offer, dd_enter, dd_leave, dd_motion, dd_drop, dd_selection};

static void copy_now(struct conn *c, uint32_t serial)
{
    struct wl_data_source *src = wl_data_device_manager_create_data_source(c->ddm);
    wl_data_source_add_listener(src, &src_l, c);
    wl_data_source_offer(src, MIME);
    wl_data_source_offer(src, "text/plain");
    wl_data_device_set_selection(c->dd, src, serial);
    c->copied = 1;
    say(c, "copied '%s'", c->copy_text);
}

/* ------------------------------------------------------------------ keyboard */
static void kb_keymap(void *d, struct wl_keyboard *k, uint32_t f, int32_t fd, uint32_t s)
{ (void)d; (void)k; (void)f; (void)s; close(fd); }
static void kb_enter(void *d, struct wl_keyboard *k, uint32_t serial, struct wl_surface *s, struct wl_array *keys)
{
    (void)k; (void)keys;
    struct conn *c = d;
    if (s != c->surf)
        return;
    c->focused = 1;
    c->enter_serial = serial;
    say(c, "keyboard %s", "enter");
    if (c->copy_text && !c->copied)
        copy_now(c, serial);
}
static void kb_leave(void *d, struct wl_keyboard *k, uint32_t serial, struct wl_surface *s)
{
    (void)k; (void)serial; (void)s;
    struct conn *c = d;
    c->focused = 0;
    say(c, "keyboard %s", "leave");
}
static void kb_key(void *d, struct wl_keyboard *k, uint32_t a, uint32_t b, uint32_t e, uint32_t f)
{ (void)d; (void)k; (void)a; (void)b; (void)e; (void)f; }
static void kb_mods(void *d, struct wl_keyboard *k, uint32_t a, uint32_t b, uint32_t e, uint32_t f, uint32_t g)
{ (void)d; (void)k; (void)a; (void)b; (void)e; (void)f; (void)g; }
static void kb_repeat(void *d, struct wl_keyboard *k, int32_t r, int32_t de) { (void)d; (void)k; (void)r; (void)de; }
static const struct wl_keyboard_listener kb_l = {kb_keymap, kb_enter, kb_leave, kb_key, kb_mods, kb_repeat};

static void seat_caps(void *d, struct wl_seat *s, uint32_t caps)
{
    struct conn *c = d;
    if ((caps & WL_SEAT_CAPABILITY_KEYBOARD) && !c->kbd) {
        c->kbd = wl_seat_get_keyboard(s);
        wl_keyboard_add_listener(c->kbd, &kb_l, c);
    }
}
static void seat_name(void *d, struct wl_seat *s, const char *n) { (void)d; (void)s; (void)n; }
static const struct wl_seat_listener seat_l = {seat_caps, seat_name};

/* ------------------------------------------------------------------ registry/xdg */
static void global(void *d, struct wl_registry *r, uint32_t n, const char *i, uint32_t v)
{
    struct conn *c = d;
    if (g_globals) {
        for (int k = 0; k < g_nseen; ++k)
            if (!strcmp(g_seen[k], i))
                printf("globals: duplicate %s\n", i);
        if (g_nseen < 64)
            snprintf(g_seen[g_nseen++], sizeof g_seen[0], "%s", i);
        printf("globals: %s v%u\n", i, v);
        fflush(stdout);
    }
    if (!strcmp(i, "wl_compositor")) c->comp = wl_registry_bind(r, n, &wl_compositor_interface, 1);
    else if (!strcmp(i, "wl_shm")) c->shm = wl_registry_bind(r, n, &wl_shm_interface, 1);
    else if (!strcmp(i, "xdg_wm_base")) c->wm = wl_registry_bind(r, n, &xdg_wm_base_interface, 1);
    else if (!strcmp(i, "wl_seat") && !c->seat) {
        c->seat_version = v;
        if (v < 5) {
            printf("%s: wl_seat: need interface version 5, but compositor only implements %u\n", c->tag, v);
            g_failed = 1;
            return;
        }
        c->seat = wl_registry_bind(r, n, &wl_seat_interface, 5);
    } else if (!strcmp(i, "wl_data_device_manager")) {
        c->ddm_version = v;
        if (v < 3) {
            printf("%s: wl_data_device_manager: need interface version 3, but compositor only implements %u\n",
                   c->tag, v);
            g_failed = 1;
            return;
        }
        c->ddm = wl_registry_bind(r, n, &wl_data_device_manager_interface, 3);
    }
}
static void global_remove(void *d, struct wl_registry *r, uint32_t n) { (void)d; (void)r; (void)n; }
static const struct wl_registry_listener reg_l = {global, global_remove};
static void ping(void *d, struct xdg_wm_base *b, uint32_t s) { (void)d; xdg_wm_base_pong(b, s); }
static const struct xdg_wm_base_listener wm_l = {ping};

static void xs_configure(void *d, struct xdg_surface *x, uint32_t s)
{
    struct conn *c = d;
    xdg_surface_ack_configure(x, s);
    c->configured = 1;
    if (g_remap && !c->closed && c->remapped && !c->wait_frame && !c->got_frame) {
        /* The frame callback requested before the hide is still pending; it is only
         * delivered if the shell does not hold the surface paused. */
        printf("remap: mapped 2\n");
        fflush(stdout);
        c->wait_frame = 1;
    }
    if (!c->closed) {
        draw(c);
        if (c->animate && !c->frame_cb)
            request_frame(c);
        wl_surface_commit(c->surf);
        c->mapped = 1;
    }
}
static const struct xdg_surface_listener xs_l = {xs_configure};
static void tl_configure(void *d, struct xdg_toplevel *t, int32_t w, int32_t h, struct wl_array *states)
{
    (void)t;
    struct conn *c = d;
    if (w > 0 && h > 0 && (w != c->width || h != c->height)) {
        c->width = w;
        c->height = h;
        printf("%s: configure %dx%d\n", c->tag, w, h);
        fflush(stdout);
    }
    int act = 0;
    uint32_t *st;
    wl_array_for_each(st, states)
        if (*st == XDG_TOPLEVEL_STATE_ACTIVATED)
            act = 1;
    if (act != c->activated || !c->configured) {
        c->activated = act;
        say(c, "activated %s", act ? "1" : "0");
    }
}
static void destroy_window(struct conn *c)
{
    if (c->frame_cb) { wl_callback_destroy(c->frame_cb); c->frame_cb = NULL; }
    if (c->tl) { xdg_toplevel_destroy(c->tl); c->tl = NULL; }
    if (c->xs) { xdg_surface_destroy(c->xs); c->xs = NULL; }
    if (c->surf) { wl_surface_destroy(c->surf); c->surf = NULL; }
    wl_display_flush(c->dpy);
}
/* Unmap and map again on the same wl_surface; a pending frame callback stays. */
static void remap_hide(struct conn *c)
{
    if (c->tl) { xdg_toplevel_destroy(c->tl); c->tl = NULL; }
    if (c->xs) { xdg_surface_destroy(c->xs); c->xs = NULL; }
    wl_surface_attach(c->surf, NULL, 0, 0);
    wl_surface_commit(c->surf);
    c->configured = 0;
    wl_display_flush(c->dpy);
    printf("remap: hidden\n");
    fflush(stdout);
}
static void tl_close(void *d, struct xdg_toplevel *t);
static const struct xdg_toplevel_listener tl_l;
static void remap_show(struct conn *c, const char *app_id)
{
    c->remapped = 1;
    c->xs = xdg_wm_base_get_xdg_surface(c->wm, c->surf);
    xdg_surface_add_listener(c->xs, &xs_l, c);
    c->tl = xdg_surface_get_toplevel(c->xs);
    xdg_toplevel_add_listener(c->tl, &tl_l, c);
    xdg_toplevel_set_app_id(c->tl, app_id);
    xdg_toplevel_set_title(c->tl, c->tag);
    wl_surface_commit(c->surf);
    wl_display_flush(c->dpy);
}
static void tl_close(void *d, struct xdg_toplevel *t)
{
    (void)t;
    struct conn *c = d;
    if (g_ignore_close) {
        say(c, "close %s", "ignored");
        return;
    }
    c->closed = 1;
    if (g_linger) {
        destroy_window(c);
        say(c, "window closed, %s", "still running");
        return;
    }
    say(c, "close %s", "requested");
    exit(0);
}
static const struct xdg_toplevel_listener tl_l = {tl_configure, tl_close, NULL, NULL};

static int conn_open(struct conn *c, const char *tag, const char *app_id, uint32_t color)
{
    memset(c, 0, sizeof *c);
    c->tag = tag;
    c->pipe_fd = -1;
    c->color = color;
    c->dpy = wl_display_connect(NULL);
    if (!c->dpy) { fprintf(stderr, "%s: no display\n", tag); return -1; }
    struct wl_registry *reg = wl_display_get_registry(c->dpy);
    wl_registry_add_listener(reg, &reg_l, c);
    wl_display_roundtrip(c->dpy);
    if (g_failed || !c->comp || !c->shm || !c->wm || !c->seat || !c->ddm) {
        fprintf(stderr, "%s: missing globals\n", tag);
        return -1;
    }
    printf("%s: bound wl_seat v5 (offered v%u), wl_data_device_manager v3 (offered v%u)\n", tag, c->seat_version,
           c->ddm_version);
    fflush(stdout);
    xdg_wm_base_add_listener(c->wm, &wm_l, c);
    wl_seat_add_listener(c->seat, &seat_l, c);
    c->dd = wl_data_device_manager_get_data_device(c->ddm, c->seat);
    wl_data_device_add_listener(c->dd, &dd_l, c);
    c->surf = wl_compositor_create_surface(c->comp);
    c->xs = xdg_wm_base_get_xdg_surface(c->wm, c->surf);
    xdg_surface_add_listener(c->xs, &xs_l, c);
    c->tl = xdg_surface_get_toplevel(c->xs);
    xdg_toplevel_add_listener(c->tl, &tl_l, c);
    xdg_toplevel_set_app_id(c->tl, app_id);
    xdg_toplevel_set_title(c->tl, tag);
    if (g_min_w > 0 && g_min_h > 0)
        xdg_toplevel_set_min_size(c->tl, g_min_w, g_min_h);
    wl_surface_commit(c->surf);
    wl_display_flush(c->dpy);
    return 0;
}

static long long now_ms(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (long long)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

/* One pass over all connections (and a pending paste pipe): dispatch what is there. */
static int pump(struct conn **cs, int n, int timeout_ms)
{
    struct pollfd fds[8];
    int k = 0;
    for (int i = 0; i < n; ++i) {
        while (wl_display_prepare_read(cs[i]->dpy) != 0)
            wl_display_dispatch_pending(cs[i]->dpy);
        wl_display_flush(cs[i]->dpy);
        fds[k].fd = wl_display_get_fd(cs[i]->dpy);
        fds[k].events = POLLIN;
        fds[k].revents = 0;
        ++k;
    }
    int pipe_conn = -1;
    for (int i = 0; i < n; ++i) {
        if (cs[i]->pipe_fd >= 0) {
            fds[k].fd = cs[i]->pipe_fd;
            fds[k].events = POLLIN;
            fds[k].revents = 0;
            pipe_conn = i;
            ++k;
            break;
        }
    }
    const int r = poll(fds, (nfds_t)k, timeout_ms);
    for (int i = 0; i < n; ++i) {
        if (r > 0 && (fds[i].revents & POLLIN)) {
            if (wl_display_read_events(cs[i]->dpy) != 0)
                return -1;
        } else {
            wl_display_cancel_read(cs[i]->dpy);
        }
        if (wl_display_dispatch_pending(cs[i]->dpy) < 0)
            return -1;
    }
    if (pipe_conn >= 0 && r > 0 && (fds[n].revents & (POLLIN | POLLHUP))) {
        struct conn *c = cs[pipe_conn];
        const ssize_t got = read(c->pipe_fd, c->buf + c->len, sizeof c->buf - 1 - c->len);
        if (got > 0) {
            c->len += (size_t)got;
        } else {
            close(c->pipe_fd);
            c->pipe_fd = -1;
            c->buf[c->len] = 0;
            c->pasted = 1;
            say(c, "pasted '%s'", c->buf);
        }
    }
    return 0;
}

int main(int argc, char **argv)
{
    const char *pair = NULL;
    const char *app_id = NULL;
    int animate = 0, ignore_term = 0;
    for (int i = 1; i < argc; ++i) {
        if (!strcmp(argv[i], "--pair") && i + 1 < argc) pair = argv[++i];
        else if (!strcmp(argv[i], "--animate")) animate = 1;
        else if (!strcmp(argv[i], "--remap")) { g_remap = 1; animate = 1; }
        else if (!strcmp(argv[i], "--globals")) g_globals = 1;
        else if (!strcmp(argv[i], "--linger")) g_linger = 1;
        else if (!strcmp(argv[i], "--ignore-term")) ignore_term = 1;
        else if (!strcmp(argv[i], "--ignore-close")) g_ignore_close = 1;
        else if (!strcmp(argv[i], "--app-id") && i + 1 < argc) app_id = argv[++i];
        else if (!strcmp(argv[i], "--min-size") && i + 1 < argc) {
            if (sscanf(argv[++i], "%dx%d", &g_min_w, &g_min_h) != 2) return 2;
        }
    }
    if (ignore_term) {
        signal(SIGTERM, SIG_IGN);
        printf("shellclient: ignoring SIGTERM\n");
        fflush(stdout);
    }
    struct conn a, b;
    struct conn *cs[2] = {&a, &b};
    if (pair) {
        if (conn_open(&a, "copier", "org.tessera.ShellClient.Copier", 0xff3080c0) != 0)
            return 2;
        a.copy_text = pair;
        /* The paster maps once the copier owns the selection, so it is the newest
         * window and gets the keyboard focus (and with it the selection offer). */
        long long deadline = now_ms() + 20000;
        while (!a.copied && !g_failed && now_ms() < deadline)
            if (pump(cs, 1, 100) < 0) return 2;
        if (!a.copied) { printf("copier: never got keyboard focus\n"); fflush(stdout); return 2; }
        /* Wait until the compositor has the selection (it offers it back to the
         * focused copier), so the paster cannot connect before set_selection is handled. */
        while (!a.owns && !g_failed && now_ms() < deadline)
            if (pump(cs, 1, 100) < 0) return 2;
        if (conn_open(&b, "paster", "org.tessera.ShellClient.Paster", 0xffc06030) != 0)
            return 2;
        b.paste = 1;
        deadline = now_ms() + 20000;
        while (!b.pasted && !g_failed && now_ms() < deadline)
            if (pump(cs, 2, 100) < 0) return 2;
        if (!b.pasted) { printf("paster: no selection received\n"); fflush(stdout); return 2; }
        /* Keep the windows up for the screenshot; tessera ends us when it quits. */
        while (pump(cs, 2, 1000) >= 0) {}
        return 0;
    }
    const char *tag = g_remap ? "remap" : animate ? "animator" : (g_linger ? "linger" : "client");
    if (!app_id)
        app_id = animate ? "org.tessera.ShellClient.Animator" : "org.tessera.ShellClient";
    if (conn_open(&a, tag, app_id, 0xff20a060) != 0)
        return 2;
    a.animate = animate;
    long long next = now_ms() + 500;
    int last = 0, stalls = 0, hidden = 0;
    for (;;) {
        if (pump(cs, 1, 100) < 0)
            return g_linger ? 0 : 2;
        if (animate && now_ms() >= next) {
            const int n = a.frames - last;
            last = a.frames;
            next += 500;
            if (n > 0) printf("animator: frames %d\n", n);
            else printf("animator: frames stalled\n");
            fflush(stdout);
            stalls = n > 0 ? 0 : stalls + 1;
        }
        if (g_remap && !hidden && stalls >= 2) {
            /* hide and show in one go: the shell sees the old window go and the new one
             * come between two of its frames */
            remap_hide(&a);
            remap_show(&a, app_id);
            hidden = 1;
        }
    }
}
