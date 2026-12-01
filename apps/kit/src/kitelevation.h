// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QQuickAttachedPropertyPropagator>
#include <QtQml/qqmlregistration.h>

// Elevation - inherited "this surface floats above the base level" flag (foundations spec 4.6).
// Overlays (Sheet, Alert, ActionSheet, ContextMenu) set it on their root; every item below
// inherits it, so lists inside a sheet draw elevated (lighter, in dark) backgrounds without the
// caller doing anything:
//   Sheet { Elevation.elevated: true ... }               (the Kit overlays do this themselves)
//   Rectangle { color: KitTheme.bg("secondaryGrouped", Elevation.elevated) }
class KitElevation : public QQuickAttachedPropertyPropagator
{
    Q_OBJECT
    QML_NAMED_ELEMENT(Elevation)
    QML_UNCREATABLE("Elevation is an attached property")
    QML_ATTACHED(KitElevation)

    Q_PROPERTY(bool elevated READ elevated WRITE setElevated RESET resetElevated NOTIFY elevatedChanged FINAL)

public:
    explicit KitElevation(QObject *parent = nullptr);

    static KitElevation *qmlAttachedProperties(QObject *object);

    bool elevated() const { return m_elevated; }
    void setElevated(bool on);
    void resetElevated();

Q_SIGNALS:
    void elevatedChanged();

protected:
    void attachedParentChange(QQuickAttachedPropertyPropagator *newParent, QQuickAttachedPropertyPropagator *oldParent) override;

private:
    void inherit(bool on);
    void propagate();

    bool m_elevated = false;
    bool m_explicit = false;
};
