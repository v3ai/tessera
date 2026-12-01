// SPDX-License-Identifier: GPL-3.0-or-later
#include "protocolversions.h"

#include <QCoreApplication>
#include <QEvent>
#include <QtWaylandCompositor/QWaylandCompositor>

#include <cstring>
#include <wayland-server-core.h>
#include <wayland-server-protocol.h>
#include <wayland-version.h>

// wl_global_get_name() appeared in libwayland 1.22.
#define TESSERA_HAVE_GLOBAL_GET_NAME \
    (WAYLAND_VERSION_MAJOR > 1 || (WAYLAND_VERSION_MAJOR == 1 && WAYLAND_VERSION_MINOR >= 22))

namespace {
// The filter calls wl_global_get_name(), which runs the filter again.
thread_local bool tl_inFilter = false;
}

ProtocolVersions::ProtocolVersions(QWaylandCompositor *compositor, QObject *parent)
    : QObject(parent)
    , m_compositor(compositor)
{
}

ProtocolVersions::~ProtocolVersions()
{
    if (m_display)
        wl_display_set_global_filter(m_display, nullptr, nullptr);
}

void ProtocolVersions::setTarget(const QByteArray &interfaceName, uint32_t version)
{
    m_targets.insert(interfaceName, version);
}

void ProtocolVersions::install()
{
    if (!m_compositor || !m_compositor->display() || m_display)
        return;
    m_display = m_compositor->display();
    wl_display_set_global_filter(m_display, &ProtocolVersions::filter, this);
}

bool ProtocolVersions::filter(const wl_client *client, const wl_global *global, void *data)
{
    if (!tl_inFilter) {
        tl_inFilter = true;
        static_cast<ProtocolVersions *>(data)->consider(client, global);
        tl_inFilter = false;
    }
    return true; // never hides a global
}

void ProtocolVersions::consider(const wl_client *client, const wl_global *global)
{
    if (m_done.contains(global))
        return;
    const wl_interface *iface = wl_global_get_interface(global);
    if (!iface || !iface->name)
        return;
    const QByteArray name(iface->name);
    const auto it = m_targets.constFind(name);
    if (it == m_targets.cend())
        return;
    m_done.insert(global);
    const uint32_t before = wl_global_get_version(global);
    if (before >= it.value())
        return;
    // The filter gets a const pointer; the global itself is a plain heap object.
    if (raiseVersion(const_cast<wl_global *>(global), client, it.value())) {
        m_raised.insert(name, it.value());
        qInfo("tessera: advertising %s v%u (Qt created v%u)", iface->name, it.value(), before);
    } else {
        qWarning("tessera: could not raise %s from v%u to v%u (libwayland layout not recognised)",
                 iface->name, before, it.value());
    }
}

bool ProtocolVersions::raiseVersion(wl_global *global, const wl_client *client, uint32_t version)
{
#if TESSERA_HAVE_GLOBAL_GET_NAME
    if (!global || !client)
        return false;
    // struct wl_global starts with { wl_display *display; const wl_interface *interface; ...}
    // and keeps `uint32_t name; uint32_t version;` adjacent a few pointers later
    // (1.21: right after interface; 1.23+: after a wl_list). Verify the prefix,
    // then find the one (name, version) pair in that window.
    auto *bytes = reinterpret_cast<unsigned char *>(global);
    void *displayField = nullptr;
    void *interfaceField = nullptr;
    std::memcpy(&displayField, bytes, sizeof(void *));
    std::memcpy(&interfaceField, bytes + sizeof(void *), sizeof(void *));
    if (displayField != wl_global_get_display(global)
        || interfaceField != static_cast<const void *>(wl_global_get_interface(global)))
        return false;
    const uint32_t name = wl_global_get_name(global, client);
    const uint32_t current = wl_global_get_version(global);
    if (name == 0 || current == 0)
        return false;
    const size_t from = 2 * sizeof(void *);
    const size_t to = from + 4 * sizeof(void *); // exclusive, start of the pair
    size_t found = 0;
    int matches = 0;
    for (size_t off = from; off < to; off += sizeof(uint32_t)) {
        uint32_t a = 0, b = 0;
        std::memcpy(&a, bytes + off, sizeof a);
        std::memcpy(&b, bytes + off + sizeof a, sizeof b);
        if (a == name && b == current) {
            found = off + sizeof a;
            ++matches;
        }
    }
    if (matches != 1)
        return false;
    std::memcpy(bytes + found, &version, sizeof version);
    if (wl_global_get_version(global) == version)
        return true;
    std::memcpy(bytes + found, &current, sizeof current); // put it back
    return false;
#else
    Q_UNUSED(global);
    Q_UNUSED(client);
    Q_UNUSED(version);
    return false;
#endif
}

// ----------------------------------------------------------------- PointerFrames

PointerFrames::PointerFrames(QWaylandCompositor *compositor, QObject *parent)
    : QObject(parent)
    , m_compositor(compositor)
{
}

void PointerFrames::watch(QObject *window)
{
    if (window)
        window->installEventFilter(this);
}

bool PointerFrames::eventFilter(QObject *watched, QEvent *event)
{
    switch (event->type()) {
    case QEvent::MouseButtonPress:
    case QEvent::MouseButtonRelease:
    case QEvent::MouseMove:
    case QEvent::Wheel:
    case QEvent::Leave:
    case QEvent::Enter:
        if (!m_pending) {
            // After the item has forwarded the event to the client.
            m_pending = true;
            QMetaObject::invokeMethod(this, [this] {
                m_pending = false;
                flush();
            }, Qt::QueuedConnection);
        }
        break;
    default:
        break;
    }
    return QObject::eventFilter(watched, event);
}

int PointerFrames::flush()
{
    if (!m_compositor || !m_compositor->display())
        return 0;
    wl_display *display = m_compositor->display();
    int sent = 0;
    wl_list *clients = wl_display_get_client_list(display);
    wl_client *client = nullptr;
    wl_client_for_each(client, clients) {
        wl_client_for_each_resource(client, [](wl_resource *r, void *user) -> wl_iterator_result {
            const char *cls = wl_resource_get_class(r);
            if (cls && std::strcmp(cls, "wl_pointer") == 0
                && wl_resource_get_version(r) >= WL_POINTER_FRAME_SINCE_VERSION) {
                wl_pointer_send_frame(r);
                ++*static_cast<int *>(user);
            }
            return WL_ITERATOR_CONTINUE;
        }, &sent);
    }
    if (sent > 0)
        wl_display_flush_clients(display);
    return sent;
}
