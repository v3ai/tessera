// SPDX-License-Identifier: GPL-3.0-or-later
#include "kitsafearea.h"

KitSafeArea::KitSafeArea(QObject *parent)
    : QQuickAttachedPropertyPropagator(parent)
{
    initialize();
}

KitSafeArea *KitSafeArea::qmlAttachedProperties(QObject *object)
{
    return new KitSafeArea(object);
}

void KitSafeArea::set(Edge e, qreal v)
{
    v = qMax<qreal>(0, v);
    m_explicit[e] = true;
    if (qFuzzyCompare(m_v[e] + 1, v + 1))
        return;
    m_v[e] = v;
    propagate(e);
    emitChanged(e);
}

void KitSafeArea::reset(Edge e)
{
    if (!m_explicit[e])
        return;
    m_explicit[e] = false;
    auto *p = qobject_cast<KitSafeArea *>(attachedParent());
    inherit(e, p ? p->m_v[e] : 0);
}

void KitSafeArea::inherit(Edge e, qreal v)
{
    if (m_explicit[e] || qFuzzyCompare(m_v[e] + 1, v + 1))
        return;
    m_v[e] = v;
    propagate(e);
    emitChanged(e);
}

void KitSafeArea::propagate(Edge e)
{
    const auto children = attachedChildren();
    for (QQuickAttachedPropertyPropagator *child : children) {
        if (auto *s = qobject_cast<KitSafeArea *>(child))
            s->inherit(e, m_v[e]);
    }
}

void KitSafeArea::emitChanged(Edge e)
{
    switch (e) {
    case Top: Q_EMIT topChanged(); break;
    case Right: Q_EMIT rightChanged(); break;
    case Bottom: Q_EMIT bottomChanged(); break;
    case Left: Q_EMIT leftChanged(); break;
    case EdgeCount: break;
    }
}

void KitSafeArea::attachedParentChange(QQuickAttachedPropertyPropagator *newParent, QQuickAttachedPropertyPropagator *oldParent)
{
    Q_UNUSED(oldParent);
    auto *p = qobject_cast<KitSafeArea *>(newParent);
    for (int e = 0; e < EdgeCount; ++e)
        inherit(Edge(e), p ? p->m_v[e] : 0);
}
