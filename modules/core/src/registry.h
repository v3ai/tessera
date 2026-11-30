// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QHash>
#include <QObject>
#include <QPointer>
#include <QStringList>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

// Name -> object registry, so modules can find each other's runtime objects
// without a compile-time or import dependency (e.g. services register
// "Battery", the keyboard registers "InputPanel"). Names are "<module>.<thing>"
// or a well-known service name; see ARCHITECTURE.md.
class Registry : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QStringList names READ names NOTIFY changed)

public:
    static Registry *instance();
    static Registry *create(QQmlEngine *, QJSEngine *);

    Q_INVOKABLE void registerObject(const QString &name, QObject *object);
    Q_INVOKABLE void unregisterObject(const QString &name);
    Q_INVOKABLE QObject *object(const QString &name) const;
    Q_INVOKABLE bool has(const QString &name) const { return object(name) != nullptr; }
    QStringList names() const;

Q_SIGNALS:
    void changed();
    void objectRegistered(const QString &name, QObject *object);

private:
    explicit Registry(QObject *parent = nullptr);
    QHash<QString, QPointer<QObject>> m_objects;
};
