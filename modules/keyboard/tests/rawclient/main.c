// SPDX-License-Identifier: GPL-3.0-or-later
// tessera-keyboard-rawclient - a raw Wayland client (xdg-shell, one shm buffer) that takes
// text the way a terminal emulator does: it enables zwp_text_input_v3 when it gets the
// text-input focus, never reports the text around its caret, ignores
// delete_surrounding_text and edits its line only from commit_string and from real
// keyboard keys (wl_keyboard: BackSpace, Return, arrows). It is the other half of
// keyboard.e2e_terminal: the on-screen keyboard must reach such a client with key events.
//
//   --surrounding   behave like a text field instead: report the text around the caret
//                   (set_surrounding_text) and honour delete_surrounding_text
//   --late          create the text input 300 ms after the window is mapped and focused,
//                   as GTK does when a field is first focused (it is then enabled at once)
//
// Output (stdout): "rawclient: text=<line>" after every change, "rawclient: line=<line>"
// when Return arrives (the line is then cleared), "rawclient: key <name>" for other keys,
// "rawclient: delete_surrounding <before> <after> ignored|applied".
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
#include <wayland-client.h>
#include <xkbcommon/xkbcommon.h>
#include "text-input-unstable-v3-client-protocol.h"
#include "xdg-shell-client-protocol.h"

static struct wl_compositor *comp;
static struct wl_shm *shm;
static struct xdg_wm_base *wm;
static struct wl_seat *seat;
static struct wl_keyboard *keyboard;
static struct zwp_text_input_manager_v3 *ti_manager;
static struct zwp_text_input_v3 *ti;
static struct xkb_context *xkb;
static struct xkb_keymap *keymap;
static struct xkb_state *xkb_state;
static int configured;
static int surrounding;
static int late;
static int focused;

static char line[4096];
static char pending_commit[1024];
static int has_commit;
static uint32_t pending_before, pending_after;
static int has_delete;

static void say(const char *what)
{
    printf("rawclient: %s=%s\n", what, line);
    fflush(stdout);
}

static void report_surrounding(void)
{
    if (!surrounding || !ti)
        return;
    const int len = (int)strlen(line);
    zwp_text_input_v3_set_surrounding_text(ti, line, len, len);
    zwp_text_input_v3_set_text_change_cause(ti, ZWP_TEXT_INPUT_V3_CHANGE_CAUSE_INPUT_METHOD);
    zwp_text_input_v3_commit(ti);
}

// Remove the last UTF-8 character.
static void backspace(void)
{
    size_t n = strlen(line);
    if (!n)
        return;
    do {
        --n;
    } while (n > 0 && ((unsigned char)line[n] & 0xc0) == 0x80);
    line[n] = 0;
}

static void enter_line(void)
{
    say("line");
    line[0] = 0;
    say("text");
}

static void append(const char *text)
{
    for (const char *c = text; *c; ++c) {
        if (*c == '\r' || *c == '\n') {
            enter_line();
            continue;
        }
        const size_t n = strlen(line);
        if (n + 1 < sizeof line) {
            line[n] = *c;
            line[n + 1] = 0;
        }
    }
}

// ---- text-input-v3
static void ti_enable(struct zwp_text_input_v3 *t)
{
    zwp_text_input_v3_enable(t);
    zwp_text_input_v3_set_content_type(t, ZWP_TEXT_INPUT_V3_CONTENT_HINT_NONE,
                                       surrounding ? ZWP_TEXT_INPUT_V3_CONTENT_PURPOSE_NORMAL
                                                   : ZWP_TEXT_INPUT_V3_CONTENT_PURPOSE_TERMINAL);
    zwp_text_input_v3_set_cursor_rectangle(t, 8, 8, 1, 16);
    if (surrounding) {
        const int len = (int)strlen(line);
        zwp_text_input_v3_set_surrounding_text(t, line, len, len);
    }
    zwp_text_input_v3_commit(t);
    printf("rawclient: text-input enabled\n");
    fflush(stdout);
}
static void ti_enter(void *d, struct zwp_text_input_v3 *t, struct wl_surface *s)
{
    (void)d; (void)s;
    focused = 1;
    ti_enable(t);
}
static void ti_leave(void *d, struct zwp_text_input_v3 *t, struct wl_surface *s)
{
    (void)d; (void)s;
    focused = 0;
    zwp_text_input_v3_disable(t);
    zwp_text_input_v3_commit(t);
}
static void ti_preedit(void *d, struct zwp_text_input_v3 *t, const char *text, int32_t b, int32_t e)
{
    (void)d; (void)t; (void)text; (void)b; (void)e;
}
static void ti_commit(void *d, struct zwp_text_input_v3 *t, const char *text)
{
    (void)d; (void)t;
    snprintf(pending_commit, sizeof pending_commit, "%s", text ? text : "");
    has_commit = 1;
}
static void ti_delete(void *d, struct zwp_text_input_v3 *t, uint32_t before, uint32_t after)
{
    (void)d; (void)t;
    pending_before = before;
    pending_after = after;
    has_delete = 1;
}
static void ti_done(void *d, struct zwp_text_input_v3 *t, uint32_t serial)
{
    (void)d; (void)t; (void)serial;
    int changed = 0;
    if (has_delete) {
        if (surrounding) {
            size_t n = strlen(line);
            n = pending_before > n ? 0 : n - pending_before;
            line[n] = 0;
            changed = 1;
        }
        printf("rawclient: delete_surrounding %u %u %s\n", pending_before, pending_after,
               surrounding ? "applied" : "ignored");
        fflush(stdout);
    }
    if (has_commit && pending_commit[0]) {
        append(pending_commit);
        changed = 1;
    }
    has_delete = has_commit = 0;
    pending_commit[0] = 0;
    if (changed) {
        say("text");
        report_surrounding();
    }
}
static const struct zwp_text_input_v3_listener ti_l = {ti_enter, ti_leave, ti_preedit, ti_commit, ti_delete, ti_done};

// ---- wl_keyboard
static void kb_keymap(void *d, struct wl_keyboard *k, uint32_t format, int32_t fd, uint32_t size)
{
    (void)d; (void)k;
    if (format == WL_KEYBOARD_KEYMAP_FORMAT_XKB_V1) {
        char *map = mmap(NULL, size, PROT_READ, MAP_PRIVATE, fd, 0);
        if (map != MAP_FAILED) {
            xkb_state_unref(xkb_state);
            xkb_keymap_unref(keymap);
            keymap = xkb_keymap_new_from_string(xkb, map, XKB_KEYMAP_FORMAT_TEXT_V1, XKB_KEYMAP_COMPILE_NO_FLAGS);
            xkb_state = keymap ? xkb_state_new(keymap) : NULL;
            munmap(map, size);
        }
    }
    close(fd);
}
static void kb_enter(void *d, struct wl_keyboard *k, uint32_t s, struct wl_surface *surf, struct wl_array *keys)
{
    (void)d; (void)k; (void)s; (void)surf; (void)keys;
    printf("rawclient: keyboard focus\n");
    fflush(stdout);
}
static void kb_leave(void *d, struct wl_keyboard *k, uint32_t s, struct wl_surface *surf)
{
    (void)d; (void)k; (void)s; (void)surf;
}
static void kb_key(void *d, struct wl_keyboard *k, uint32_t serial, uint32_t time, uint32_t key, uint32_t state)
{
    (void)d; (void)k; (void)serial; (void)time;
    if (state != WL_KEYBOARD_KEY_STATE_PRESSED || !xkb_state)
        return;
    const xkb_keysym_t sym = xkb_state_key_get_one_sym(xkb_state, key + 8);
    if (sym == XKB_KEY_BackSpace) {
        backspace();
        say("text");
        report_surrounding();
    } else if (sym == XKB_KEY_Return || sym == XKB_KEY_KP_Enter) {
        enter_line();
        report_surrounding();
    } else {
        char name[64] = "";
        xkb_keysym_get_name(sym, name, sizeof name);
        char utf8[16] = "";
        // A terminal also takes plain typed keys (not used by the on-screen keyboard).
        if (xkb_state_key_get_utf8(xkb_state, key + 8, utf8, sizeof utf8) > 0 && (unsigned char)utf8[0] >= 0x20
            && utf8[0] != 0x7f) {
            append(utf8);
            say("text");
            report_surrounding();
        } else {
            printf("rawclient: key %s\n", name);
            fflush(stdout);
        }
    }
}
static void kb_modifiers(void *d, struct wl_keyboard *k, uint32_t serial, uint32_t dep, uint32_t lat, uint32_t lock, uint32_t group)
{
    (void)d; (void)k; (void)serial;
    if (xkb_state)
        xkb_state_update_mask(xkb_state, dep, lat, lock, 0, 0, group);
}
static void kb_repeat(void *d, struct wl_keyboard *k, int32_t rate, int32_t delay) { (void)d; (void)k; (void)rate; (void)delay; }
static const struct wl_keyboard_listener kb_l = {kb_keymap, kb_enter, kb_leave, kb_key, kb_modifiers, kb_repeat};

static void seat_caps(void *d, struct wl_seat *s, uint32_t caps)
{
    (void)d;
    if ((caps & WL_SEAT_CAPABILITY_KEYBOARD) && !keyboard) {
        keyboard = wl_seat_get_keyboard(s);
        wl_keyboard_add_listener(keyboard, &kb_l, NULL);
    }
}
static void seat_name(void *d, struct wl_seat *s, const char *n) { (void)d; (void)s; (void)n; }
static const struct wl_seat_listener seat_l = {seat_caps, seat_name};

// ---- globals, window
static void global(void *d, struct wl_registry *r, uint32_t n, const char *i, uint32_t v)
{
    (void)d; (void)v;
    if (!strcmp(i, "wl_compositor")) comp = wl_registry_bind(r, n, &wl_compositor_interface, 1);
    else if (!strcmp(i, "wl_shm")) shm = wl_registry_bind(r, n, &wl_shm_interface, 1);
    else if (!strcmp(i, "xdg_wm_base")) wm = wl_registry_bind(r, n, &xdg_wm_base_interface, 1);
    else if (!strcmp(i, "wl_seat") && !seat) seat = wl_registry_bind(r, n, &wl_seat_interface, v < 4 ? v : 4);
    else if (!strcmp(i, "zwp_text_input_manager_v3"))
        ti_manager = wl_registry_bind(r, n, &zwp_text_input_manager_v3_interface, 1);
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

int main(int argc, char **argv)
{
    for (int i = 1; i < argc; ++i)
        if (!strcmp(argv[i], "--surrounding"))
            surrounding = 1;
        else if (!strcmp(argv[i], "--late"))
            late = 1;
    struct wl_display *dpy = wl_display_connect(NULL);
    if (!dpy) { fprintf(stderr, "rawclient: no display\n"); return 1; }
    xkb = xkb_context_new(XKB_CONTEXT_NO_FLAGS);
    struct wl_registry *reg = wl_display_get_registry(dpy);
    wl_registry_add_listener(reg, &reg_l, NULL);
    wl_display_roundtrip(dpy);
    if (!comp || !shm || !wm || !seat || !ti_manager) { fprintf(stderr, "rawclient: missing globals\n"); return 1; }
    xdg_wm_base_add_listener(wm, &wm_l, NULL);
    wl_seat_add_listener(seat, &seat_l, NULL);
    if (!late) {
        ti = zwp_text_input_manager_v3_get_text_input(ti_manager, seat);
        zwp_text_input_v3_add_listener(ti, &ti_l, NULL);
    }
    struct wl_surface *surf = wl_compositor_create_surface(comp);
    struct xdg_surface *xs = xdg_wm_base_get_xdg_surface(wm, surf);
    xdg_surface_add_listener(xs, &xs_l, NULL);
    struct xdg_toplevel *tl = xdg_surface_get_toplevel(xs);
    xdg_toplevel_add_listener(tl, &tl_l, NULL);
    xdg_toplevel_set_app_id(tl, "org.tessera.KeyboardRawClient");
    xdg_toplevel_set_title(tl, "Keyboard raw client");
    wl_surface_commit(surf);
    while (!configured && wl_display_dispatch(dpy) >= 0) {}
    const int w = 64, h = 64, stride = w * 4, size = stride * h;
    int fd = memfd_create("rawclient", 0);
    if (fd < 0 || ftruncate(fd, size) < 0) return 1;
    uint32_t *px = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (px == MAP_FAILED) return 1;
    for (int i = 0; i < w * h; ++i) px[i] = 0xff101014;
    struct wl_shm_pool *pool = wl_shm_create_pool(shm, fd, size);
    struct wl_buffer *buf = wl_shm_pool_create_buffer(pool, 0, w, h, stride, WL_SHM_FORMAT_XRGB8888);
    wl_surface_attach(surf, buf, 0, 0);
    wl_surface_commit(surf);
    printf("rawclient: mapped (%s)\n", surrounding ? "text field" : "terminal");
    fflush(stdout);
    if (late) {
        wl_display_roundtrip(dpy);
        usleep(300 * 1000);
        ti = zwp_text_input_manager_v3_get_text_input(ti_manager, seat);
        zwp_text_input_v3_add_listener(ti, &ti_l, NULL);
        // No enter event for a text input created while the surface already has the
        // focus: enable it right away, like a toolkit whose field is focused.
        ti_enable(ti);
    }
    while (wl_display_dispatch(dpy) >= 0) {}
    return 0;
}
