// SPDX-License-Identifier: GPL-3.0-or-later
#include "textinputprimer.h"

#include <QSocketNotifier>
#include <QtWaylandCompositor/QWaylandCompositor>

#include <cerrno>
#include <cstring>
#include <sys/socket.h>
#include <unistd.h>
#include <wayland-client-core.h>
#include <wayland-client-protocol.h>
#include <wayland-server-core.h>

namespace {

// zwp_text_input_manager_v3 / zwp_text_input_v3 (text-input-unstable-v3), as much as the one
// request needs: the manager's two requests, and the text input's messages so that
// libwayland can name whatever the compositor sends before the connection is closed.
extern const wl_interface textInputInterface;
const wl_interface *kNoTypes[] = { nullptr, nullptr, nullptr, nullptr };
const wl_interface *kGetTextInputTypes[] = { &textInputInterface, &wl_seat_interface };
const wl_interface *kSurfaceTypes[] = { &wl_surface_interface };

const wl_message kManagerRequests[] = {
    { "destroy", "", kNoTypes },
    { "get_text_input", "no", kGetTextInputTypes },
};
const wl_interface managerInterface = { "zwp_text_input_manager_v3", 1, 2, kManagerRequests, 0, nullptr };

const wl_message kTextInputRequests[] = {
    { "destroy", "", kNoTypes },
    { "enable", "", kNoTypes },
    { "disable", "", kNoTypes },
    { "set_surrounding_text", "sii", kNoTypes },
    { "set_text_change_cause", "u", kNoTypes },
    { "set_content_type", "uu", kNoTypes },
    { "set_cursor_rectangle", "iiii", kNoTypes },
    { "commit", "", kNoTypes },
};
const wl_message kTextInputEvents[] = {
    { "enter", "o", kSurfaceTypes },
    { "leave", "o", kSurfaceTypes },
    { "preedit_string", "?sii", kNoTypes },
    { "commit_string", "?s", kNoTypes },
    { "delete_surrounding_text", "uu", kNoTypes },
    { "done", "u", kNoTypes },
};
const wl_interface textInputInterface = { "zwp_text_input_v3", 1, 8, kTextInputRequests, 6, kTextInputEvents };

void onGlobal(void *data, wl_registry *registry, uint32_t name, const char *interface, uint32_t version)
{
    static_cast<TextInputPrimer *>(data)->global(registry, name, interface, version);
}
void onGlobalRemove(void *, wl_registry *, uint32_t) {}
const wl_registry_listener kRegistryListener = { onGlobal, onGlobalRemove };

void onSync(void *data, wl_callback *, uint32_t)
{
    static_cast<TextInputPrimer *>(data)->synced();
}
const wl_callback_listener kSyncListener = { onSync };

} // namespace

TextInputPrimer::TextInputPrimer(QWaylandCompositor *compositor, QObject *parent)
    : QObject(parent)
{
    wl_display *server = compositor ? compositor->display() : nullptr;
    int fds[2] = { -1, -1 };
    if (!server || socketpair(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0, fds) != 0) {
        m_done = true;
        return;
    }
    if (!wl_client_create(server, fds[0])) {
        close(fds[0]);
        close(fds[1]);
        m_done = true;
        return;
    }
    m_display = wl_display_connect_to_fd(fds[1]);   // owns fds[1] from here on
    if (!m_display) {
        close(fds[1]);
        m_done = true;
        return;
    }
    m_registry = wl_display_get_registry(m_display);
    wl_registry_add_listener(m_registry, &kRegistryListener, this);
    m_sync = wl_display_sync(m_display);
    wl_callback_add_listener(m_sync, &kSyncListener, this);
    m_notifier = new QSocketNotifier(wl_display_get_fd(m_display), QSocketNotifier::Read, this);
    connect(m_notifier, &QSocketNotifier::activated, this, &TextInputPrimer::readEvents);
    wl_display_flush(m_display);
}

TextInputPrimer::~TextInputPrimer()
{
    finish(false);
}

void TextInputPrimer::readEvents()
{
    if (!m_display)
        return;
    while (wl_display_prepare_read(m_display) != 0)
        wl_display_dispatch_pending(m_display);
    if (!m_display)
        return;     // finished inside a handler
    wl_display_flush(m_display);
    if (wl_display_read_events(m_display) < 0 && errno != EAGAIN) {
        finish(false);
        return;
    }
    wl_display_dispatch_pending(m_display);
    if (m_display)
        wl_display_flush(m_display);
}

void TextInputPrimer::global(wl_registry *registry, uint32_t name, const char *interface, uint32_t version)
{
    Q_UNUSED(version);
    if (!m_seat && !strcmp(interface, "wl_seat"))
        m_seat = static_cast<wl_seat *>(wl_registry_bind(registry, name, &wl_seat_interface, 1));
    else if (!m_manager && !strcmp(interface, managerInterface.name))
        m_manager = static_cast<wl_proxy *>(wl_registry_bind(registry, name, &managerInterface, 1));
}

void TextInputPrimer::synced()
{
    if (m_sync) {
        wl_callback_destroy(m_sync);
        m_sync = nullptr;
    }
    if (m_stage == 0) {
        // Every global has been listed.
        if (!m_seat || !m_manager) {
            finish(false);
            return;
        }
        m_textInput = wl_proxy_marshal_flags(m_manager, 1 /* get_text_input */, &textInputInterface, 1, 0,
                                             nullptr, m_seat);
        m_stage = 1;
        m_sync = wl_display_sync(m_display);
        wl_callback_add_listener(m_sync, &kSyncListener, this);
        wl_display_flush(m_display);
        return;
    }
    // The compositor has handled the request: its text input object exists now.
    finish(true);
}

void TextInputPrimer::finish(bool created)
{
    if (!m_display) {
        if (!m_done) {
            m_done = true;
            Q_EMIT finished(created);
        }
        return;
    }
    if (m_notifier) {
        m_notifier->setEnabled(false);
        m_notifier->deleteLater();
        m_notifier = nullptr;
    }
    if (m_sync)
        wl_callback_destroy(m_sync);
    if (m_textInput)
        wl_proxy_destroy(m_textInput);
    if (m_manager)
        wl_proxy_destroy(m_manager);
    if (m_seat)
        wl_seat_destroy(m_seat);
    if (m_registry)
        wl_registry_destroy(m_registry);
    m_sync = nullptr;
    m_textInput = m_manager = nullptr;
    m_seat = nullptr;
    m_registry = nullptr;
    wl_display_disconnect(m_display);
    m_display = nullptr;
    m_done = true;
    Q_EMIT finished(created);
}
