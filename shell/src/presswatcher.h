// SPDX-License-Identifier: GPL-3.0-or-later
// PressWatcher — tells the shell that a finger (or mouse/stylus) went down
// anywhere in the output window, client surfaces included, without taking
// the event. OWNED BY CORE (shell).
//
// Used to refresh the appearance snapshot right before a tap can flip
// light/dark (Control Center tile, Settings app), see Main.qml.
#pragma once

#include <QElapsedTimer>
#include <atomic>
#include <QObject>
#include <QPointer>
#include <QQmlEngine>
#include <QQuickItem>

class QQuickWindow;

class PressWatcher : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    // Any item of the window to watch (the shell root).
    Q_PROPERTY(QQuickItem *item READ item WRITE setItem NOTIFY itemChanged)
    // Milliseconds since the last press (-1 before the first one).
    Q_PROPERTY(int sinceLastPress READ sinceLastPress)
    Q_PROPERTY(int pressCount READ pressCount NOTIFY pressed)

public:
    explicit PressWatcher(QObject *parent = nullptr);
    ~PressWatcher() override;

    QQuickItem *item() const;
    void setItem(QQuickItem *item);
    int sinceLastPress() const;
    int pressCount() const { return m_count; }
    // True once the scene graph synchronized after the last press: whatever the
    // press handler scheduled (a ShaderEffectSource update) is in that frame, and
    // a state change made now lands only in the next one.
    Q_INVOKABLE bool syncedSincePress() const { return m_synced.load(); }

Q_SIGNALS:
    void itemChanged();
    void pressed();

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;

private:
    void attach();

    QPointer<QQuickItem> m_item;
    QPointer<QQuickWindow> m_window;
    QMetaObject::Connection m_syncConnection;
    QElapsedTimer m_last;
    int m_count = 0;
    std::atomic<bool> m_synced{false}; // written on the render thread
};
