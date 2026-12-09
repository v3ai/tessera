// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QtQml/qqmlregistration.h>

// PagerRules: the arithmetic of the home pager (Today, the home pages and the App Library as one
// strip, positions in pages: -1 Today, 0..n-1 home pages, n the App Library). No state: HomeScreen
// keeps the position (SpringValue) and the stroke; this answers where the strip is for a finger
// and where a release goes (docs/specs/motion.md 2.6, 3.1, 3.4, 3.5).
//
//   PagerRules { id: rules; pageWidth: root.width; minPage: ...; maxPage: ... }
//   pos.snapTo(rules.follow(pageStart, finger.x - press.x, trackFrom.x))   // every move
//   const t = rules.releaseTarget(pageStart, pos.value, v, dx, dy, pageFrom)
//   pos.animateTo(t, rules.settleVelocity(t, pos.value, v))
class PagerRules : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    // Width of a page (pt); the rubber band's dimension too.
    Q_PROPERTY(qreal pageWidth MEMBER m_pageWidth NOTIFY changed)
    // The ends of the strip (pages); past them the strip is rubber-banded.
    Q_PROPERTY(qreal minPage MEMBER m_minPage NOTIFY changed)
    Q_PROPERTY(qreal maxPage MEMBER m_maxPage NOTIFY changed)
    // Velocity override (pt/s, pt): a flick at least this fast that moved at least this far its
    // way goes one page that way.
    Q_PROPERTY(qreal flickVelocity MEMBER m_flickVelocity NOTIFY changed)
    Q_PROPERTY(qreal flickTravel MEMBER m_flickTravel NOTIFY changed)
    // Deceleration rate of the release projection (per ms).
    Q_PROPERTY(qreal deceleration MEMBER m_deceleration NOTIFY changed)
    Q_PROPERTY(qreal rubberBandConstant MEMBER m_rubberBand NOTIFY changed)
    // Response (s) of the critically damped settle spring.
    Q_PROPERTY(qreal springResponse MEMBER m_springResponse NOTIFY changed)

public:
    explicit PagerRules(QObject *parent = nullptr) : QObject(parent) {}

    // The displayed position for a raw (finger) position: rubber-banded past the ends.
    Q_INVOKABLE qreal banded(qreal raw) const;
    // The raw position that shows `shown`: a strip caught past an end continues along the curve.
    Q_INVOKABLE qreal unbanded(qreal shown) const;
    // The displayed position for a finger `travel` pt from its press (+ = right), the strip having
    // been at raw position `start` when the finger was `from` pt from its press: 1:1, banded.
    Q_INVOKABLE qreal follow(qreal start, qreal travel, qreal from) const;
    // The page a release goes to. start: raw position when the drag began; p: position now;
    // v: pages/s (+ = towards the next page); dx, dy: the finger's travel from its press (pt);
    // from: the page the strip was on or settling to when the finger came down (NaN: round(start)).
    // A flick (>= flickVelocity, >= flickTravel its way, within ~63 deg of horizontal) goes one page
    // its way; otherwise the projected rest, half a page either way. At most one page from `from`.
    Q_INVOKABLE qreal releaseTarget(qreal start, qreal p, qreal v, qreal dx, qreal dy, qreal from) const;
    // The finger's velocity handed to the settle spring, no faster than the critically damped
    // spring absorbs without overshooting `target` (|v| <= omega * distance).
    Q_INVOKABLE qreal settleVelocity(qreal target, qreal position, qreal v) const;

Q_SIGNALS:
    void changed();

private:
    qreal m_pageWidth = 393;
    qreal m_minPage = -1;
    qreal m_maxPage = 1;
    qreal m_flickVelocity = 250;
    qreal m_flickTravel = 10;
    qreal m_deceleration = 0.998;
    qreal m_rubberBand = 0.55;
    qreal m_springResponse = 0.30;
};
