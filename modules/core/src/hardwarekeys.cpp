// SPDX-License-Identifier: GPL-3.0-or-later
#include "hardwarekeys.h"

#include <QGuiApplication>
#include <QJSEngine>
#include <QKeyEvent>
#include <QLoggingCategory>
#include <QWindow>

// Device bring-up: QT_LOGGING_RULES="tessera.keys.debug=true" logs every key.
Q_LOGGING_CATEGORY(lcKeys, "tessera.keys", QtWarningMsg)

HardwareKeys *HardwareKeys::instance()
{
    static HardwareKeys *k = new HardwareKeys;
    return k;
}

HardwareKeys *HardwareKeys::create(QQmlEngine *, QJSEngine *)
{
    auto *k = instance();
    QJSEngine::setObjectOwnership(k, QJSEngine::CppOwnership);
    return k;
}

HardwareKeys::HardwareKeys(QObject *parent)
    : QObject(parent)
{
    const QByteArray dev = qgetenv("TESSERA_DEV_KEYS");
    if (!dev.isEmpty())
        m_devKeys = dev != "0";
    else
        m_devKeys = QGuiApplication::platformName() == QLatin1String("wayland")
            || QGuiApplication::platformName() == QLatin1String("xcb");
    m_longTimer.setSingleShot(true);
    connect(&m_longTimer, &QTimer::timeout, this, [this] {
        if (m_powerHeld && !m_comboActive) {
            m_longFired = true;
            Q_EMIT powerLongPress();
        }
    });
    m_comboTimer.setSingleShot(true);
    connect(&m_comboTimer, &QTimer::timeout, this, [this] {
        if (m_powerHeld && m_volUpHeld) {
            m_longFired = true;
            Q_EMIT powerVolumeUpLongPress();
        }
    });
}

void HardwareKeys::install()
{
    if (m_installed || !qApp)
        return;
    qApp->installEventFilter(this);
    m_installed = true;
}

void HardwareKeys::setLongPressMs(int ms)
{
    if (m_longPressMs == ms)
        return;
    m_longPressMs = ms;
    Q_EMIT longPressMsChanged();
}

void HardwareKeys::setDevKeys(bool on)
{
    if (m_devKeys == on)
        return;
    m_devKeys = on;
    Q_EMIT devKeysChanged();
}

QString HardwareKeys::keyName(int qtKey) const
{
    switch (qtKey) {
    case Qt::Key_PowerOff:
    case Qt::Key_PowerDown:
        return QStringLiteral("power");
    case Qt::Key_VolumeUp:
        return QStringLiteral("volumeUp");
    case Qt::Key_VolumeDown:
        return QStringLiteral("volumeDown");
    case Qt::Key_HomePage:
        return QStringLiteral("home");
    default:
        break;
    }
    if (m_devKeys) {
        switch (qtKey) {
        case Qt::Key_F1:
            return QStringLiteral("power");
        case Qt::Key_F2:
            return QStringLiteral("volumeDown");
        case Qt::Key_F3:
            return QStringLiteral("volumeUp");
        case Qt::Key_F4:
        case Qt::Key_Super_L:
        case Qt::Key_Super_R:
        case Qt::Key_Meta:
            return QStringLiteral("home");
        default:
            break;
        }
    }
    return {};
}

bool HardwareKeys::eventFilter(QObject *watched, QEvent *event)
{
    if ((event->type() == QEvent::KeyPress || event->type() == QEvent::KeyRelease) && qobject_cast<QWindow *>(watched)) {
        auto *ke = static_cast<QKeyEvent *>(event);
        const QString name = keyName(ke->key());
        qCDebug(lcKeys, "key 0x%x native %u %s%s -> %s", ke->key(), ke->nativeScanCode(),
                event->type() == QEvent::KeyPress ? "press" : "release", ke->isAutoRepeat() ? " (repeat)" : "",
                name.isEmpty() ? "(passed through)" : qPrintable(name));
        if (!name.isEmpty()) {
            handle(name, event->type() == QEvent::KeyPress, ke->isAutoRepeat());
            return true;
        }
    }
    return QObject::eventFilter(watched, event);
}

void HardwareKeys::simulate(const QString &key, bool pressed)
{
    handle(key, pressed, false);
}

void HardwareKeys::click(const QString &key)
{
    handle(key, true, false);
    handle(key, false, false);
}

void HardwareKeys::handle(const QString &key, bool pressed, bool autoRepeat)
{
    if (!autoRepeat)
        Q_EMIT keyEvent(key, pressed);
    if (key == QLatin1String("power")) {
        if (autoRepeat)
            return;
        if (pressed) {
            m_powerHeld = true;
            m_longFired = false;
            m_comboActive = m_volUpHeld;
            if (m_comboActive)
                m_comboTimer.start(m_longPressMs);
            else
                m_longTimer.start(m_longPressMs);
            Q_EMIT powerHeldChanged();
            Q_EMIT powerPressed();
        } else if (m_powerHeld) {
            m_powerHeld = false;
            m_longTimer.stop();
            m_comboTimer.stop();
            Q_EMIT powerHeldChanged();
            Q_EMIT powerReleased();
            const bool combo = m_comboActive;
            m_comboActive = false;
            if (!m_longFired && !combo)
                Q_EMIT powerShortPress();
        }
    } else if (key == QLatin1String("volumeUp")) {
        if (!pressed) {
            if (autoRepeat)
                return; // X11 sends release + press pairs while a key repeats: the key is still down
            m_volUpHeld = false;
            m_comboTimer.stop();
            return;
        }
        if (autoRepeat) {
            if (!m_comboActive)
                Q_EMIT volumeUp();
            return;
        }
        m_volUpHeld = true;
        if (m_powerHeld) {
            // Power + volume up: the power menu combo. Cancels a pending power long press.
            m_comboActive = true;
            m_longTimer.stop();
            // Also after the plain long press fired (Vera is up): adding volume up still reaches the menu.
            m_comboTimer.start(m_longPressMs);
            return;
        }
        Q_EMIT volumeUp();
    } else if (key == QLatin1String("volumeDown")) {
        if (pressed)
            Q_EMIT volumeDown();
    } else if (key == QLatin1String("home")) {
        if (pressed && !autoRepeat)
            Q_EMIT homePressed();
    }
}
