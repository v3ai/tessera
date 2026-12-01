// SPDX-License-Identifier: GPL-3.0-or-later
#include "kitdragfilter.h"

#include <QMouseEvent>
#include <QPointerEvent>
#include <QTouchEvent>
#include <algorithm>
#include <cmath>

namespace {
constexpr qint64 velocityWindowMs = 100; // velocity from the last 100 ms of movement
constexpr qint64 staleMs = 80;           // a finger that rested this long has no velocity
}

KitDragFilter::KitDragFilter(QQuickItem *parent)
    : QQuickItem(parent)
{
    setFiltersChildMouseEvents(true);
    setAcceptedMouseButtons(Qt::LeftButton);
    setAcceptTouchEvents(true);
    m_clock.start();
}

void KitDragFilter::setThreshold(qreal t)
{
    if (qFuzzyCompare(t, m_threshold))
        return;
    m_threshold = t;
    Q_EMIT thresholdChanged();
}

void KitDragFilter::setTakesEmptyPresses(bool on)
{
    if (on == m_takesEmpty)
        return;
    m_takesEmpty = on;
    setAcceptedMouseButtons(on ? Qt::LeftButton : Qt::NoButton);
    setAcceptTouchEvents(on);
    Q_EMIT takesEmptyPressesChanged();
}

void KitDragFilter::setWants(const QJSValue &w)
{
    m_wants = w;
    Q_EMIT wantsChanged();
}

qreal KitDragFilter::velocity() const
{
    if (m_samples.size() < 2)
        return 0;
    const Sample &last = m_samples.constLast();
    if (m_clock.elapsed() - last.t > staleMs)
        return 0;
    const Sample &first = m_samples.constFirst();
    const qint64 dt = last.t - first.t;
    if (dt <= 0)
        return 0;
    return (last.y - first.y) * 1000.0 / qreal(dt);
}

void KitDragFilter::sample(qreal y)
{
    const qint64 now = m_clock.elapsed();
    m_samples.append({ now, y });
    while (m_samples.size() > 2 && now - m_samples.constFirst().t > velocityWindowMs)
        m_samples.removeFirst();
}

bool KitDragFilter::decide(qreal dx, qreal dy)
{
    if (std::abs(dy) <= std::abs(dx))
        return false;
    if (!m_wants.isCallable())
        return true;
    const QJSValue r = m_wants.call({ QJSValue(dx), QJSValue(dy), QJSValue(m_pressLocal.x()),
                                      QJSValue(m_pressLocal.y()) });
    return r.toBool();
}

void KitDragFilter::end(bool withVelocity)
{
    const bool wasActive = m_active;
    const qreal v = withVelocity ? velocity() : 0;
    m_tracking = false;
    m_decided = false;
    m_active = false;
    m_pointId = -1;
    m_samples.clear();
    if (wasActive) {
        setKeepMouseGrab(false);
        setKeepTouchGrab(false);
        Q_EMIT activeChanged();
    }
    Q_EMIT pressedChanged();
    if (wasActive)
        Q_EMIT finished(v);
}

bool KitDragFilter::handle(QPointerEvent *event, bool direct)
{
    if (!isEnabled() || !isVisible() || event->pointCount() < 1)
        return false;
    const QEventPoint *pt = nullptr;
    if (m_tracking) {
        pt = event->pointById(m_pointId);
        if (!pt)
            return m_active;
    } else {
        pt = &event->point(0);
    }
    const QEventPoint &p = *pt;
    switch (p.state()) {
    case QEventPoint::Pressed:
        if (m_tracking)
            return m_active;
        m_tracking = true;
        m_decided = false;
        m_active = false;
        m_pointId = p.id();
        m_pressScene = p.scenePosition();
        m_pressLocal = mapFromScene(m_pressScene);
        m_translation = 0;
        m_samples.clear();
        sample(m_pressScene.y());
        Q_EMIT pressedChanged();
        if (direct)
            event->setAccepted(true);
        return false;
    case QEventPoint::Updated: {
        if (!m_tracking)
            return false;
        const QPointF s = p.scenePosition();
        sample(s.y());
        const qreal dx = s.x() - m_pressScene.x();
        const qreal dy = s.y() - m_pressScene.y();
        if (!m_active && !m_decided && std::max(std::abs(dx), std::abs(dy)) >= m_threshold) {
            m_decided = true;
            if (decide(dx, dy)) {
                m_active = true;
                m_startDy = dy;
                event->setExclusiveGrabber(p, this);
                setKeepMouseGrab(true);
                setKeepTouchGrab(true);
                Q_EMIT activeChanged();
                Q_EMIT started();
            }
        }
        if (m_active) {
            m_translation = dy - m_startDy;
            Q_EMIT translationChanged();
            event->setAccepted(true);
            return true;
        }
        return false;
    }
    case QEventPoint::Released: {
        if (!m_tracking)
            return false;
        sample(p.scenePosition().y());
        const bool wasActive = m_active;
        end(true);
        return wasActive;
    }
    default:
        return m_active;
    }
}

bool KitDragFilter::childMouseEventFilter(QQuickItem *, QEvent *event)
{
    switch (event->type()) {
    case QEvent::MouseButtonPress:
    case QEvent::MouseMove:
    case QEvent::MouseButtonRelease:
    case QEvent::TouchBegin:
    case QEvent::TouchUpdate:
    case QEvent::TouchEnd:
        return handle(static_cast<QPointerEvent *>(event), false);
    case QEvent::TouchCancel:
        if (m_tracking)
            end(false);
        return false;
    default:
        return false;
    }
}

void KitDragFilter::mousePressEvent(QMouseEvent *event) { handle(event, true); }
void KitDragFilter::mouseMoveEvent(QMouseEvent *event) { handle(event, true); }
void KitDragFilter::mouseReleaseEvent(QMouseEvent *event) { handle(event, true); }

void KitDragFilter::touchEvent(QTouchEvent *event)
{
    if (event->type() == QEvent::TouchCancel) {
        if (m_tracking)
            end(false);
        return;
    }
    handle(event, true);
}

void KitDragFilter::mouseUngrabEvent()
{
    if (m_active)
        end(true);
}

void KitDragFilter::touchUngrabEvent()
{
    if (m_active)
        end(true);
}
