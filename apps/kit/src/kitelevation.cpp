// SPDX-License-Identifier: GPL-3.0-or-later
#include "kitelevation.h"

KitElevation::KitElevation(QObject *parent)
    : QQuickAttachedPropertyPropagator(parent)
{
    initialize();
}

KitElevation *KitElevation::qmlAttachedProperties(QObject *object)
{
    return new KitElevation(object);
}

void KitElevation::setElevated(bool on)
{
    m_explicit = true;
    if (m_elevated == on)
        return;
    m_elevated = on;
    propagate();
    Q_EMIT elevatedChanged();
}

void KitElevation::resetElevated()
{
    if (!m_explicit)
        return;
    m_explicit = false;
    auto *p = qobject_cast<KitElevation *>(attachedParent());
    inherit(p ? p->elevated() : false);
}

void KitElevation::inherit(bool on)
{
    if (m_explicit || m_elevated == on)
        return;
    m_elevated = on;
    propagate();
    Q_EMIT elevatedChanged();
}

void KitElevation::propagate()
{
    const auto children = attachedChildren();
    for (QQuickAttachedPropertyPropagator *child : children) {
        if (auto *e = qobject_cast<KitElevation *>(child))
            e->inherit(m_elevated);
    }
}

void KitElevation::attachedParentChange(QQuickAttachedPropertyPropagator *newParent, QQuickAttachedPropertyPropagator *oldParent)
{
    Q_UNUSED(oldParent);
    if (auto *p = qobject_cast<KitElevation *>(newParent))
        inherit(p->elevated());
    else
        inherit(false);
}
