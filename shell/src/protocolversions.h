// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QHash>
#include <QObject>
#include <QPointer>
#include <QSet>

struct wl_client;
struct wl_display;
struct wl_global;
struct wl_resource;
class QWaylandCompositor;

// Advertise newer versions of two globals Qt's compositor creates too old
// (device log, foot and other clients):
//   err: wayland.c:781: wl_data_device_manager: need interface version 3, but compositor only implements 1
//   err: wayland.c:781: wl_seat: need interface version 5, but compositor only implements 4
//   err: wayland.c:1852: no clipboard available (wl_data_device_manager not implemented by server)
//
// Qt (6.10 - 6.12) hard-codes wl_seat v4 and wl_data_device_manager v1 and offers no
// way to change them. Everything those clients need is already implemented by Qt:
//   wl_seat v5: adds wl_seat.release (Qt leaves the resource to client exit) and
//     wl_pointer.frame, which Qt never sends - PointerFrames below sends it after
//     each batch of pointer events, so v5 pointer clients still get their input.
//   wl_data_device_manager v3: adds wl_data_device.release and drag-and-drop
//     actions (set_actions/finish are accepted and ignored); the clipboard
//     (set_selection, offers, receive) is Qt's v1 code and works unchanged.
//
// The bump happens in a wl_display global filter (the only public hook into
// global advertisement): the first time a global is listed to a client, its
// version field is raised. libwayland has no setter, so the field is located
// by its neighbours (name, then version, both readable through the public
// wl_global_get_name/get_version) and the write is verified with
// wl_global_get_version(); on any mismatch the global is left alone and a
// warning is logged.
class ProtocolVersions : public QObject
{
    Q_OBJECT
public:
    explicit ProtocolVersions(QWaylandCompositor *compositor, QObject *parent = nullptr);
    ~ProtocolVersions() override;

    // interface name -> version to advertise (only raised, never lowered).
    void setTarget(const QByteArray &interfaceName, uint32_t version);
    // Install the global filter on the compositor's display (once it exists).
    void install();

    // Raise `global`'s advertised version to `version`. `client` must be one the
    // global is visible to (needed to read its name). Returns false if the
    // version field could not be located or the write did not stick.
    static bool raiseVersion(wl_global *global, const wl_client *client, uint32_t version);

    // Interfaces raised so far, with their new version (tests, logging).
    QHash<QByteArray, uint32_t> raised() const { return m_raised; }

private:
    static bool filter(const wl_client *client, const wl_global *global, void *data);
    void consider(const wl_client *client, const wl_global *global);

    QPointer<QWaylandCompositor> m_compositor;
    wl_display *m_display = nullptr;
    QHash<QByteArray, uint32_t> m_targets;
    QHash<QByteArray, uint32_t> m_raised;
    QSet<const wl_global *> m_done;
};

// Sends wl_pointer.frame (v5+) after pointer events. Qt's QWaylandPointer emits
// motion/button/axis but no frame; clients bound at v5 (now possible) group
// pointer events by frame and would otherwise sit on them. Watches mouse and
// wheel events of the output window and, once per event-loop pass, ends the
// group for the clients that have v5+ pointer resources.
class PointerFrames : public QObject
{
    Q_OBJECT
public:
    explicit PointerFrames(QWaylandCompositor *compositor, QObject *parent = nullptr);
    void watch(QObject *window);
    // Send a frame to every v5+ wl_pointer of every client now. Returns how many.
    int flush();

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;

private:
    QPointer<QWaylandCompositor> m_compositor;
    bool m_pending = false;
};
