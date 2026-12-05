// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QHash>
#include <QObject>
#include <QPointer>

class QQuickItem;
class QQuickWindow;
class QWaylandCompositor;
class QWaylandSurface;
class QWaylandView;

// Hidden client surfaces get no frame callbacks (device bugs W5 and W6).
//
// Qt's output sends wl_surface.frame done to every surface that has a view in the
// output window after every rendered frame - visible or not. A background app
// (camera viewfinder, video, any animation) therefore keeps drawing, each of its
// commits marks its (invisible) item dirty and the shell renders again: a loop at
// up to the display rate with nothing on screen changing. The FP4 sat at its
// maximum GPU clock with the camera in the background.
//
// Frame callbacks are the Wayland way to tell a client it is not visible (Qt
// clients stop rendering and report their window as not exposed after ~100 ms
// without one; GTK and most toolkits throttle likewise). xdg-shell's
// "suspended" state would say it explicitly, but Qt's xdg-shell speaks v1 only;
// the activated state already follows keyboard focus (AppWindowModel).
//
// Qt only sends callbacks through a surface's *primary* view. Before each frame
// (QQuickWindow::afterAnimating, GUI thread) this decides per surface whether any
// of its views is on screen: the item and its ancestors visible, with opacity,
// intersecting the window, and the shell not blanked. A hidden surface's primary
// view becomes a private placeholder view with no output, so it gets nothing; when
// a view is shown again it is made primary and callbacks resume with the next frame.
// Only surfaces that have been on screen once since they were (re)mapped, and have content,
// are paused (a keep-alive client that unmaps and maps again on the same wl_surface starts over): a launching app stays
// hidden until it draws at its configured size and needs callbacks for that.
// wl_surface.enter/leave are untouched (Qt sends them per output view).
class FrameThrottle : public QObject
{
    Q_OBJECT
public:
    FrameThrottle(QWaylandCompositor *compositor, QQuickWindow *window, QObject *parent = nullptr);
    ~FrameThrottle() override;

    // Whether `surface` gets frame callbacks now (as of the last update()).
    bool isThrottled(QWaylandSurface *surface) const;
    int throttledCount() const;
    // Re-evaluate all surfaces now (normally once per frame). The screen counts as
    // off while `blanked` (power module: display off) - see setBlanked().
    void update();
    void setBlanked(bool blanked);

    // An item counts as on screen when it and all its ancestors are visible, the
    // accumulated opacity is above zero and its scene rect meets the window.
    static bool itemOnScreen(const QQuickItem *item);

Q_SIGNALS:
    void throttledChanged(QWaylandSurface *surface, bool throttled);

private:
    void track(QWaylandSurface *surface);
    void untrack(QWaylandSurface *surface);

    QPointer<QWaylandCompositor> m_compositor;
    QPointer<QQuickWindow> m_window;
    bool m_blanked = false;
    struct Entry {
        QPointer<QWaylandSurface> surface;
        QWaylandView *placeholder = nullptr; // owned
        bool throttled = false;
        bool seen = false; // has been on screen since it was last (re)mapped
        bool hadItemView = false; // a window item drew this surface at the last update
    };
    QHash<QWaylandSurface *, Entry> m_surfaces;
};
