// SPDX-License-Identifier: GPL-3.0-or-later
#include "badges.h"

#include <QJSEngine>

Badges *Badges::instance()
{
    static Badges *b = new Badges;
    return b;
}

Badges *Badges::create(QQmlEngine *, QJSEngine *)
{
    auto *b = instance();
    QJSEngine::setObjectOwnership(b, QJSEngine::CppOwnership);
    return b;
}

Badges::Badges(QObject *parent)
    : QObject(parent)
{
}

QVariantMap Badges::counts() const
{
    QVariantMap m;
    for (auto it = m_counts.cbegin(); it != m_counts.cend(); ++it)
        m.insert(it.key(), it.value());
    return m;
}

int Badges::total() const
{
    int t = 0;
    for (int n : m_counts)
        t += n;
    return t;
}

void Badges::set(const QString &appId, int n)
{
    if (appId.isEmpty())
        return;
    if (n <= 0) {
        if (m_counts.remove(appId))
            Q_EMIT countsChanged();
        return;
    }
    auto it = m_counts.find(appId);
    if (it != m_counts.end() && it.value() == n)
        return;
    m_counts.insert(appId, n);
    Q_EMIT countsChanged();
}

void Badges::setAll(const QVariantMap &counts)
{
    QHash<QString, int> next;
    for (auto it = counts.cbegin(); it != counts.cend(); ++it)
        if (it.value().toInt() > 0 && !it.key().isEmpty())
            next.insert(it.key(), it.value().toInt());
    if (next == m_counts)
        return;
    m_counts = next;
    Q_EMIT countsChanged();
}

void Badges::clear()
{
    if (m_counts.isEmpty())
        return;
    m_counts.clear();
    Q_EMIT countsChanged();
}
