// SPDX-License-Identifier: GPL-3.0-or-later
#include "unlockrule.h"

#include <cmath>

UnlockRule::UnlockRule(QObject *parent)
    : QObject(parent)
{
}

qreal UnlockRule::project(qreal position, qreal velocity) const
{
    return position + (velocity / 1000.0) * m_projectionRate / (1 - m_projectionRate);
}

bool UnlockRule::commits(qreal position, qreal velocity) const
{
    return std::isfinite(position) && std::isfinite(velocity) && velocity > m_commitMinVelocity
           && position >= m_commitMinTravel && project(position, velocity) >= m_height * m_commitFraction;
}

bool UnlockRule::graze(qreal travel, qreal lateral, qreal velocity) const
{
    return std::isfinite(travel) && std::isfinite(lateral) && std::isfinite(velocity)
           && travel >= m_grazeMinDistance && velocity >= m_grazeMinVelocity
           && std::abs(lateral) <= m_sideCone * travel;
}

bool UnlockRule::inGrazeStrip(qreal startY) const
{
    return std::isfinite(startY) && m_height - startY <= m_grazeStrip;
}

bool UnlockRule::releases(qreal position, qreal travel, qreal lateral, qreal velocity, qreal startY) const
{
    return std::isfinite(position)
           && (commits(position, velocity) || (inGrazeStrip(startY) && graze(travel, lateral, velocity)));
}
