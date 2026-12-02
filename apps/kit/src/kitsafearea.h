// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QQuickAttachedPropertyPropagator>
#include <QtQml/qqmlregistration.h>

// KitSafeArea - inherited safe-area insets (foundations spec 2.3), in the window's units.
// (Not "SafeArea": QtQuick has its own attached SafeArea since Qt 6.9, fed by the platform; a
// Wayland client gets nothing from it.)
//
// The shell draws Kit apps edge to edge: the window covers the whole screen, the status bar
// floats over its top and the home indicator over its bottom. AppWindow sets the window's insets
// (KitSettings.safeArea, delivered by the shell); every item below inherits them, and Kit chrome
// keeps its content out of them while backgrounds still reach the screen edges:
//   Page        navigation bar at KitSafeArea.top, its material fills up to the window top
//   Sheet       large detent below KitSafeArea.top; its own content gets KitSafeArea.top = 0
//   menus       placed below KitSafeArea.top
// An item may override one edge for its subtree (`KitSafeArea.top: 0`); resetting
// (`KitSafeArea.top: undefined`) inherits again. Without an AppWindow ancestor everything is 0.
class KitSafeArea : public QQuickAttachedPropertyPropagator
{
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("KitSafeArea is an attached property")
    QML_ATTACHED(KitSafeArea)

    Q_PROPERTY(qreal top READ top WRITE setTop RESET resetTop NOTIFY topChanged FINAL)
    Q_PROPERTY(qreal right READ right WRITE setRight RESET resetRight NOTIFY rightChanged FINAL)
    Q_PROPERTY(qreal bottom READ bottom WRITE setBottom RESET resetBottom NOTIFY bottomChanged FINAL)
    Q_PROPERTY(qreal left READ left WRITE setLeft RESET resetLeft NOTIFY leftChanged FINAL)

public:
    explicit KitSafeArea(QObject *parent = nullptr);

    static KitSafeArea *qmlAttachedProperties(QObject *object);

    qreal top() const { return m_v[Top]; }
    qreal right() const { return m_v[Right]; }
    qreal bottom() const { return m_v[Bottom]; }
    qreal left() const { return m_v[Left]; }
    void setTop(qreal v) { set(Top, v); }
    void setRight(qreal v) { set(Right, v); }
    void setBottom(qreal v) { set(Bottom, v); }
    void setLeft(qreal v) { set(Left, v); }
    void resetTop() { reset(Top); }
    void resetRight() { reset(Right); }
    void resetBottom() { reset(Bottom); }
    void resetLeft() { reset(Left); }

Q_SIGNALS:
    void topChanged();
    void rightChanged();
    void bottomChanged();
    void leftChanged();

protected:
    void attachedParentChange(QQuickAttachedPropertyPropagator *newParent, QQuickAttachedPropertyPropagator *oldParent) override;

private:
    enum Edge { Top, Right, Bottom, Left, EdgeCount };
    void set(Edge e, qreal v);
    void reset(Edge e);
    void inherit(Edge e, qreal v);
    void propagate(Edge e);
    void emitChanged(Edge e);

    qreal m_v[EdgeCount] = {0, 0, 0, 0};
    bool m_explicit[EdgeCount] = {false, false, false, false};
};
