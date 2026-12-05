// SPDX-License-Identifier: GPL-3.0-or-later
#include "sheetgesture.h"

#include <QPointF>
#include <QtMath>
#include <cmath>

namespace {
qreal clamp01(qreal v) { return qBound<qreal>(0, v, 1); }
qreal mix(qreal a, qreal b, qreal t) { return a + (b - a) * t; }
// Motion.rubberBand: diminishing returns past the limit.
qreal rubberBand(qreal offset, qreal dimension, qreal c)
{
    const qreal x = std::abs(offset);
    return (offset < 0 ? -1 : 1) * (1.0 - 1.0 / (x * c / dimension + 1.0)) * dimension;
}
int signOf(qreal v) { return v > 0 ? 1 : v < 0 ? -1 : 0; }

// The scale curve: 1 -> shrinkScale over shrinkDistance (ease out), then to farScale over farDistance.
constexpr qreal kShrinkDistance = 320;
constexpr qreal kShrinkScale = 0.62;
constexpr qreal kFarDistance = 300;
constexpr qreal kFarScale = 0.35;
// Corners reach cornerRadius after this much travel up / sideways.
constexpr qreal kRadiusUp = 110;
constexpr qreal kRadiusSide = 12;
// switcherProgress reaches 1 after this much travel up.
constexpr qreal kProgressDistance = 160;
// Pause detector: speed window, sample history.
constexpr double kSpeedWindowMs = 50;
constexpr double kHistoryMs = 250;
// The lift guard also needs the last touch report this recent (the probe may run late under load).
constexpr double kLiftGuardSampleSlackMs = 50;
// A release this far below the pause point is not the guarded flick.
constexpr qreal kLiftGuardSlack = 10;
// Armed pose: the card hovers around its slot; down by kPausedBackRange it is back at app size.
constexpr qreal kPausedBackRange = 140;
constexpr qreal kPausedRubber = 260;
} // namespace

SheetGesture::SheetGesture(QObject *parent)
    : QObject(parent)
{
    connect(this, &SheetGesture::configChanged, this, &SheetGesture::setProbing);
}

qreal SheetGesture::project(qreal x, qreal v) const
{
    return x + (v / 1000.0) * m_projectionRate / (1 - m_projectionRate);
}

qreal SheetGesture::scaleAt(qreal dd) const
{
    if (dd <= kShrinkDistance) {
        const qreal t = clamp01(dd / kShrinkDistance);
        return 1 - (1 - kShrinkScale) * (1 - (1 - t) * (1 - t));
    }
    return kShrinkScale - (kShrinkScale - kFarScale) * clamp01((dd - kShrinkDistance) / kFarDistance);
}

qreal SheetGesture::trackedTravel(qreal dd) const
{
    return dd <= kShrinkDistance ? dd : kShrinkDistance + m_lateTrack * (dd - kShrinkDistance);
}

SheetGesture::Pose SheetGesture::poseAt(qreal dd, qreal ll) const
{
    // The grabbed point (m_ax, m_ay from the centre at the origin pose) stays at the finger: the
    // card shrinks around it.
    const qreal k = scaleAt(dd);
    Pose p;
    p.cx = m_origin.cx + m_ax + ll - m_ax * k;
    p.cy = m_origin.cy + m_ay - trackedTravel(dd) - m_ay * k;
    p.s = m_origin.s * k;
    p.r = mix(m_origin.r, m_cornerRadius, clamp01(qMax(dd / kRadiusUp, std::abs(ll) / kRadiusSide)));
    return p;
}

qreal SheetGesture::veilAt(qreal d, qreal off) const
{
    const qreal up = 0.55 * clamp01((d - 20) / 180) * (1 - clamp01((d - 330) / 200));
    // Sideways: the apps slide over the veiled background (quick switch); on the home screen the
    // newest app comes in over half a veil.
    const qreal side = m_homeScreen ? 0.5 * clamp01(std::abs(off) / m_switchStep)
                                    : clamp01(std::abs(off) / 60) * (1 - clamp01((d - 50) / 150));
    return qMax(up, side);
}

SheetGesture::Pose SheetGesture::pausedPose(qreal &veil) const
{
    const qreal up = m_d - m_pauseD;
    const qreal k = clamp01(-up / kPausedBackRange);
    Pose p;
    p.cx = m_slot.cx + (m_l - m_pauseL) * 0.95;
    p.cy = m_slot.cy - (up > 0 ? rubberBand(up, kPausedRubber, 0.55) : up * 0.9);
    p.s = m_slot.s * (1 + 0.4 * k);
    p.r = m_slot.r * (1 - 0.5 * k);
    veil = 1 - k;
    return p;
}

void SheetGesture::begin(qreal fingerX, qreal fingerY, qreal cardCx, qreal cardCy, qreal cardScale,
                         qreal cardRadius, qreal halfWidth, qreal halfHeight, qreal lateralBase)
{
    const bool wasArmed = m_armed;
    m_active = true;
    m_startX = fingerX;
    m_startY = fingerY;
    m_lateralBase = lateralBase;
    m_d = m_l = m_v = 0;
    m_d0 = m_l0 = 0;
    m_direction = signOf(lateralBase);
    m_samples.clear();
    m_lastFastT = m_slowSinceT = 0;
    m_armed = false;
    m_armT = m_armSampleT = -1e9;
    m_armSpeed = m_pauseD = m_pauseL = 0;
    m_action = NoAction;
    m_actionDirection = 0;
    m_vel = Pose { 0, 0, 0, 0 };
    m_maxAnchorError = 0;
    m_origin = Pose { cardCx, cardCy, cardScale, cardRadius };
    const qreal hw = halfWidth * cardScale, hh = halfHeight * cardScale;
    m_ax = qBound(-hw, fingerX - cardCx, hw);
    m_ay = qBound(-hh, fingerY - cardCy, hh);
    m_anchored = std::abs(fingerX - cardCx) <= hw && std::abs(fingerY - cardCy) <= hh;
    Q_EMIT activeChanged();
    if (wasArmed)
        Q_EMIT armedChanged();
    update();
    setProbing();
}

void SheetGesture::rebase(qreal cardCx, qreal cardCy, qreal cardScale, qreal cardRadius)
{
    if (!m_active)
        return;
    const qreal fx = m_startX + m_l, fy = m_startY - m_d;
    m_d0 = m_d;
    m_l0 = m_l;
    m_origin = Pose { cardCx, cardCy, cardScale, cardRadius };
    // The card may have flown from its slot back toward the finger: hold it where it is, at the
    // point the finger is over now (not clamped into the card: the finger may be off it, and the
    // card then keeps that offset instead of jumping under the finger).
    m_ax = fx - cardCx;
    m_ay = fy - cardCy;
    update();
}

void SheetGesture::setSlot(qreal cx, qreal cy, qreal scale, qreal radius)
{
    m_slot = Pose { cx, cy, scale, radius };
    if (m_armed)
        update();
}

void SheetGesture::move(qreal distance, qreal lateral, double timeMs, qreal velocity)
{
    if (!m_active)
        return;
    m_d = distance;
    m_l = lateral;
    m_v = velocity;
    while (!m_samples.isEmpty() && timeMs - m_samples.first().t >= kHistoryMs)
        m_samples.removeFirst();
    m_samples.append({ timeMs, distance, lateral });
    if (m_armed && distance > m_pauseD + m_pauseReleaseDistance) {
        // Pushed on up past the pause: the switcher lets go, the card follows the finger again.
        m_armed = false;
        m_slowSinceT = 0;
        m_lastFastT = 0;
        Q_EMIT armedChanged();
        Q_EMIT pauseDisarmed();  // the caller rebase()s from where the card is drawn
    }
    update();
    setProbing();
}

void SheetGesture::update()
{
    const qreal off = m_lateralBase + m_l;
    if (off != 0)
        m_direction = signOf(off);
    m_fingerX = m_startX + m_l;
    m_fingerY = m_startY - m_d;
    if (m_armed) {
        m_pose = pausedPose(m_veil);
        m_cards = m_veil;
        m_progress = m_veil;
    } else {
        m_pose = poseAt(m_d - m_d0, m_l - m_l0);
        m_veil = veilAt(qMax<qreal>(0, m_d), off);
        m_cards = 0;
        m_progress = clamp01(m_d / kProgressDistance);
    }
    // The grabbed point of the card, in scene points: it scales with the card around its centre.
    const qreal k = m_origin.s > 0 ? m_pose.s / m_origin.s : 1;
    m_anchorX = m_pose.cx + m_ax * k;
    m_anchorY = m_pose.cy + m_ay * k;
    m_anchorError = std::hypot(m_anchorX - m_fingerX, m_anchorY - m_fingerY);
    if (m_anchored && !m_armed)
        m_maxAnchorError = qMax(m_maxAnchorError, m_anchorError);
    Q_EMIT poseChanged();
}

QPointF SheetGesture::fingerVelocity(double nowMs) const
{
    const int n = int(m_samples.size());
    if (n == 0)
        return {};
    const Sample &last = m_samples.last();
    Sample ref = m_samples.first();
    for (int i = n - 1; i >= 0; --i) {
        if (nowMs - m_samples[i].t >= kSpeedWindowMs) {
            ref = m_samples[i];
            break;
        }
    }
    const double dt = qMax(0.016, (nowMs - ref.t) / 1000.0);
    return { (last.l - ref.l) / dt, (last.d - ref.d) / dt };
}

void SheetGesture::tick(double nowMs)
{
    if (!m_active || m_armed || !m_pauseEnabled || m_samples.isEmpty())
        return;
    const QPointF fv = fingerVelocity(nowMs);
    const qreal v = std::hypot(fv.x(), fv.y());
    if (v >= m_pauseFastSpeed)
        m_lastFastT = nowMs;
    if (m_samples.last().d < m_pauseMinDistance || v >= m_pauseStillSpeed) {
        m_slowSinceT = 0;
        return;
    }
    if (m_slowSinceT == 0)
        m_slowSinceT = nowMs;
    if ((m_lastFastT > 0 && nowMs - m_lastFastT <= m_pauseHardStopMs) || nowMs - m_slowSinceT >= m_pauseGentleMs)
        arm(nowMs);
}

void SheetGesture::arm(double nowMs)
{
    m_armed = true;
    m_armT = nowMs;
    m_armSampleT = m_samples.isEmpty() ? nowMs : m_samples.last().t;
    m_armSpeed = qMax<qreal>(0, m_v);   // the swipe before the stop
    m_pauseD = m_d;
    m_pauseL = m_l;
    // Until the caller gives the slot, hover where the card is.
    m_slot = m_pose;
    Q_EMIT armedChanged();
    Q_EMIT pauseArmed();
    update();
    setProbing();
}

SheetGesture::Action SheetGesture::decide(qreal v, qreal vl, double nowMs, int *dir)
{
    const qreal d = m_d;
    *dir = 0;
    if (m_armed) {
        if (m_homeScreen)
            return Switcher;   // the switcher is open already
        // Lift guard: the touch reports stopped just before the lift, the finger did not. Both
        // clocks: a probe that ran late under load does not widen it.
        if (nowMs - m_armT <= m_liftGuardMs && nowMs - m_armSampleT <= m_liftGuardMs + kLiftGuardSampleSlackMs
            && m_armSpeed >= m_liftGuardSpeed && d >= m_pauseD - kLiftGuardSlack)
            return Home;
        // A hard stop arms within ~50 ms, before the edge velocity decays: the finger's own recent speed.
        const qreal fv = fingerVelocity(nowMs).y();
        if (d < m_pauseD - m_armedBackDistance || fv < m_backVelocity)
            return Back;
        if (fv > m_armedHomeVelocity)
            return Home;
        return Switcher;
    }

    // 1. Sideways to a neighbour: the release direction decides (a flick), or the position (slow).
    const qreal off = m_lateralBase + m_l;
    const int side = signOf(off);
    const bool flick = std::hypot(v, vl) >= m_quickMinVelocity;
    const bool sideways = flick ? std::abs(vl) >= m_sideCone * std::abs(v)
                                : std::abs(m_l) >= m_sideCone * qMax<qreal>(0, d);
    const bool neighbour = side > 0 ? m_canSwitchRight : side < 0 ? m_canSwitchLeft : false;
    const qreal proj = project(off, vl);
    const bool commits = neighbour && signOf(proj) == side
                         && std::abs(proj) > m_quickCommitFraction * m_switchStep
                         && (std::abs(off) > m_quickMinOffset || std::abs(vl) > m_quickMinVelocity);
    const bool low = d < m_quickMaxUp;
    if (sideways && commits && (low || std::abs(vl) >= m_quickMinVelocity)) {
        *dir = side;
        return Switch;
    }
    // 2. Moving down: back into the app.
    if (v <= m_backVelocity)
        return Back;
    // 3. Up: projected past the home threshold, or a light graze.
    const bool up = v >= m_homeMinVelocity
                    && project(d, v) >= (m_homeScreen ? m_homeAgainProjection : m_homeMinProjection)
                    && (m_homeScreen || d >= m_homeMinDistance);
    const bool graze = d >= m_grazeMinDistance && v >= m_grazeMinVelocity && std::abs(m_l) <= m_sideCone * d;
    if (up || graze)
        return Home;
    // 4. A still finger well up: the switcher.
    if (!m_homeScreen && std::abs(v) < m_switcherMaxSpeed && d >= m_switcherMinDistance)
        return Switcher;
    return Back;
}

int SheetGesture::release(qreal velocity, qreal lateralVelocity, double nowMs)
{
    if (!m_active)
        return NoAction;
    // A touch stack that reports NaN / inf (a zero time step) must not reach the springs.
    if (!std::isfinite(velocity))
        velocity = 0;
    if (!std::isfinite(lateralVelocity))
        lateralVelocity = 0;
    int dir = 0;
    m_action = decide(velocity, lateralVelocity, nowMs, &dir);
    m_actionDirection = dir;
    // Spring velocities: the pose's derivatives times the release velocity, both axes. Armed, the
    // card flies from the springs that track the slot (the caller uses their own velocity).
    m_vel = Pose { 0, 0, 0, 0 };
    if (!m_armed) {
        const qreal dd = m_d - m_d0, ll = m_l - m_l0;
        const qreal e = 1;
        const Pose p0 = poseAt(dd, ll), pd = poseAt(dd + e, ll), pl = poseAt(dd, ll + e);
        m_vel.cx = (pd.cx - p0.cx) / e * velocity + (pl.cx - p0.cx) / e * lateralVelocity;
        m_vel.cy = (pd.cy - p0.cy) / e * velocity + (pl.cy - p0.cy) / e * lateralVelocity;
        m_vel.s = (pd.s - p0.s) / e * velocity + (pl.s - p0.s) / e * lateralVelocity;
        m_vel.r = (pd.r - p0.r) / e * velocity + (pl.r - p0.r) / e * lateralVelocity;
    }
    const Action a = m_action;
    end();
    Q_EMIT released(a);
    return a;
}

void SheetGesture::end()
{
    const bool wasActive = m_active, wasArmed = m_armed;
    m_active = false;
    m_armed = false;
    m_samples.clear();
    if (wasArmed)
        Q_EMIT armedChanged();
    if (wasActive)
        Q_EMIT activeChanged();
    setProbing();
}

void SheetGesture::setProbing()
{
    const bool p = probing();
    if (p != m_probing) {
        m_probing = p;
        Q_EMIT probingChanged();
    }
}
