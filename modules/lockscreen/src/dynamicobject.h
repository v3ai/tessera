// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

// Late binding to objects owned by other modules (services' PasscodeAuth and
// FaceAuth, docs/specs/biometrics.md 3.5 / 3.6) without a compile-time
// dependency on their headers: find a QML singleton by module and type name,
// read and write properties by name, call methods by name and follow every
// notify signal. Everything is a no-op on a null object.

#include <QMetaMethod>
#include <QMetaObject>
#include <QMetaProperty>
#include <QObject>
#include <QQmlEngine>
#include <QVariant>

namespace lockdyn {

// The singleton `type` of the QML module `uri`, or nullptr when the module does not
// (yet) provide it. Never warns.
inline QObject *findSingleton(QQmlEngine *engine, const char *uri, const char *type)
{
    if (!engine)
        return nullptr;
    return engine->singletonInstance<QObject *>(QLatin1String(uri), QLatin1String(type));
}

inline bool hasProperty(const QObject *o, const char *name)
{
    return o && o->metaObject()->indexOfProperty(name) >= 0;
}

inline QVariant read(const QObject *o, const char *name, const QVariant &fallback = QVariant())
{
    if (!hasProperty(o, name))
        return fallback;
    const QMetaProperty p = o->metaObject()->property(o->metaObject()->indexOfProperty(name));
    const QVariant v = p.read(o);
    // Enums come back as their key so callers never depend on numeric values.
    if (p.isEnumType()) {
        const char *key = p.enumerator().valueToKey(v.toInt());
        return key ? QVariant(QString::fromLatin1(key)) : fallback;
    }
    return v;
}

// Writes only declared, writable properties (never creates dynamic ones).
inline bool write(QObject *o, const char *name, const QVariant &value)
{
    if (!hasProperty(o, name))
        return false;
    const QMetaProperty p = o->metaObject()->property(o->metaObject()->indexOfProperty(name));
    if (!p.isWritable())
        return false;
    if (p.isEnumType() && value.typeId() == QMetaType::QString) {
        bool ok = false;
        const int v = p.enumerator().keyToValue(value.toString().toLatin1().constData(), &ok);
        return ok && p.write(o, v);
    }
    return p.write(o, value);
}

// Calls `name()` / `name(arg)`. Works for C++ invokables taking QString (or bool,
// int) and for QML functions (QVariant parameters).
inline bool call(QObject *o, const char *name)
{
    if (!o)
        return false;
    const QByteArray sig = QByteArray(name) + "()";
    if (o->metaObject()->indexOfMethod(sig.constData()) < 0)
        return false;
    return QMetaObject::invokeMethod(o, name, Qt::DirectConnection);
}

inline bool call(QObject *o, const char *name, const QVariant &arg)
{
    if (!o)
        return false;
    const QMetaObject *mo = o->metaObject();
    const QByteArray n(name);
    if (mo->indexOfMethod((n + "(QString)").constData()) >= 0)
        return QMetaObject::invokeMethod(o, name, Qt::DirectConnection, Q_ARG(QString, arg.toString()));
    if (mo->indexOfMethod((n + "(QVariant)").constData()) >= 0)
        return QMetaObject::invokeMethod(o, name, Qt::DirectConnection, Q_ARG(QVariant, arg));
    if (mo->indexOfMethod((n + "(bool)").constData()) >= 0)
        return QMetaObject::invokeMethod(o, name, Qt::DirectConnection, Q_ARG(bool, arg.toBool()));
    if (mo->indexOfMethod((n + "(int)").constData()) >= 0)
        return QMetaObject::invokeMethod(o, name, Qt::DirectConnection, Q_ARG(int, arg.toInt()));
    return false;
}

// Connects every property notify signal of `src` to the method `slotSignature`
// (normalized, e.g. "changed()") of `dst`. Returns the connections made.
inline QList<QMetaObject::Connection> followNotifies(QObject *src, QObject *dst, const char *slotSignature)
{
    QList<QMetaObject::Connection> out;
    if (!src || !dst)
        return out;
    const int slot = dst->metaObject()->indexOfMethod(slotSignature);
    if (slot < 0)
        return out;
    const QMetaObject *mo = src->metaObject();
    QList<int> seen;
    for (int i = QObject::staticMetaObject.propertyCount(); i < mo->propertyCount(); ++i) {
        const QMetaProperty p = mo->property(i);
        if (!p.hasNotifySignal() || seen.contains(p.notifySignalIndex()))
            continue;
        seen.append(p.notifySignalIndex());
        out.append(QMetaObject::connect(src, p.notifySignalIndex(), dst, slot));
    }
    return out;
}

// Connects the signal `signalSignature` of `src` (if it has one) to `slotSignature` of `dst`.
inline QMetaObject::Connection connectByName(QObject *src, const char *signalSignature, QObject *dst,
                                             const char *slotSignature)
{
    if (!src || !dst)
        return {};
    const int sig = src->metaObject()->indexOfSignal(signalSignature);
    const int slot = dst->metaObject()->indexOfMethod(slotSignature);
    if (sig < 0 || slot < 0)
        return {};
    return QMetaObject::connect(src, sig, dst, slot);
}

} // namespace lockdyn
