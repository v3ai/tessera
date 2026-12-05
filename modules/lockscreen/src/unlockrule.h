// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QtQml/qqmlregistration.h>

// UnlockRule: the release decision of the lock screen's unlock swipe (the sheet model,
// docs/specs/gestures-home-bar.md 7.5). The cover follows the finger's upward travel 1:1 from any
// angle while the finger is down; when it lifts, only the cover position and the release velocity
// decide, never the direction the stroke started in:
//
//   commits(position, velocity): not moving down faster than commitMinVelocity, at least
//       commitMinTravel up, and the projected position reaches commitFraction of the height
//       (lock-swipe-to-passcode.md 2.4);
//   graze(travel, lateral, velocity): a light flick from the bezel, the same rule as the home
//       gesture: >= grazeMinDistance up at >= grazeMinVelocity, no flatter than sideCone;
//   releases(position, travel, lateral, velocity, startY): commits, or a graze that started in
//       the bottom strip (startY within grazeStrip of `height`: the home gesture's strip, where a
//       graze is all a sheet needs; higher up in the 128 pt zone a light brush from a pocket or a
//       hand must not unlock, so only the commit rule applies there). Anything else settles back,
//       e.g. a stroke that went up and then sideways (it is not moving up when it lifts) or a flat
//       one (short of commitMinTravel).
//
// `position` is the cover position (a caught flight's starting point plus the stroke), `travel`
// and `lateral` the stroke itself since the press (up and right positive), velocity in pt/s (up
// positive), `startY` the press in the lock screen's coordinates (0 at the top, `height` at the
// bottom edge). The shared thresholds come from Theme.edge (bound in LockScreen.qml).
class UnlockRule : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(qreal height MEMBER m_height NOTIFY changed)
    Q_PROPERTY(qreal commitMinVelocity MEMBER m_commitMinVelocity NOTIFY changed)
    Q_PROPERTY(qreal commitMinTravel MEMBER m_commitMinTravel NOTIFY changed)
    Q_PROPERTY(qreal commitFraction MEMBER m_commitFraction NOTIFY changed)
    Q_PROPERTY(qreal grazeMinDistance MEMBER m_grazeMinDistance NOTIFY changed)
    Q_PROPERTY(qreal grazeMinVelocity MEMBER m_grazeMinVelocity NOTIFY changed)
    Q_PROPERTY(qreal sideCone MEMBER m_sideCone NOTIFY changed)
    Q_PROPERTY(qreal grazeStrip MEMBER m_grazeStrip NOTIFY changed)
    Q_PROPERTY(qreal projectionRate MEMBER m_projectionRate NOTIFY changed)

public:
    explicit UnlockRule(QObject *parent = nullptr);

    Q_INVOKABLE bool commits(qreal position, qreal velocity) const;
    Q_INVOKABLE bool graze(qreal travel, qreal lateral, qreal velocity) const;
    Q_INVOKABLE bool releases(qreal position, qreal travel, qreal lateral, qreal velocity, qreal startY) const;
    // The press at `startY` lies in the bottom strip, where a graze counts.
    Q_INVOKABLE bool inGrazeStrip(qreal startY) const;
    // Motion.project: where the cover would come to rest coasting at `velocity`.
    Q_INVOKABLE qreal project(qreal position, qreal velocity) const;

Q_SIGNALS:
    void changed();

private:
    qreal m_height = 851;
    qreal m_commitMinVelocity = -250;
    qreal m_commitMinTravel = 24;
    qreal m_commitFraction = 0.2;
    qreal m_grazeMinDistance = 8;
    qreal m_grazeMinVelocity = 250;
    qreal m_sideCone = 2.0;
    qreal m_grazeStrip = 30;
    qreal m_projectionRate = 0.998;
};
