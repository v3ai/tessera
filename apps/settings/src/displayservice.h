// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QString>
#include <QTimer>
#include <QtQml/qqmlregistration.h>

#include <memory>

namespace settingsapp {

class BacklightBackend : public QObject
{
    Q_OBJECT
public:
    using QObject::QObject;
    virtual bool available() const = 0;
    virtual int max() const = 0;
    virtual int raw() const = 0;
    virtual void setRaw(int value) = 0;
Q_SIGNALS:
    void changed();
};

std::unique_ptr<BacklightBackend> makeMockBacklight();
// sysfs for reading; logind (SetBrightness) for writing without root, sysfs write as a fallback.
// `sysfsRoot` is overridable for tests (a directory with <device>/brightness and max_brightness).
std::unique_ptr<BacklightBackend> makeSysfsBacklight(const QString &sysfsRoot = QStringLiteral("/sys/class/backlight"),
                                                     bool useLogind = true);

} // namespace settingsapp

// Screen brightness 0..1 (never fully dark: the floor is 3 %).
class DisplayService : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool available READ available NOTIFY changed)
    Q_PROPERTY(qreal brightness READ brightness WRITE setBrightness NOTIFY changed)
    Q_PROPERTY(bool watching READ watching WRITE setWatching NOTIFY watchingChanged)

public:
    explicit DisplayService(QObject *parent = nullptr);
    explicit DisplayService(std::unique_ptr<settingsapp::BacklightBackend> backend, QObject *parent = nullptr);

    bool available() const { return m_b->available(); }
    qreal brightness() const;
    void setBrightness(qreal v);
    // While true the backlight is re-read every 3 s (sysfs writes by the shell or auto-brightness raise no
    // inotify event), so the slider follows external changes.
    bool watching() const { return m_poll.isActive(); }
    void setWatching(bool on);

Q_SIGNALS:
    void changed();
    void watchingChanged();

private:
    void init();
    std::unique_ptr<settingsapp::BacklightBackend> m_b;
    qreal m_shown = -1;   // value the slider set, until the backend reports back
    QTimer m_write;
    QTimer m_poll;
    int m_lastRaw = -1;
};
