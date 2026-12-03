// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>

struct wl_callback;
struct wl_display;
struct wl_proxy;
struct wl_registry;
struct wl_seat;
class QSocketNotifier;
class QWaylandCompositor;

// Makes Qt create the seat's text-input-v3 object before any app does.
//
// Qt's compositor creates its QWaylandTextInputV3 (one per seat) when the first client
// asks for a zwp_text_input_v3, and every surface connects to that object once, in the
// constructor of its QWaylandInputMethodControl. A surface that exists before the object
// does is never told that its text input was enabled: the item never accepts the input
// method and the on-screen keyboard stays down. GTK creates its text input when a field
// is first focused, long after its window, so the first GTK app of a session could not be
// typed into (a terminal such as foot creates it at start and was fine; so was every
// window opened after that first request).
//
// The class is not exported from Qt, so the object cannot be made directly. Instead the
// shell asks for one the way a client would: a private connection to its own display (a
// socket pair, never a listening socket), one get_text_input for the default seat, and
// the connection is closed again. Everything runs on the event loop; nothing blocks.
// Done once at start, before any app is launched.
class TextInputPrimer : public QObject
{
    Q_OBJECT
public:
    explicit TextInputPrimer(QWaylandCompositor *compositor, QObject *parent = nullptr);
    ~TextInputPrimer() override;

    bool done() const { return m_done; }

    // wl listeners
    void global(wl_registry *registry, uint32_t name, const char *interface, uint32_t version);
    void synced();

Q_SIGNALS:
    void finished(bool created);

private:
    void readEvents();
    void finish(bool created);

    wl_display *m_display = nullptr;
    wl_registry *m_registry = nullptr;
    wl_seat *m_seat = nullptr;
    wl_proxy *m_manager = nullptr;
    wl_proxy *m_textInput = nullptr;
    wl_callback *m_sync = nullptr;
    QSocketNotifier *m_notifier = nullptr;
    int m_stage = 0;
    bool m_done = false;
};
