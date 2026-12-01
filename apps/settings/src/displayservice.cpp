// SPDX-License-Identifier: GPL-3.0-or-later
#include "displayservice.h"

#include "common.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QFileSystemWatcher>
#include <algorithm>

using namespace settingsapp;

namespace {

class MockBacklight : public BacklightBackend
{
public:
    bool available() const override { return true; }
    int max() const override { return 255; }
    int raw() const override { return m_raw; }
    void setRaw(int v) override
    {
        m_raw = std::clamp(v, 0, 255);
        Q_EMIT changed();
    }

private:
    int m_raw = 153; // 60 %
};

class SysfsBacklight : public BacklightBackend
{
public:
    SysfsBacklight(const QString &root, bool logind)
        : m_logind(logind)
    {
        // Prefer a "firmware"-independent panel device: the first entry that has both files.
        const QDir d(root);
        for (const QString &name : d.entryList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name)) {
            QFile mx(d.filePath(name + QStringLiteral("/max_brightness")));
            if (mx.open(QIODevice::ReadOnly) && QFile::exists(d.filePath(name + QStringLiteral("/brightness")))) {
                m_name = name;
                m_dir = d.filePath(name);
                m_max = mx.readAll().trimmed().toInt();
                break;
            }
        }
        if (available()) {
            m_watch.addPath(m_dir + QStringLiteral("/brightness"));
            connect(&m_watch, &QFileSystemWatcher::fileChanged, this, [this] {
                if (!m_watch.files().contains(m_dir + QStringLiteral("/brightness")))
                    m_watch.addPath(m_dir + QStringLiteral("/brightness"));
                Q_EMIT changed();
            });
        }
    }
    bool available() const override { return m_max > 0; }
    int max() const override { return m_max; }
    int raw() const override
    {
        QFile f(m_dir + QStringLiteral("/brightness"));
        return f.open(QIODevice::ReadOnly) ? f.readAll().trimmed().toInt() : 0;
    }
    void setRaw(int v) override
    {
        v = std::clamp(v, 0, m_max);
        if (m_logind) {
            QDBusMessage m = QDBusMessage::createMethodCall(
                QStringLiteral("org.freedesktop.login1"), QStringLiteral("/org/freedesktop/login1/session/auto"),
                QStringLiteral("org.freedesktop.login1.Session"), QStringLiteral("SetBrightness"));
            m << QStringLiteral("backlight") << m_name << uint(v);
            if (QDBusConnection::systemBus().isConnected()) {
                auto *w = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(m), this);
                connect(w, &QDBusPendingCallWatcher::finished, this, [this, w, v] {
                    w->deleteLater();
                    if (w->isError()) {
                        qWarning().noquote() << "logind SetBrightness failed:" << w->error().message() << "- writing sysfs directly";
                        writeSysfs(v);
                    } else {
                        Q_EMIT changed();
                    }
                });
                return;
            }
        }
        writeSysfs(v);
    }

private:
    void writeSysfs(int v)
    {
        QFile f(m_dir + QStringLiteral("/brightness")); // works when udev gave the user write access
        if (f.open(QIODevice::WriteOnly))
            f.write(QByteArray::number(v));
        else
            qWarning().noquote() << "cannot write" << f.fileName() << f.errorString();
        Q_EMIT changed();
    }

    bool m_logind;
    QString m_name;
    QString m_dir;
    int m_max = 0;
    QFileSystemWatcher m_watch;
};

constexpr qreal kFloor = 0.03;

} // namespace

namespace settingsapp {
std::unique_ptr<BacklightBackend> makeMockBacklight() { return std::make_unique<MockBacklight>(); }
std::unique_ptr<BacklightBackend> makeSysfsBacklight(const QString &root, bool logind)
{
    return std::make_unique<SysfsBacklight>(root, logind);
}
} // namespace settingsapp

DisplayService::DisplayService(QObject *parent)
    : QObject(parent)
    , m_b(mockMode() ? makeMockBacklight() : makeSysfsBacklight())
{
    init();
}

DisplayService::DisplayService(std::unique_ptr<BacklightBackend> backend, QObject *parent)
    : QObject(parent)
    , m_b(std::move(backend))
{
    init();
}

void DisplayService::init()
{
    m_b->setParent(this);
    connect(m_b.get(), &BacklightBackend::changed, this, [this] {
        if (!m_write.isActive())
            m_shown = -1;
        Q_EMIT changed();
    });
    // Writes are coalesced: a finger drag produces dozens of values per second.
    m_write.setSingleShot(true);
    m_write.setInterval(60);
    connect(&m_write, &QTimer::timeout, this, [this] {
        if (m_shown >= 0) {
            const qreal v = m_shown;
            m_shown = -1;          // the backend now holds it; external changes show through again
            m_b->setRaw(qRound(v * m_b->max()));
            m_lastRaw = qRound(v * m_b->max());
        }
    });
    m_poll.setInterval(3000);
    connect(&m_poll, &QTimer::timeout, this, [this] {
        if (m_write.isActive())
            return;
        const int r = m_b->raw();
        if (r != m_lastRaw) {
            m_lastRaw = r;
            Q_EMIT changed();
        }
    });
}

qreal DisplayService::brightness() const
{
    if (m_shown >= 0)
        return m_shown;
    if (m_b->max() <= 0)
        return 0.5;
    return std::clamp(qreal(m_b->raw()) / m_b->max(), 0.0, 1.0);
}

void DisplayService::setBrightness(qreal v)
{
    v = std::clamp(v, kFloor, 1.0);
    m_shown = v;
    Q_EMIT changed();
    if (!m_write.isActive())
        m_write.start();
}

void DisplayService::setWatching(bool on)
{
    if (on == m_poll.isActive())
        return;
    if (on) {
        m_lastRaw = m_b->raw();
        m_poll.start();
    } else {
        m_poll.stop();
    }
    Q_EMIT watchingChanged();
}
