// SPDX-License-Identifier: GPL-3.0-or-later
#include "haptics.h"

#include "session.h"

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QHash>
#include <QJSEngine>

namespace {
struct HapticStep {
    double magnitude = 0; // 0..1
    uint durationMs = 0;
};

QDBusArgument &operator<<(QDBusArgument &arg, const HapticStep &s)
{
    arg.beginStructure();
    arg << s.magnitude << s.durationMs;
    arg.endStructure();
    return arg;
}

const QDBusArgument &operator>>(const QDBusArgument &arg, HapticStep &s)
{
    arg.beginStructure();
    arg >> s.magnitude >> s.durationMs;
    arg.endStructure();
    return arg;
}

using HapticPattern = QList<HapticStep>;

// Short, crisp patterns: phones with an eccentric-mass motor (FP4) cannot do
// sub-10ms clicks well, so keep pulses >= 8ms. Tune on device.
const QHash<QString, HapticPattern> &patterns()
{
    static const QHash<QString, HapticPattern> p = {
        {QStringLiteral("selection"), {{0.3, 8}}},
        {QStringLiteral("impact-light"), {{0.35, 10}}},
        {QStringLiteral("impact-medium"), {{0.6, 14}}},
        {QStringLiteral("impact-heavy"), {{1.0, 20}}},
        {QStringLiteral("impact-soft"), {{0.4, 18}}},
        {QStringLiteral("impact-rigid"), {{0.8, 8}}},
        {QStringLiteral("notification-success"), {{0.6, 12}, {0.0, 70}, {0.8, 14}}},
        {QStringLiteral("notification-warning"), {{0.8, 14}, {0.0, 90}, {0.5, 12}}},
        {QStringLiteral("notification-error"), {{0.8, 12}, {0.0, 50}, {0.8, 12}, {0.0, 50}, {1.0, 16}}},
        {QStringLiteral("long-press"), {{0.7, 16}}},
    };
    return p;
}

// Fallback feedbackd theme events when the Haptic interface is missing.
QString feedbackdEvent(const QString &event)
{
    if (event.startsWith(QLatin1String("notification-error")))
        return QStringLiteral("dialog-error");
    if (event.startsWith(QLatin1String("notification-warning")))
        return QStringLiteral("dialog-warning");
    if (event.startsWith(QLatin1String("notification")))
        return QStringLiteral("message-new-instant");
    return QStringLiteral("button-pressed");
}

const QString kService = QStringLiteral("org.sigxcpu.Feedback");
const QString kPath = QStringLiteral("/org/sigxcpu/Feedback");
const QString kAppId = QStringLiteral("org.tessera.Shell");
} // namespace

Q_DECLARE_METATYPE(HapticStep)

Haptics *Haptics::instance()
{
    static Haptics *h = new Haptics;
    return h;
}

Haptics *Haptics::create(QQmlEngine *, QJSEngine *)
{
    auto *h = instance();
    QJSEngine::setObjectOwnership(h, QJSEngine::CppOwnership);
    return h;
}

Haptics::Haptics(QObject *parent)
    : QObject(parent)
{
    qDBusRegisterMetaType<HapticStep>();
    qDBusRegisterMetaType<HapticPattern>();
}

void Haptics::setEnabled(bool on)
{
    if (m_enabled == on)
        return;
    m_enabled = on;
    Q_EMIT enabledChanged();
}

void Haptics::setBackend(QObject *backend)
{
    if (m_backend == backend)
        return;
    m_backend = backend;
    Q_EMIT backendChanged();
}

void Haptics::selection()
{
    trigger(QStringLiteral("selection"));
}

void Haptics::impact(int style)
{
    static const char *const names[] = {"light", "medium", "heavy", "soft", "rigid"};
    if (style < Light || style > Rigid)
        style = Medium;
    trigger(QStringLiteral("impact-") + QLatin1String(names[style]));
}

void Haptics::notification(int type)
{
    static const char *const names[] = {"success", "warning", "error"};
    if (type < Success || type > Error)
        type = Success;
    trigger(QStringLiteral("notification-") + QLatin1String(names[type]));
}

void Haptics::trigger(const QString &event)
{
    if (!m_enabled)
        return;
    m_lastEvent = event;
    ++m_eventCount;
    Q_EMIT triggered(event);

    if (m_backend) {
        QMetaObject::invokeMethod(m_backend, "trigger", Q_ARG(QVariant, event));
        return;
    }
    if (!Session::instance()->mock())
        sendToFeedbackd(event);
}

void Haptics::sendToFeedbackd(const QString &event)
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected())
        return;

    if (!m_vibrateUnsupported && patterns().contains(event)) {
        QDBusMessage msg = QDBusMessage::createMethodCall(kService, kPath, QStringLiteral("org.sigxcpu.Feedback.Haptic"),
                                                          QStringLiteral("Vibrate"));
        msg << kAppId << QVariant::fromValue(patterns().value(event));
        auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(msg), this);
        connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, event](QDBusPendingCallWatcher *w) {
            w->deleteLater();
            if (w->isError()) {
                // Older feedbackd: no Haptic interface. Use theme events from now on.
                m_vibrateUnsupported = true;
                sendToFeedbackd(event);
            }
        });
        return;
    }

    QDBusMessage msg = QDBusMessage::createMethodCall(kService, kPath, kService, QStringLiteral("TriggerFeedback"));
    msg << kAppId << feedbackdEvent(event) << QVariantMap() << int(-1);
    bus.asyncCall(msg);
}
