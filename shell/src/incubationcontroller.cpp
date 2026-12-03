// SPDX-License-Identifier: GPL-3.0-or-later
#include "incubationcontroller.h"

#include <QTimerEvent>

IncubationController::IncubationController(QObject *parent)
    : QObject(parent)
{
}

void IncubationController::configureGarbageCollector()
{
    if (!qEnvironmentVariableIsSet("QV4_GC_TIMELIMIT"))
        qputenv("QV4_GC_TIMELIMIT", "0");
}

void IncubationController::incubatingObjectCountChanged(int count)
{
    if (count > 0 && !m_timer.isActive())
        m_timer.start(0, this);
    else if (count == 0)
        m_timer.stop();
}

void IncubationController::timerEvent(QTimerEvent *event)
{
    if (event->timerId() != m_timer.timerId()) {
        QObject::timerEvent(event);
        return;
    }
    if (incubatingObjectCount() == 0) {
        m_timer.stop();
        return;
    }
    ++m_slices;
    incubateFor(m_sliceMs);
    // A zero timer fires again once the event loop has dispatched what is pending.
    if (incubatingObjectCount() == 0)
        m_timer.stop();
}
