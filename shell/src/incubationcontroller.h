// SPDX-License-Identifier: GPL-3.0-or-later
// IncubationController — runs asynchronous QML creation (Loader { asynchronous: true }, the
// slots Main.qml defers past the first frame) in short slices on the GUI thread between
// other events. OWNED BY CORE (shell).
//
// Qt's own controller (QQuickWindow's) asks the render loop for a frame for every slice while
// an animation driver is active, and otherwise waits a timer period between slices: booting
// the shell rendered twice as many frames as needed (106 instead of 54 in the first 4 s) and
// left the CPU idle between slices. This one renders nothing itself: a slice of `sliceMs`,
// then the event loop (input, Wayland clients, the render loop's sync) runs, then the next.
#pragma once

#include <QBasicTimer>
#include <QObject>
#include <QQmlIncubationController>

class IncubationController : public QObject, public QQmlIncubationController
{
    Q_OBJECT

public:
    explicit IncubationController(QObject *parent = nullptr);

    int sliceMs() const { return m_sliceMs; }
    void setSliceMs(int ms) { m_sliceMs = qMax(1, ms); }
    // Slices run so far (tests).
    int slices() const { return m_slices; }

    // Call before the first QQmlEngine exists. Turns off the JavaScript engine's incremental
    // (time-sliced) garbage collection unless QV4_GC_TIMELIMIT is already set. With it on, a
    // collection step that runs between two incubation slices can free the JS wrapper (and the
    // method storage) of an object that is created but not finished, and the Connections in it
    // then dereference null in finalize (SIGSEGV at 0x20 in QQmlConnections::
    // connectSignalsToMethods, Qt 6.10). Collections still run, whole and inside a slice.
    static void configureGarbageCollector();

protected:
    void incubatingObjectCountChanged(int count) override;
    void timerEvent(QTimerEvent *event) override;

private:
    QBasicTimer m_timer;
    int m_sliceMs = 8;
    int m_slices = 0;
};
