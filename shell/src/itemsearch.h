// SPDX-License-Identifier: GPL-3.0-or-later
// ItemSearch — objectName lookups in the visual item tree, for Main.qml. OWNED BY CORE (shell).
//
// Main.qml used to walk the home screen (~2500 items) in JavaScript on every app launch
// and close to find the analog clock widgets it holds still while hidden: 1.7 ms per walk
// on the desktop, several ms on the phone, right when the launch zoom starts. The same
// depth-first walk in C++ takes a few hundredths of that.
#pragma once

#include <QObject>
#include <QQmlEngine>
#include <QQuickItem>

class ItemSearch : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    explicit ItemSearch(QObject *parent = nullptr);

    // `root` and every visual descendant named `name`, depth first, `root` first.
    Q_INVOKABLE QList<QQuickItem *> findAll(QQuickItem *root, const QString &name) const;
    // The first of findAll(root, name), or null.
    Q_INVOKABLE QQuickItem *findFirst(QQuickItem *root, const QString &name) const;
    // `item` or one of its visual ancestors up to (and including) `stop` is named `name`.
    Q_INVOKABLE bool insideNamed(QQuickItem *item, const QString &name, QQuickItem *stop = nullptr) const;
};
