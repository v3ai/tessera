// SPDX-License-Identifier: GPL-3.0-or-later
#include "elevation.h"

Elevation::Elevation(QObject *parent)
    : QQuickAttachedPropertyPropagator(parent)
{
    initialize();
}

void Elevation::setElevated(bool on)
{
    m_explicit = true;
    if (m_elevated == on)
        return;
    m_elevated = on;
    propagate(on);
    Q_EMIT elevatedChanged();
}

void Elevation::resetElevated()
{
    if (!m_explicit)
        return;
    m_explicit = false;
    auto *p = qobject_cast<Elevation *>(attachedParent());
    inherit(p ? p->elevated() : false);
}

void Elevation::inherit(bool on)
{
    if (m_explicit || m_elevated == on)
        return;
    m_elevated = on;
    propagate(on);
    Q_EMIT elevatedChanged();
}

void Elevation::propagate(bool on)
{
    const auto children = attachedChildren();
    for (QQuickAttachedPropertyPropagator *child : children) {
        if (auto *e = qobject_cast<Elevation *>(child))
            e->inherit(on);
    }
}

void Elevation::attachedParentChange(QQuickAttachedPropertyPropagator *newParent, QQuickAttachedPropertyPropagator *)
{
    if (auto *p = qobject_cast<Elevation *>(newParent))
        inherit(p->elevated());
}
