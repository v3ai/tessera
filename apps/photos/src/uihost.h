// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QtQml/qqmlregistration.h>

// Tiny bridge between pages and the full-screen viewer that lives in Main.qml: pages are created
// by the navigation stack from components, so they reach the viewer through this singleton.
//   viewer      the viewer item (set by Main.qml)
//   hiddenPath  the photo whose grid cell is currently "flying" in the viewer (the cell hides)
//   chromeHidden  true while a full-screen mode (viewer, selection toolbar) wants the tab bar gone
class UiHost : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QObject *viewer READ viewer WRITE setViewer NOTIFY viewerChanged)
    Q_PROPERTY(QString hiddenPath READ hiddenPath WRITE setHiddenPath NOTIFY hiddenPathChanged)
    Q_PROPERTY(bool tabsHidden READ tabsHidden WRITE setTabsHidden NOTIFY tabsHiddenChanged)

public:
    explicit UiHost(QObject *parent = nullptr) : QObject(parent) {}

    QObject *viewer() const { return m_viewer; }
    void setViewer(QObject *v)
    {
        if (m_viewer != v) {
            m_viewer = v;
            emit viewerChanged();
        }
    }
    QString hiddenPath() const { return m_hidden; }
    void setHiddenPath(const QString &p)
    {
        if (m_hidden != p) {
            m_hidden = p;
            emit hiddenPathChanged();
        }
    }
    bool tabsHidden() const { return m_tabsHidden; }
    void setTabsHidden(bool b)
    {
        if (m_tabsHidden != b) {
            m_tabsHidden = b;
            emit tabsHiddenChanged();
        }
    }

Q_SIGNALS:
    void viewerChanged();
    void hiddenPathChanged();
    void tabsHiddenChanged();

private:
    QObject *m_viewer = nullptr;
    QString m_hidden;
    bool m_tabsHidden = false;
};
