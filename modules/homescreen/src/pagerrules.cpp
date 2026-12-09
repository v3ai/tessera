// SPDX-License-Identifier: GPL-3.0-or-later
#include "pagerrules.h"

#include <QtMath>

#include <algorithm>
#include <cmath>

namespace {
// Motion.rubberBand: diminishing returns past the limit (motion spec 2.6).
qreal band(qreal x, qreal d, qreal c)
{
    if (d <= 0)
        return 0;
    return (1.0 - 1.0 / (x * c / d + 1.0)) * d;
}
// Its inverse: the overshoot a finger has to travel to show `shown`.
qreal unband(qreal shown, qreal d, qreal c)
{
    if (d <= 0 || c <= 0)
        return 0;
    const qreal s = std::min(shown, d * 0.999);
    return d * s / (c * (d - s));
}
qreal sign(qreal v)
{
    return v > 0 ? 1 : (v < 0 ? -1 : 0);
}
} // namespace

qreal PagerRules::banded(qreal raw) const
{
    const qreal w = m_pageWidth;
    if (w <= 0)
        return raw;
    if (raw < m_minPage)
        return m_minPage - band((m_minPage - raw) * w, w, m_rubberBand) / w;
    if (raw > m_maxPage)
        return m_maxPage + band((raw - m_maxPage) * w, w, m_rubberBand) / w;
    return raw;
}

qreal PagerRules::unbanded(qreal shown) const
{
    const qreal w = m_pageWidth;
    if (w <= 0)
        return shown;
    if (shown < m_minPage)
        return m_minPage - unband((m_minPage - shown) * w, w, m_rubberBand) / w;
    if (shown > m_maxPage)
        return m_maxPage + unband((shown - m_maxPage) * w, w, m_rubberBand) / w;
    return shown;
}

qreal PagerRules::follow(qreal start, qreal travel, qreal from) const
{
    if (m_pageWidth <= 0)
        return banded(start);
    return banded(start - (travel - from) / m_pageWidth);
}

qreal PagerRules::releaseTarget(qreal start, qreal p, qreal v, qreal dx, qreal dy, qreal from) const
{
    const qreal base = std::isnan(from) ? std::floor(start + 0.5) : from;
    // + = towards the next page: the finger's travel (the strip starts moving only where the finger
    // crossed the slop, so it has moved less than the finger)
    const qreal movedPt = std::isnan(dx) ? (p - start) * m_pageWidth : -dx;
    const qreal vPt = v * m_pageWidth;
    const bool sideways = std::abs(dx) * 2 >= std::abs(dy);     // within ~63 deg of horizontal
    qreal t;
    if (sideways && std::abs(vPt) >= m_flickVelocity && movedPt * sign(vPt) >= m_flickTravel) {
        t = base + (vPt > 0 ? 1 : -1);
    } else {
        // Motion.project: where the strip would come to rest decelerating from v
        const qreal rest = p + (v / 1000.0) * m_deceleration / (1.0 - m_deceleration);
        const qreal d = rest - base;
        t = base + sign(d) * std::floor(std::abs(d) + 0.5);     // no tie bias towards either side
    }
    return std::clamp(t, base - 1, base + 1);
}

qreal PagerRules::settleVelocity(qreal target, qreal position, qreal v) const
{
    if (m_springResponse <= 0)
        return v;
    const qreal omega = 2 * M_PI / m_springResponse;
    const qreal cap = omega * std::abs(target - position);
    return std::clamp(v, -cap, cap);
}
