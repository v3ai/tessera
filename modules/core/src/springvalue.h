// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QAbstractAnimation>
#include <QElapsedTimer>
#include <QObject>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

#include "velocitytracker.h"

class SpringValue;

namespace TesseraPrivate {
// Ticks in lock-step with Qt Quick's animation driver (vsync-synced).
class SpringTicker : public QAbstractAnimation
{
public:
    explicit SpringTicker(SpringValue *owner);
    int duration() const override { return -1; }

protected:
    void updateCurrentTime(int currentTime) override;

private:
    SpringValue *m_owner; // null once the spring is gone (see ~SpringValue)
    int m_last = 0;
    friend class ::SpringValue;
};
} // namespace TesseraPrivate

// Interruptible, velocity-preserving damped spring, parameterised the way
// designers think about it: `response` (seconds per oscillation period of the
// undamped spring) and `dampingFraction` (1 = critically damped, <1 bounces).
//
// Typical gesture hand-off:
//     SpringValue { id: pos; preset: Motion.snappy }
//     DragHandler { onTranslationChanged: pos.snapTo(start + translation.y)   // follows finger
//                   onActiveChanged: if (!active) pos.animateTo(open ? 0 : h) } // fling, keeps velocity
//     panel.y: pos.value
// Touching again mid-flight just calls snapTo() again: the spring stops where it is.
//
// Accessibility and tests (motion spec 7.1):
//   * ShellState.reduceMotion: dampingFraction is clamped to >= 1 (no overshoot), response unchanged.
//   * Session.instantAnimations: animateTo()/setTarget() jump to the target at once.
// Finger velocity (snapTo samples) follows the shared tracking rules (VelocityTracker): 100 ms
// window, 0 when the finger rested 80 ms before animateTo(), capped at 8000 units/s.
class SpringValue : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(qreal value READ value WRITE snapTo NOTIFY valueChanged)
    Q_PROPERTY(qreal target READ target WRITE setTarget NOTIFY targetChanged)
    Q_PROPERTY(qreal velocity READ velocity WRITE setVelocity NOTIFY velocityChanged)
    Q_PROPERTY(qreal response READ response WRITE setResponse NOTIFY responseChanged)
    Q_PROPERTY(qreal dampingFraction READ dampingFraction WRITE setDampingFraction NOTIFY dampingFractionChanged)
    Q_PROPERTY(QVariant preset READ preset WRITE setPreset NOTIFY presetChanged)
    Q_PROPERTY(qreal epsilon READ epsilon WRITE setEpsilon NOTIFY epsilonChanged)
    Q_PROPERTY(bool running READ running NOTIFY runningChanged)
    // The damping actually integrated (dampingFraction, clamped to >= 1 under reduce motion).
    Q_PROPERTY(qreal effectiveDampingFraction READ effectiveDampingFraction NOTIFY effectiveDampingFractionChanged)

public:
    explicit SpringValue(QObject *parent = nullptr);
    ~SpringValue() override;

    qreal value() const { return m_value; }
    qreal target() const { return m_target; }
    qreal velocity() const { return m_velocity; }
    qreal response() const { return m_response; }
    qreal dampingFraction() const { return m_damping; }
    QVariant preset() const { return m_preset; }
    qreal epsilon() const { return m_epsilon; }
    bool running() const;
    qreal effectiveDampingFraction() const;

    void setTarget(qreal target);   // animates from current value/velocity
    void setVelocity(qreal v);
    void setResponse(qreal r);
    void setDampingFraction(qreal d);
    void setPreset(const QVariant &preset); // {response, dampingFraction} (e.g. Motion.bouncy)
    void setEpsilon(qreal e);

    // Jump to v and stop. Successive snaps are used to estimate finger velocity.
    Q_INVOKABLE void snapTo(qreal v);
    // Animate to target. velocity: units/s; omit to use the tracked (finger) velocity.
    Q_INVOKABLE void animateTo(qreal target, const QVariant &velocity = QVariant());
    Q_INVOKABLE void stop();
    // Advance the simulation manually by `seconds` (deterministic tests).
    Q_INVOKABLE void advance(qreal seconds);
    // Estimated time in seconds for a fresh animation to settle (for tuning).
    Q_INVOKABLE qreal settlingTime() const;

Q_SIGNALS:
    void valueChanged();
    void targetChanged();
    void velocityChanged();
    void responseChanged();
    void dampingFractionChanged();
    void presetChanged();
    void epsilonChanged();
    void runningChanged();
    void effectiveDampingFractionChanged();
    void settled();

private:
    friend class TesseraPrivate::SpringTicker;
    void step(qreal dt);
    void start();
    void halt();
    void setValueInternal(qreal v);

    qreal m_value = 0;
    qreal m_target = 0;
    qreal m_velocity = 0;
    qreal m_response = 0.5;
    qreal m_damping = 0.825;
    qreal m_epsilon = 0.01;
    QVariant m_preset;
    TesseraPrivate::SpringTicker *m_ticker;
    bool m_halted = false; // stop requested: the ticker stops on its next tick
    bool m_inTick = false;

    // finger velocity tracking (snapTo samples)
    VelocityTracker m_tracker;
    QElapsedTimer m_clock;
    bool m_tracking = false; // the last call was snapTo(): animateTo() reads the release velocity
    void jumpToTarget();
};
