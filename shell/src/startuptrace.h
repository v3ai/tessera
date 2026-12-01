// SPDX-License-Identifier: GPL-3.0-or-later
// StartupTrace — logs how long the shell took to come up. OWNED BY CORE (shell).
//
//   tessera: startup: shell created at 412 ms, first frame at 655 ms
//   tessera: startup: all slots ready at 1190 ms
//
// Times are milliseconds since the process was started (exec), so dynamic linking and
// QGuiApplication count too. "first frame" is the first frameSwapped of the output
// window; "all slots ready" is Main's bootSlotsLoaded (the slots deferred past the first
// frame, see Main.qml "boot order"). Used by the shell.startup_budget ctest and on the
// device to see what a change did to boot time.
#pragma once

#include <QObject>
#include <QPointer>

class QQuickItem;
class QQuickWindow;

class StartupTrace : public QObject
{
    Q_OBJECT

public:
    explicit StartupTrace(QObject *parent = nullptr);

    // Milliseconds since this process was started (exec), from /proc/self/stat and the boot
    // clock (10 ms resolution of the start time); 0-based on the main() clock if that fails.
    static double msSinceExec();
    // Call once before anything heavy happens in main(): starts the fallback clock.
    static void markMain();

    // The shell root (Main.qml) was created; watch `window` for its first frame and
    // `shell` for bootSlotsLoaded().
    void shellCreated(QQuickWindow *window, QQuickItem *shell);

    double createdMs() const { return m_createdMs; }
    double firstFrameMs() const { return m_firstFrameMs; }
    double slotsReadyMs() const { return m_slotsMs; }

private Q_SLOTS:
    void onFrameSwapped();
    void onSlotsLoaded();

private:
    void report();

    QPointer<QQuickWindow> m_window;
    double m_createdMs = -1;
    double m_firstFrameMs = -1;
    double m_slotsMs = -1;
    bool m_reportedFrame = false;
    bool m_reportedSlots = false;
};
