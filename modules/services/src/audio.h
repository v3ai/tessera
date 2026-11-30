// SPDX-License-Identifier: GPL-3.0-or-later
// STUB (services module): mock values only. Keep the property names; replace
// MEMBER with READ/WRITE backed by the real backend when Session.mock is false.
#pragma once

#include <QObject>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

// Output volume (real backend: PipeWire via wpctl/pactl or libpulse). Hardware volume keys are wired here.
// Registered in Registry as "Audio".
class Audio : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString backend READ backend CONSTANT)
    Q_PROPERTY(qreal volume MEMBER m_volume NOTIFY volumeChanged) // 0..1
    Q_PROPERTY(bool muted MEMBER m_muted NOTIFY mutedChanged)
    Q_PROPERTY(bool silentMode MEMBER m_silentMode NOTIFY silentModeChanged) // ringer silenced
    Q_PROPERTY(QString outputName MEMBER m_outputName NOTIFY outputNameChanged)
    Q_PROPERTY(qreal step MEMBER m_step NOTIFY stepChanged) // volume key step

public:
    static Audio *instance();
    static Audio *create(QQmlEngine *, QJSEngine *);
    // "mock" or the real backend in use (e.g. "upower").
    QString backend() const { return m_backend; }
    // Raise by `step` (also called on the hardware key).
    Q_INVOKABLE void volumeUp();
    // Lower by `step` (also called on the hardware key).
    Q_INVOKABLE void volumeDown();

Q_SIGNALS:
    void volumeChanged();
    void mutedChanged();
    void silentModeChanged();
    void outputNameChanged();
    void stepChanged();

private:
    explicit Audio(QObject *parent = nullptr);
    QString m_backend = QStringLiteral("mock");
    qreal m_volume;
    bool m_muted;
    bool m_silentMode;
    QString m_outputName;
    qreal m_step;
};
