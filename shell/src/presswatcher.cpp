// SPDX-License-Identifier: GPL-3.0-or-later
#include "presswatcher.h"

#include <QEvent>
#include <QQuickItem>
#include <QQuickWindow>

PressWatcher::PressWatcher(QObject *parent)
    : QObject(parent)
{
}

PressWatcher::~PressWatcher()
{
    if (m_window) {
        m_window->removeEventFilter(this);
        disconnect(m_syncConnection);
    }
}

QQuickItem *PressWatcher::item() const
{
    return m_item.data();
}

void PressWatcher::setItem(QQuickItem *item)
{
    if (m_item == item)
        return;
    if (m_item)
        disconnect(m_item, &QQuickItem::windowChanged, this, &PressWatcher::attach);
    m_item = item;
    if (m_item)
        connect(m_item, &QQuickItem::windowChanged, this, &PressWatcher::attach);
    attach();
    Q_EMIT itemChanged();
}

void PressWatcher::attach()
{
    QQuickWindow *w = m_item ? m_item->window() : nullptr;
    if (w == m_window)
        return;
    if (m_window) {
        m_window->removeEventFilter(this);
        disconnect(m_syncConnection);
    }
    m_window = w;
    if (m_window) {
        m_window->installEventFilter(this);
        // Render thread (threaded loop) or GUI thread (basic loop); the GUI thread
        // is blocked while it runs, so a press is strictly before or after a sync.
        m_syncConnection = connect(m_window, &QQuickWindow::afterSynchronizing, this,
                                   [this] { m_synced.store(true); }, Qt::DirectConnection);
    }
}

int PressWatcher::sinceLastPress() const
{
    return m_last.isValid() ? int(qMin<qint64>(m_last.elapsed(), INT_MAX)) : -1;
}

bool PressWatcher::eventFilter(QObject *watched, QEvent *event)
{
    switch (event->type()) {
    case QEvent::TouchBegin:
    case QEvent::MouseButtonPress:
    case QEvent::TabletPress:
        m_last.start();
        m_synced.store(false);
        ++m_count;
        Q_EMIT pressed();
        break;
    default:
        break;
    }
    return QObject::eventFilter(watched, event); // never consumes
}
