// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QAbstractAnimation>
#include <QElapsedTimer>
#include <QObject>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

class KitSpring;

namespace KitPrivate {
// Ticks in lock-step with the Qt Quick animation driver.
class SpringTicker : public QAbstractAnimation
{
public:
    explicit SpringTicker(KitSpring *owner);
    int duration() const override { return -1; }

protected:
    void updateCurrentTime(int currentTime) override;

private:
    KitSpring *m_owner;
    int m_last = 0;
    friend class ::KitSpring;
};
} // namespace KitPrivate

// Interruptible damped spring for gesture hand-off, parameterised by
// `response` (seconds per period) and `dampingFraction` (1 = no overshoot).
//   KitSpring { id: pos; preset: KitMotion.snappy }
//   onDrag:    pos.snapTo(start + dy)          // follows the finger 1:1
//   onRelease: pos.animateTo(target)           // keeps the tracked finger velocity
class KitSpring : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(qreal value READ value WRITE snapTo NOTIFY valueChanged)
    Q_PROPERTY(qreal target READ target NOTIFY targetChanged)
    Q_PROPERTY(qreal velocity READ velocity WRITE setVelocity NOTIFY velocityChanged)
    Q_PROPERTY(qreal response READ response WRITE setResponse NOTIFY responseChanged)
    Q_PROPERTY(qreal dampingFraction READ dampingFraction WRITE setDampingFraction NOTIFY dampingFractionChanged)
    Q_PROPERTY(QVariant preset READ preset WRITE setPreset NOTIFY presetChanged)
    Q_PROPERTY(bool running READ running NOTIFY runningChanged)
    // Rest threshold in value units (velocity threshold = 60 * epsilon). Use ~0.0005 for 0..1 values.
    Q_PROPERTY(qreal epsilon READ epsilon WRITE setEpsilon NOTIFY epsilonChanged)
    // When true (default) the spring never overshoots while the shell asks for reduced motion
    // (damping fraction clamped to >= 1; the response is unchanged).
    Q_PROPERTY(bool honorReduceMotion READ honorReduceMotion WRITE setHonorReduceMotion NOTIFY honorReduceMotionChanged)

public:
    explicit KitSpring(QObject *parent = nullptr);
    ~KitSpring() override;

    qreal value() const { return m_value; }
    qreal target() const { return m_target; }
    qreal velocity() const { return m_velocity; }
    qreal response() const { return m_response; }
    qreal dampingFraction() const { return m_damping; }
    QVariant preset() const { return m_preset; }
    bool running() const;
    qreal epsilon() const { return m_epsilon; }
    bool honorReduceMotion() const { return m_honorReduce; }
    void setEpsilon(qreal e);
    void setHonorReduceMotion(bool b);

    void setVelocity(qreal v);
    void setResponse(qreal r);
    void setDampingFraction(qreal d);
    void setPreset(const QVariant &preset);

    Q_INVOKABLE void snapTo(qreal v);
    // velocity (units/s): omit to use the tracked finger velocity of the last snapTo() calls
    // (0 when the newest sample is older than 80 ms: a finger that rested does not fling).
    Q_INVOKABLE void animateTo(qreal target, const QVariant &velocity = QVariant());
    // The velocity a release now would hand over (units/s): tracked over the last 100 ms of
    // snapTo() samples, 0 if the finger has rested for 80 ms. Read it for release decisions.
    Q_INVOKABLE qreal releaseVelocity() const;
    Q_INVOKABLE void stop();
    // Manual stepping for deterministic tests.
    Q_INVOKABLE void advance(qreal seconds);

Q_SIGNALS:
    void valueChanged();
    void targetChanged();
    void velocityChanged();
    void responseChanged();
    void dampingFractionChanged();
    void presetChanged();
    void runningChanged();
    void epsilonChanged();
    void honorReduceMotionChanged();
    void settled();

private:
    friend class KitPrivate::SpringTicker;
    void step(qreal dt);
    void halt();
    void setValueInternal(qreal v);
    bool reduceMotion() const;
    qreal trackedVelocity() const;

    qreal m_value = 0;
    qreal m_target = 0;
    qreal m_velocity = 0;
    qreal m_response = 0.5;
    qreal m_damping = 0.825;
    qreal m_epsilon = 0.01;
    bool m_honorReduce = true;
    bool m_halted = false;
    bool m_inTick = false; // stop requested: the ticker stops on its next tick
    QVariant m_preset;
    KitPrivate::SpringTicker *m_ticker;
    struct Sample {
        qint64 t;
        qreal v;
    };
    Sample m_samples[8];
    int m_sampleCount = 0;
    QElapsedTimer m_clock;
};
