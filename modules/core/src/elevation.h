// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QQuickAttachedPropertyPropagator>
#include <QtQml/qqmlregistration.h>

// Elevation — the inherited "level" of a surface subtree (foundations spec 4.6).
//
// Overlays (sheets, alerts, menus, power sheet, switcher cards) set it on their root:
//     Rectangle { Elevation.elevated: true; color: Theme.bg("secondaryGrouped", Elevation.elevated) }
// and every descendant reads `Elevation.elevated == true` without callers passing it down, so a list
// inside a sheet draws the lighter elevated backgrounds in dark appearance (light: elevated = base).
class Elevation : public QQuickAttachedPropertyPropagator
{
    Q_OBJECT
    Q_PROPERTY(bool elevated READ elevated WRITE setElevated RESET resetElevated NOTIFY elevatedChanged FINAL)
    QML_ELEMENT
    QML_UNCREATABLE("Elevation is an attached property")
    QML_ATTACHED(Elevation)

public:
    explicit Elevation(QObject *parent = nullptr);

    static Elevation *qmlAttachedProperties(QObject *object) { return new Elevation(object); }

    bool elevated() const { return m_elevated; }
    void setElevated(bool on);
    void resetElevated();

Q_SIGNALS:
    void elevatedChanged();

protected:
    void attachedParentChange(QQuickAttachedPropertyPropagator *newParent, QQuickAttachedPropertyPropagator *oldParent) override;

private:
    void propagate(bool on);
    void inherit(bool on);

    bool m_explicit = false;
    bool m_elevated = false;
};
