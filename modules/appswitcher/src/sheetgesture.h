// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QPointF>
#include <QVector>
#include <QtQml/qqmlregistration.h>

// SheetGesture: the bottom-edge gesture as a sheet of paper pushed with a fingertip
// (docs/specs/gestures-home-bar.md section 7). AppSwitcher feeds it the EdgeSwipeArea samples and
// draws the card where it says.
//
//   SheetGesture { id: sheet; onPauseArmed: ...; onPauseDisarmed: ... }
//   onStarted:  sheet.begin(start.x, start.y, card cx, cy, scale, radius, half width, half height, 0)
//   onMoved:    sheet.move(distance, lateral, sampleTime, velocity); card = (sheet.cx, sheet.cy, ...)
//   Timer:      sheet.tick(now)                      // the pause detector, every frame while `probing`
//   onReleased: switch (sheet.release(velocity, lateralVelocity, now)) { ... }
//
// Follow: from the first sample the card pose is a function of the finger's travel only (no
// direction lock, no early classification): it shrinks with height (1 -> 0.62 over 320 pt, then to
// 0.35 over 300 pt more) and the point of the card the finger grabbed stays under the finger in x
// and y (lateTrack 1: 1:1 all the way up). Corners round with height (110 pt) or sideways travel
// (12 pt). Travel counts from the press, so the claim (6 pt) does not make the card jump.
//
// Pause: after pauseMinDistance up, a hard stop (>= pauseFastSpeed, then < pauseStillSpeed within
// pauseHardStopMs) or a gentle one (< pauseStillSpeed for pauseGentleMs) arms the switcher
// (pauseArmed); moving pauseReleaseDistance further up disarms it (pauseDisarmed; the caller
// re-anchors the card with rebase()). While armed the pose hovers around the switcher slot
// (setSlot) and grows back toward the app as the finger comes down.
//
// Release decides once, from the position and the 2D release velocity:
//   1. Switch: a neighbour exists on the side the card went (offset = lateralBase + lateral), the
//      projected offset passes quickCommitFraction of a card step after quickMinOffset or a
//      quickMinVelocity flick, and the stroke ends mostly sideways (|vl| >= sideCone x |v|; a slow
//      release: |l| >= sideCone x d): low (d < quickMaxUp) at any speed, higher only as a fling
//      (|vl| >= quickMinVelocity), e.g. up then sideways (arc).
//   2. Back: moving down at backVelocity or faster.
//   3. Home: moving up >= homeMinVelocity, projected >= homeMinProjection (home screen:
//      homeAgainProjection) after >= homeMinDistance; or a graze (>= grazeMinDistance at
//      >= grazeMinVelocity, inside the side cone).
//   4. Switcher: a still finger (|v| < switcherMaxSpeed) from switcherMinDistance up.
//   5. Back otherwise.
// Armed: a release within liftGuardMs of arming after a liftGuardSpeed swipe is the flick it was
// (Home); dragged armedBackDistance below the pause point or moving down: Back; a flick faster than
// armedHomeVelocity: Home; else Switcher. The home screen keeps an armed switcher.
// Spring velocities (velocityCx/Cy/Scale/Radius) are the pose's derivatives times the release
// velocity in both axes.
class SheetGesture : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    // ---- tokens (pt, pt/s, ms): docs/specs/gestures-home-bar.md 7.4; tune these on the phone
    Q_PROPERTY(qreal homeMinVelocity MEMBER m_homeMinVelocity NOTIFY tuneChanged)
    Q_PROPERTY(qreal homeMinProjection MEMBER m_homeMinProjection NOTIFY tuneChanged)
    Q_PROPERTY(qreal homeMinDistance MEMBER m_homeMinDistance NOTIFY tuneChanged)
    Q_PROPERTY(qreal homeAgainProjection MEMBER m_homeAgainProjection NOTIFY tuneChanged)
    Q_PROPERTY(qreal grazeMinVelocity MEMBER m_grazeMinVelocity NOTIFY tuneChanged)
    Q_PROPERTY(qreal grazeMinDistance MEMBER m_grazeMinDistance NOTIFY tuneChanged)
    Q_PROPERTY(qreal backVelocity MEMBER m_backVelocity NOTIFY tuneChanged)
    Q_PROPERTY(qreal switcherMaxSpeed MEMBER m_switcherMaxSpeed NOTIFY tuneChanged)
    Q_PROPERTY(qreal switcherMinDistance MEMBER m_switcherMinDistance NOTIFY tuneChanged)
    Q_PROPERTY(qreal sideCone MEMBER m_sideCone NOTIFY tuneChanged)
    Q_PROPERTY(qreal quickMaxUp MEMBER m_quickMaxUp NOTIFY tuneChanged)
    Q_PROPERTY(qreal quickCommitFraction MEMBER m_quickCommitFraction NOTIFY tuneChanged)
    Q_PROPERTY(qreal quickMinOffset MEMBER m_quickMinOffset NOTIFY tuneChanged)
    Q_PROPERTY(qreal quickMinVelocity MEMBER m_quickMinVelocity NOTIFY tuneChanged)
    Q_PROPERTY(qreal projectionRate MEMBER m_projectionRate NOTIFY tuneChanged)
    Q_PROPERTY(qreal pauseMinDistance MEMBER m_pauseMinDistance NOTIFY tuneChanged)
    Q_PROPERTY(qreal pauseFastSpeed MEMBER m_pauseFastSpeed NOTIFY tuneChanged)
    Q_PROPERTY(qreal pauseStillSpeed MEMBER m_pauseStillSpeed NOTIFY tuneChanged)
    Q_PROPERTY(qreal pauseHardStopMs MEMBER m_pauseHardStopMs NOTIFY tuneChanged)
    Q_PROPERTY(qreal pauseGentleMs MEMBER m_pauseGentleMs NOTIFY tuneChanged)
    Q_PROPERTY(qreal pauseReleaseDistance MEMBER m_pauseReleaseDistance NOTIFY tuneChanged)
    Q_PROPERTY(qreal liftGuardMs MEMBER m_liftGuardMs NOTIFY tuneChanged)
    Q_PROPERTY(qreal liftGuardSpeed MEMBER m_liftGuardSpeed NOTIFY tuneChanged)
    Q_PROPERTY(qreal armedHomeVelocity MEMBER m_armedHomeVelocity NOTIFY tuneChanged)
    Q_PROPERTY(qreal armedBackDistance MEMBER m_armedBackDistance NOTIFY tuneChanged)
    Q_PROPERTY(qreal lateTrack MEMBER m_lateTrack NOTIFY tuneChanged)

    // ---- configuration (set before begin())
    // One card step sideways (screen width + gap): the quick-switch commit distance is a fraction of it.
    Q_PROPERTY(qreal switchStep MEMBER m_switchStep NOTIFY configChanged)
    // Corner radius the card rounds to while it is dragged.
    Q_PROPERTY(qreal cornerRadius MEMBER m_cornerRadius NOTIFY configChanged)
    // A neighbour app exists for a finger moving right (the previous app) / left (the next one).
    Q_PROPERTY(bool canSwitchRight MEMBER m_canSwitchRight NOTIFY configChanged)
    Q_PROPERTY(bool canSwitchLeft MEMBER m_canSwitchLeft NOTIFY configChanged)
    Q_PROPERTY(bool pauseEnabled MEMBER m_pauseEnabled NOTIFY configChanged)
    // The gesture runs on the home screen: no app card under the finger; "home again" projection.
    Q_PROPERTY(bool homeScreen MEMBER m_homeScreen NOTIFY configChanged)

    // ---- state
    Q_PROPERTY(bool active READ active NOTIFY activeChanged)
    Q_PROPERTY(qreal cx READ cx NOTIFY poseChanged)
    Q_PROPERTY(qreal cy READ cy NOTIFY poseChanged)
    Q_PROPERTY(qreal scale READ scale NOTIFY poseChanged)
    Q_PROPERTY(qreal radius READ radius NOTIFY poseChanged)
    Q_PROPERTY(qreal veil READ veil NOTIFY poseChanged)
    Q_PROPERTY(qreal cardsReveal READ cardsReveal NOTIFY poseChanged)
    Q_PROPERTY(qreal progress READ progress NOTIFY poseChanged)
    Q_PROPERTY(qreal distance READ distance NOTIFY poseChanged)
    Q_PROPERTY(qreal lateral READ lateral NOTIFY poseChanged)
    Q_PROPERTY(qreal offset READ offset NOTIFY poseChanged)
    Q_PROPERTY(int direction READ direction NOTIFY poseChanged)
    // Where the finger is and where the grabbed point of the card is (scene points), their distance,
    // and the largest one since begin() (only while the finger is on the card and not armed).
    Q_PROPERTY(qreal fingerX READ fingerX NOTIFY poseChanged)
    Q_PROPERTY(qreal fingerY READ fingerY NOTIFY poseChanged)
    Q_PROPERTY(qreal anchorX READ anchorX NOTIFY poseChanged)
    Q_PROPERTY(qreal anchorY READ anchorY NOTIFY poseChanged)
    Q_PROPERTY(bool anchored READ anchored NOTIFY poseChanged)
    Q_PROPERTY(qreal anchorError READ anchorError NOTIFY poseChanged)
    Q_PROPERTY(qreal maxAnchorError READ maxAnchorError NOTIFY poseChanged)
    Q_PROPERTY(bool armed READ armed NOTIFY armedChanged)
    Q_PROPERTY(qreal armedDistance READ armedDistance NOTIFY armedChanged)
    Q_PROPERTY(bool probing READ probing NOTIFY probingChanged)
    Q_PROPERTY(Action action READ action NOTIFY released)
    Q_PROPERTY(int actionDirection READ actionDirection NOTIFY released)
    Q_PROPERTY(qreal velocityCx READ velocityCx NOTIFY released)
    Q_PROPERTY(qreal velocityCy READ velocityCy NOTIFY released)
    Q_PROPERTY(qreal velocityScale READ velocityScale NOTIFY released)
    Q_PROPERTY(qreal velocityRadius READ velocityRadius NOTIFY released)

public:
    enum Action { NoAction, Back, Home, Switcher, Switch };
    Q_ENUM(Action)

    explicit SheetGesture(QObject *parent = nullptr);

    bool active() const { return m_active; }
    qreal cx() const { return m_pose.cx; }
    qreal cy() const { return m_pose.cy; }
    qreal scale() const { return m_pose.s; }
    qreal radius() const { return m_pose.r; }
    qreal veil() const { return m_veil; }
    qreal cardsReveal() const { return m_cards; }
    qreal progress() const { return m_progress; }
    qreal distance() const { return m_d; }
    qreal lateral() const { return m_l; }
    qreal offset() const { return m_lateralBase + m_l; }
    int direction() const { return m_direction; }
    qreal fingerX() const { return m_fingerX; }
    qreal fingerY() const { return m_fingerY; }
    qreal anchorX() const { return m_anchorX; }
    qreal anchorY() const { return m_anchorY; }
    bool anchored() const { return m_anchored; }
    qreal anchorError() const { return m_anchorError; }
    qreal maxAnchorError() const { return m_maxAnchorError; }
    bool armed() const { return m_armed; }
    qreal armedDistance() const { return m_pauseD; }
    bool probing() const { return m_active && !m_armed && m_pauseEnabled && !m_samples.isEmpty(); }
    Action action() const { return m_action; }
    int actionDirection() const { return m_actionDirection; }
    qreal velocityCx() const { return m_vel.cx; }
    qreal velocityCy() const { return m_vel.cy; }
    qreal velocityScale() const { return m_vel.s; }
    qreal velocityRadius() const { return m_vel.r; }

    // Start: the finger's press point and the card pose under it (centre, scale, radius; half the
    // card's unscaled size). lateralBase: how far the card already is sideways from its rest (a
    // grabbed quick switch that was settling), counted into the sideways offset.
    Q_INVOKABLE void begin(qreal fingerX, qreal fingerY, qreal cardCx, qreal cardCy, qreal cardScale,
                           qreal cardRadius, qreal halfWidth, qreal halfHeight, qreal lateralBase = 0);
    // A sample: travel from the press (up, right; pt), its event time (ms) and the current upward
    // velocity (pt/s, the speed before a stop for the lift guard).
    Q_INVOKABLE void move(qreal distance, qreal lateral, double timeMs, qreal velocity = 0);
    // The pause detector; call every frame while `probing` with the same clock as move().
    Q_INVOKABLE void tick(double nowMs);
    // The switcher slot of the card while armed.
    Q_INVOKABLE void setSlot(qreal cx, qreal cy, qreal scale, qreal radius);
    // Re-anchor at the current finger with the card where it is drawn now (after pauseDisarmed).
    Q_INVOKABLE void rebase(qreal cardCx, qreal cardCy, qreal cardScale, qreal cardRadius);
    // The finger lifted: decide (see the class comment). Returns the Action.
    Q_INVOKABLE int release(qreal velocity, qreal lateralVelocity, double nowMs);
    // Cancelled or done: forget the gesture.
    Q_INVOKABLE void end();

    // Finger velocity (x sideways, y up; pt/s) from the samples of the last 50 ms, the newest held
    // until `nowMs` (a resting finger reads 0). For the pause detector and the armed release.
    Q_INVOKABLE QPointF fingerVelocity(double nowMs) const;

Q_SIGNALS:
    void tuneChanged();
    void configChanged();
    void activeChanged();
    void poseChanged();
    void armedChanged();
    void probingChanged();
    void pauseArmed();
    void pauseDisarmed();
    void released(int action);

private:
    struct Pose {
        qreal cx = 0, cy = 0, s = 1, r = 0;
    };
    struct Sample {
        double t;
        qreal d, l;
    };
    Pose poseAt(qreal dd, qreal ll) const;
    Pose pausedPose(qreal &veil) const;
    qreal scaleAt(qreal dd) const;
    qreal trackedTravel(qreal dd) const;
    qreal veilAt(qreal d, qreal off) const;
    qreal project(qreal x, qreal v) const;
    void update();
    void arm(double nowMs);
    Action decide(qreal v, qreal vl, double nowMs, int *dir);
    void setProbing();

    // tokens
    qreal m_homeMinVelocity = 100;
    qreal m_homeMinProjection = 120;
    qreal m_homeMinDistance = 24;
    qreal m_homeAgainProjection = 80;
    qreal m_grazeMinVelocity = 250;
    qreal m_grazeMinDistance = 8;
    qreal m_backVelocity = -250;
    qreal m_switcherMaxSpeed = 100;
    qreal m_switcherMinDistance = 110;
    qreal m_sideCone = 2.0;
    qreal m_quickMaxUp = 50;
    qreal m_quickCommitFraction = 0.4;
    qreal m_quickMinOffset = 16;
    qreal m_quickMinVelocity = 300;
    qreal m_projectionRate = 0.998;
    qreal m_pauseMinDistance = 70;
    qreal m_pauseFastSpeed = 400;
    qreal m_pauseStillSpeed = 60;
    qreal m_pauseHardStopMs = 60;
    qreal m_pauseGentleMs = 100;
    qreal m_pauseReleaseDistance = 90;
    qreal m_liftGuardMs = 80;
    qreal m_liftGuardSpeed = 600;
    qreal m_armedHomeVelocity = 900;
    qreal m_armedBackDistance = 60;
    qreal m_lateTrack = 1.0;

    // configuration
    qreal m_switchStep = 413;
    qreal m_cornerRadius = 32;
    bool m_canSwitchRight = false;
    bool m_canSwitchLeft = false;
    bool m_pauseEnabled = true;
    bool m_homeScreen = false;

    // gesture
    bool m_active = false;
    bool m_probing = false;
    qreal m_startX = 0, m_startY = 0;      // finger at the press
    Pose m_origin;                          // card pose at begin() / rebase()
    qreal m_ax = 0, m_ay = 0;               // grabbed point - card centre at the origin pose (clamped into the card)
    bool m_anchored = false;                // the press was on the card (not clamped)
    qreal m_d0 = 0, m_l0 = 0;               // travel at begin() / rebase()
    qreal m_lateralBase = 0;
    qreal m_d = 0, m_l = 0, m_v = 0;
    int m_direction = 0;
    Pose m_pose;
    qreal m_veil = 0, m_cards = 0, m_progress = 0;
    qreal m_fingerX = 0, m_fingerY = 0, m_anchorX = 0, m_anchorY = 0;
    qreal m_anchorError = 0, m_maxAnchorError = 0;

    // pause
    QVector<Sample> m_samples;
    double m_lastFastT = 0, m_slowSinceT = 0;
    bool m_armed = false;
    double m_armT = -1e9, m_armSampleT = -1e9;
    qreal m_armSpeed = 0, m_pauseD = 0, m_pauseL = 0;
    Pose m_slot;

    // release
    Action m_action = NoAction;
    int m_actionDirection = 0;
    Pose m_vel;
};
