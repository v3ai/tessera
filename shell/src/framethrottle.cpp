// SPDX-License-Identifier: GPL-3.0-or-later
#include "framethrottle.h"

#include <QQuickItem>
#include <QQuickWindow>
#include <QtWaylandCompositor/QWaylandCompositor>
#include <QtWaylandCompositor/QWaylandSurface>
#include <QtWaylandCompositor/QWaylandView>

FrameThrottle::FrameThrottle(QWaylandCompositor *compositor, QQuickWindow *window, QObject *parent)
    : QObject(parent)
    , m_compositor(compositor)
    , m_window(window)
{
    if (m_compositor)
        connect(m_compositor, &QWaylandCompositor::surfaceCreated, this, &FrameThrottle::track);
    if (m_window)
        connect(m_window, &QQuickWindow::afterAnimating, this, &FrameThrottle::update);
}

FrameThrottle::~FrameThrottle()
{
    for (Entry &e : m_surfaces)
        delete e.placeholder;
}

void FrameThrottle::track(QWaylandSurface *surface)
{
    if (!surface || m_surfaces.contains(surface))
        return;
    Entry e;
    e.surface = surface;
    m_surfaces.insert(surface, e);
    // A keep-alive client unmaps (null buffer) and maps again on the same wl_surface: that is
    // a first map again, and its first frame needs callbacks.
    connect(surface, &QWaylandSurface::hasContentChanged, this, [this, surface] {
        const auto it = m_surfaces.find(surface);
        if (it != m_surfaces.end() && !surface->hasContent())
            it->seen = false;
    });
    connect(surface, &QWaylandSurface::surfaceDestroyed, this, [this, surface] { untrack(surface); });
    connect(surface, &QObject::destroyed, this, [this, surface] { untrack(surface); });
}

void FrameThrottle::untrack(QWaylandSurface *surface)
{
    auto it = m_surfaces.find(surface);
    if (it == m_surfaces.end())
        return;
    QWaylandView *placeholder = it->placeholder;
    m_surfaces.erase(it);
    // The view holds a reference on the surface; dropping it lets Qt free it.
    delete placeholder;
}

bool FrameThrottle::isThrottled(QWaylandSurface *surface) const
{
    const auto it = m_surfaces.constFind(surface);
    return it != m_surfaces.cend() && it->throttled;
}

int FrameThrottle::throttledCount() const
{
    int n = 0;
    for (const Entry &e : m_surfaces)
        n += e.throttled ? 1 : 0;
    return n;
}

void FrameThrottle::setBlanked(bool blanked)
{
    if (m_blanked == blanked)
        return;
    m_blanked = blanked;
    update();
}

bool FrameThrottle::itemOnScreen(const QQuickItem *item)
{
    if (!item || !item->window() || !item->isVisible())
        return false;
    qreal opacity = 1;
    for (const QQuickItem *p = item; p; p = p->parentItem()) {
        opacity *= p->opacity();
        if (opacity <= 0.001)
            return false;
    }
    if (item->width() <= 0 || item->height() <= 0)
        return false;
    const QRectF r = item->mapRectToScene(QRectF(0, 0, item->width(), item->height()));
    const QRectF win(0, 0, item->window()->width(), item->window()->height());
    return r.intersects(win);
}

void FrameThrottle::update()
{
    // Deleted after the loop: dropping a view may free its surface (and untrack it).
    QList<QWaylandView *> released;
    for (auto it = m_surfaces.begin(); it != m_surfaces.end(); ++it) {
        Entry &e = it.value();
        QWaylandSurface *surface = e.surface;
        if (!surface)
            continue;
        const QList<QWaylandView *> views = surface->views();
        QWaylandView *shown = nullptr;
        bool hasItemView = false;
        if (!m_blanked) {
            // Prefer the current primary if it is on screen (it governs the client's rate).
            QWaylandView *primary = surface->primaryView();
            for (QWaylandView *v : views) {
                if (v == e.placeholder)
                    continue;
                auto *item = qobject_cast<QQuickItem *>(v->renderObject());
                if (!item)
                    continue;
                hasItemView = true;
                if (itemOnScreen(item) && (!shown || v == primary))
                    shown = v;
            }
        } else {
            for (QWaylandView *v : views)
                hasItemView = hasItemView || (v != e.placeholder && qobject_cast<QQuickItem *>(v->renderObject()));
        }
        // The window went away and a new one maps on the same surface (keep-alive client
        // re-showing its window): like a first map, not paused until it is on screen again.
        if (e.hadItemView && !hasItemView)
            e.seen = false;
        e.hadItemView = hasItemView;
        if (!surface->hasContent())
            e.seen = false; // unmapped or no first frame yet: needs callbacks to draw one
        // A surface nobody draws yet (just created, not in the model) is left to Qt,
        // and so is one that was never on screen: the shell keeps a launching app
        // hidden until it has drawn at the configured size, and the client needs
        // frame callbacks to get there (pausing it would deadlock the launch).
        if (shown)
            e.seen = true;
        const bool throttle = hasItemView && !shown && e.seen && surface->hasContent();
        if (throttle) {
            if (!e.placeholder) {
                e.placeholder = new QWaylandView(nullptr, nullptr);
                e.placeholder->setSurface(surface);
            }
            if (surface->primaryView() != e.placeholder)
                surface->setPrimaryView(e.placeholder);
        } else {
            if (shown && surface->primaryView() != shown)
                surface->setPrimaryView(shown);
            if (e.placeholder) {
                released << e.placeholder; // and the buffer it held
                e.placeholder = nullptr;
            }
        }
        if (e.throttled != throttle) {
            e.throttled = throttle;
            Q_EMIT throttledChanged(surface, throttle);
        }
    }
    qDeleteAll(released);
}
