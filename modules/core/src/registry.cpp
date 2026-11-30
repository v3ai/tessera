// SPDX-License-Identifier: GPL-3.0-or-later
#include "registry.h"

#include <QJSEngine>

Registry *Registry::instance()
{
    static Registry *r = new Registry;
    return r;
}

Registry *Registry::create(QQmlEngine *, QJSEngine *)
{
    auto *r = instance();
    QJSEngine::setObjectOwnership(r, QJSEngine::CppOwnership);
    return r;
}

Registry::Registry(QObject *parent)
    : QObject(parent)
{
}

void Registry::registerObject(const QString &name, QObject *object)
{
    if (name.isEmpty())
        return;
    m_objects.insert(name, object);
    if (object) {
        connect(object, &QObject::destroyed, this, [this, name] {
            if (m_objects.contains(name) && m_objects.value(name).isNull()) {
                m_objects.remove(name);
                Q_EMIT changed();
            }
        }, Qt::QueuedConnection);
    }
    Q_EMIT objectRegistered(name, object);
    Q_EMIT changed();
}

void Registry::unregisterObject(const QString &name)
{
    if (m_objects.remove(name))
        Q_EMIT changed();
}

QObject *Registry::object(const QString &name) const
{
    return m_objects.value(name).data();
}

QStringList Registry::names() const
{
    QStringList out;
    for (auto it = m_objects.cbegin(); it != m_objects.cend(); ++it)
        if (it.value())
            out << it.key();
    out.sort();
    return out;
}
