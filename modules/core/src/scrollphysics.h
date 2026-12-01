// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QtQml/qqmlregistration.h>

#include "velocitytracker.h"

namespace TesseraPrivate {
class ScrollTicker;
}

// ScrollPhysics — the shell's scrolling model on one axis (motion spec 3.1-3.4), the twin of the
// Kit engine. It owns the offset; the view binds to it:
//
//   ListView {
//       id: list; interactive: false
//       contentY: physics.position
//       ScrollPhysics { id: physics; minimum: list.originY; viewportSize: list.height
//                       maximum: Math.max(list.originY, list.originY + list.contentHeight - list.height) }
//       // feed the finger along the axis (scene or item coordinates, any origin):
//       PointHandler { onPointChanged: ... physics.touchDown(y) / touchMove(y) / touchUp() }
//   }
//
// - Tracking: nothing moves until the finger has gone `slop` (10 pt); offsets count from there (no
//   jump). 1:1 in bounds, rubber band past them (2.6: c 0.55, d = viewportSize); moving back
//   un-stretches along the same curve.
// - Release: velocity from VelocityTracker (100 ms window, 80 ms rest rule, 8000 pt/s cap).
//   Exponential decay pos(t) = p0 + v0/1000 * r (1 - r^t) / (1 - r), r = `rate` per ms (0.998;
//   0.99 for pickers), stops below 5 pt/s and snaps to the pixel grid (`pixelRatio`).
//   A flick while still coasting the same way faster than 600 pt/s adds 0.8 x the coasting speed.
// - Edges: coasting into a bound hands the velocity (max 4000 pt/s) to the bounceBack spring
//   (0.50 s, critically damped): overshoot ~ v / (omega e), never more than 0.15 x viewport, no
//   oscillation. Releasing while rubber-banded springs back with the velocity scaled by the curve
//   slope.
// - Touch on moving content stops it on that frame; lifting without scrolling is a "stop tap":
//   `tapped` is not emitted (rows must not fire), `caught` was. Catching a rubber-banded offset
//   continues along the curve.
// - scrollTo(target, animated): `smooth` spring from the current offset and velocity; more than 10
//   viewports away it first jumps to one viewport from the target.
// - Session.instantAnimations: coasting and springs finish at once.
// - Tests: set `driven: false` and call advance(seconds); touch calls accept explicit timestamps.
class ScrollPhysics : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(qreal position READ position WRITE setPosition NOTIFY positionChanged)
    Q_PROPERTY(qreal minimum READ minimum WRITE setMinimum NOTIFY boundsChanged)
    Q_PROPERTY(qreal maximum READ maximum WRITE setMaximum NOTIFY boundsChanged)
    Q_PROPERTY(qreal viewportSize READ viewportSize WRITE setViewportSize NOTIFY boundsChanged)
    Q_PROPERTY(qreal rate READ rate WRITE setRate NOTIFY parametersChanged)
    Q_PROPERTY(qreal slop READ slop WRITE setSlop NOTIFY parametersChanged)
    Q_PROPERTY(qreal pixelRatio READ pixelRatio WRITE setPixelRatio NOTIFY parametersChanged)
    Q_PROPERTY(bool driven READ driven WRITE setDriven NOTIFY parametersChanged)
    Q_PROPERTY(qreal velocity READ velocity NOTIFY positionChanged)
    // Finger down (before or after the slop).
    Q_PROPERTY(bool touching READ touching NOTIFY stateChanged)
    // The finger crossed the slop and drives the offset.
    Q_PROPERTY(bool dragging READ dragging NOTIFY stateChanged)
    // Coasting or springing.
    Q_PROPERTY(bool moving READ moving NOTIFY stateChanged)
    // Displayed distance past the nearest bound (0 in bounds; negative above the minimum).
    Q_PROPERTY(qreal overshoot READ overshoot NOTIFY positionChanged)

public:
    explicit ScrollPhysics(QObject *parent = nullptr);
    ~ScrollPhysics() override;

    qreal position() const { return m_pos; }
    void setPosition(qreal p);  // programmatic: stops any motion
    qreal minimum() const { return m_min; }
    void setMinimum(qreal v);
    qreal maximum() const { return qMax(m_min, m_max); }
    void setMaximum(qreal v);
    qreal viewportSize() const { return m_viewport; }
    void setViewportSize(qreal v);
    qreal rate() const { return m_rate; }
    void setRate(qreal r);
    qreal slop() const { return m_slop; }
    void setSlop(qreal s);
    qreal pixelRatio() const { return m_pixelRatio; }
    void setPixelRatio(qreal r);
    bool driven() const { return m_driven; }
    void setDriven(bool on);
    qreal velocity() const { return m_velocity; }
    bool touching() const { return m_state == Tracking || m_state == Dragging; }
    bool dragging() const { return m_state == Dragging; }
    bool moving() const { return m_state == Coasting || m_state == Springing; }
    qreal overshoot() const;

    // Finger along the scroll axis (pt; larger = further down/right). timeMs < 0: own clock.
    Q_INVOKABLE void touchDown(qreal finger, double timeMs = -1);
    Q_INVOKABLE void touchMove(qreal finger, double timeMs = -1);
    // Returns true for a tap that may activate what is under the finger (no scroll, content was still).
    Q_INVOKABLE bool touchUp(double timeMs = -1);
    // Finger left without a release (cancelled): like a release with velocity 0.
    Q_INVOKABLE void touchCancel();
    // Hand a content velocity (pt/s, positive = offset grows) to the physics, as at a release.
    Q_INVOKABLE void release(qreal velocity);
    Q_INVOKABLE void scrollTo(qreal target, bool animated = true);
    Q_INVOKABLE void stop();
    // Step the simulation by `seconds` (tests, or a custom clock).
    Q_INVOKABLE void advance(qreal seconds);

    // Rubber band (2.6) and its inverse, for any caller.
    Q_INVOKABLE static qreal rubberBand(qreal x, qreal dimension, qreal c = 0.55);
    Q_INVOKABLE static qreal rubberBandInverse(qreal shown, qreal dimension, qreal c = 0.55);
    // Where a release at `velocity` comes to rest (2.5), unclamped.
    Q_INVOKABLE qreal project(qreal velocity) const;

Q_SIGNALS:
    void positionChanged();
    void boundsChanged();
    void parametersChanged();
    void stateChanged();
    void dragStarted();
    void released(qreal velocity);
    // A touch landed on moving content and stopped it.
    void caught();
    // A tap on still content (no scroll): rows may activate.
    void tapped();
    // Motion ended at rest (coast stop or spring settle).
    void settled();

private:
    friend class TesseraPrivate::ScrollTicker;
    enum State { Idle, Tracking, Dragging, Coasting, Springing };
    void setState(State s);
    void setPos(qreal p, qreal v);
    qreal display(qreal raw) const;
    qreal rawFor(qreal shown) const;
    void startCoast(qreal v);
    void startSpring(qreal target, qreal v, qreal response);
    void finish();
    void ensureTicking();
    qreal snapped(qreal p) const;

    State m_state = Idle;
    qreal m_pos = 0;
    qreal m_velocity = 0;
    qreal m_min = 0;
    qreal m_max = 0;
    qreal m_viewport = 807;
    qreal m_rate = 0.998;
    qreal m_slop = 10;
    qreal m_pixelRatio = 1;
    bool m_driven = true;

    // touch
    qreal m_downFinger = 0;
    qreal m_fingerStart = 0;
    qreal m_rawStart = 0;
    bool m_caught = false;
    qreal m_catchVelocity = 0;
    VelocityTracker m_tracker;

    // coast
    qreal m_coastFrom = 0;
    qreal m_coastV0 = 0;
    qreal m_coastMs = 0;
    // spring (critically damped, exact solution from (x0, v0) relative to target)
    qreal m_springTarget = 0;
    qreal m_springX0 = 0;
    qreal m_springV0 = 0;
    qreal m_springT = 0;
    qreal m_omega = 0;
    bool m_clampOvershoot = false;

    TesseraPrivate::ScrollTicker *m_ticker;
};
