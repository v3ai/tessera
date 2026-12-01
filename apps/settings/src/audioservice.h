// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QString>
#include <QTimer>
#include <QtQml/qqmlregistration.h>

#include <memory>

namespace settingsapp {

// The default output's volume, 0..1.
class AudioBackend : public QObject
{
    Q_OBJECT
public:
    using QObject::QObject;
    virtual bool available() const = 0;
    virtual qreal volume() const = 0;        // last known value
    virtual void setVolume(qreal v) = 0;
    virtual void refresh() = 0;              // re-read (asynchronously); emits changed() when it differs
Q_SIGNALS:
    void changed();
};

std::unique_ptr<AudioBackend> makeMockAudioBackend();
// wpctl (PipeWire) with pactl as a fallback; unavailable when neither exists.
std::unique_ptr<AudioBackend> makeSystemAudioBackend();

// Parsers, exposed for tests. Both return -1 when the text is not understood.
qreal parseWpctlVolume(const QString &out);   // "Volume: 0.70" / "Volume: 0.70 [MUTED]"
qreal parsePactlVolume(const QString &out);   // "Volume: front-left: 45875 /  70% / -9.29 dB, ..."

} // namespace settingsapp

// What the volume slider drives: the system volume the side keys change too.
// Writes are coalesced (a drag makes dozens of values per second); while `watching` the backend is
// re-read every 2 s so the slider follows the volume keys.
class AudioService : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool available READ available NOTIFY changed)
    Q_PROPERTY(qreal volume READ volume WRITE setVolume NOTIFY changed)
    Q_PROPERTY(bool watching READ watching WRITE setWatching NOTIFY watchingChanged)

public:
    explicit AudioService(QObject *parent = nullptr);
    explicit AudioService(std::unique_ptr<settingsapp::AudioBackend> backend, QObject *parent = nullptr);

    bool available() const { return m_b->available(); }
    qreal volume() const;
    void setVolume(qreal v);
    bool watching() const { return m_poll.isActive(); }
    void setWatching(bool on);

Q_SIGNALS:
    void changed();
    void watchingChanged();

private:
    void init();
    std::unique_ptr<settingsapp::AudioBackend> m_b;
    qreal m_shown = -1;   // what the slider set, until the write went out
    QTimer m_write;
    QTimer m_poll;
};
