// SPDX-License-Identifier: GPL-3.0-or-later
#include "kithaptics.h"

#include "kitsettings.h"

#include <QCoreApplication>
#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusPendingCallWatcher>
#include <QHash>

namespace {
struct Pulse {
    double magnitude = 0; // 0..1
    uint durationMs = 0;
};
using Pattern = QList<Pulse>;

QDBusArgument &operator<<(QDBusArgument &arg, const Pulse &p)
{
    arg.beginStructure();
    arg << p.magnitude << p.durationMs;
    arg.endStructure();
    return arg;
}

const QDBusArgument &operator>>(const QDBusArgument &arg, Pulse &p)
{
    arg.beginStructure();
    arg >> p.magnitude >> p.durationMs;
    arg.endStructure();
    return arg;
}

// Pulses stay >= 8 ms: the phone's eccentric-mass motor cannot do shorter ones.
const QHash<QString, Pattern> &patterns()
{
    static const QHash<QString, Pattern> p = {
        {QStringLiteral("selection"), {{0.3, 8}}},
        {QStringLiteral("impact-light"), {{0.35, 10}}},
        {QStringLiteral("impact-medium"), {{0.6, 14}}},
        {QStringLiteral("impact-heavy"), {{1.0, 20}}},
        {QStringLiteral("impact-soft"), {{0.4, 18}}},
        {QStringLiteral("impact-rigid"), {{0.8, 8}}},
        // Success: two pulses, the second stronger. Warning: two, the second weaker. Error: four.
        {QStringLiteral("notification-success"), {{0.6, 12}, {0.0, 70}, {0.85, 14}}},
        {QStringLiteral("notification-warning"), {{0.85, 14}, {0.0, 90}, {0.5, 12}}},
        {QStringLiteral("notification-error"), {{0.75, 12}, {0.0, 50}, {0.75, 12}, {0.0, 50}, {1.0, 18}, {0.0, 60}, {0.5, 10}}},
    };
    return p;
}

QString themeEvent(const QString &event)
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
} // namespace

Q_DECLARE_METATYPE(Pulse)

KitHaptics::KitHaptics(QObject *parent)
    : QObject(parent)
{
    qDBusRegisterMetaType<Pulse>();
    qDBusRegisterMetaType<Pattern>();
    m_clock.start();
    m_mock = qEnvironmentVariable("TESSERA_MOCK") == QLatin1String("1") || qEnvironmentVariableIsSet("TESSERA_APP_SHOT")
        || QCoreApplication::applicationName().isEmpty();
}

void KitHaptics::setEnabled(bool on)
{
    if (m_enabled == on)
        return;
    m_enabled = on;
    Q_EMIT enabledChanged();
}

void KitHaptics::selection(QObject *source)
{
    if (!m_enabled || !KitSettings::systemHaptics())
        return;
    if (!m_clock.isValid())
        m_clock.start();
    const qint64 now = m_clock.elapsed();
    auto it = m_lastSelection.find(source);
    if (it != m_lastSelection.end() && now - it.value() < selectionInterval)
        return;
    if (m_lastSelection.size() > 64) // forget stale sources (destroyed controls)
        m_lastSelection.clear();
    m_lastSelection.insert(source, now);
    // A control passing itself has its own budget; anonymous ticks also wait 35 ms after any
    // haptic (motion spec 6.4).
    emitEvent(QStringLiteral("selection"), source != nullptr);
}

void KitHaptics::impact(int style)
{
    static const char *const names[] = {"light", "medium", "heavy", "soft", "rigid"};
    if (style < Light || style > Rigid)
        style = Medium;
    trigger(QStringLiteral("impact-") + QLatin1String(names[style]));
}

void KitHaptics::notification(int type)
{
    static const char *const names[] = {"success", "warning", "error"};
    if (type < Success || type > Error)
        type = Success;
    trigger(QStringLiteral("notification-") + QLatin1String(names[type]));
}

void KitHaptics::reset()
{
    m_lastAny = -1;
    m_lastImpact.clear();
    m_count = 0;
    m_lastEvent.clear();
    m_lastSelection.clear();
    Q_EMIT triggered(QString());
}

void KitHaptics::trigger(const QString &eventName)
{
    emitEvent(eventName, false);
}

void KitHaptics::emitEvent(const QString &eventName, bool sourcedSelection)
{
    // Settings > Sounds & Haptics > System Haptics (settings.json sound.haptics) silences every app.
    if (!m_enabled || !KitSettings::systemHaptics())
        return;
    const QString event = eventName == QLatin1String("long-press") ? QStringLiteral("impact-medium") : eventName;
    // Rate limits (motion spec 6.4): a selection tick within 35 ms of the previous haptic and an
    // impact within 50 ms of the previous impact of the same style are dropped (fast wheel
    // spins, repeated threshold crossings). Notifications always play. Selection ticks of a
    // control that passed itself were limited per source in selection() already.
    const qint64 now = m_clock.elapsed();
    if (event == QLatin1String("selection")) {
        if (!sourcedSelection && m_lastAny >= 0 && now - m_lastAny < selectionInterval)
            return;
    } else if (event.startsWith(QLatin1String("impact-"))) {
        const qint64 last = m_lastImpact.value(event, -1);
        if (last >= 0 && now - last < 50)
            return;
        m_lastImpact.insert(event, now);
    }
    m_lastAny = now;
    m_lastEvent = event;
    ++m_count;
    Q_EMIT triggered(event);
    if (!m_mock)
        sendToFeedbackd(event);
}

void KitHaptics::sendToFeedbackd(const QString &event)
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected())
        return;
    const QString appId = QCoreApplication::applicationName();

    if (!m_vibrateUnsupported && patterns().contains(event)) {
        QDBusMessage msg = QDBusMessage::createMethodCall(kService, kPath, QStringLiteral("org.sigxcpu.Feedback.Haptic"),
                                                          QStringLiteral("Vibrate"));
        msg << appId << QVariant::fromValue(patterns().value(event));
        auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(msg), this);
        connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, event](QDBusPendingCallWatcher *w) {
            w->deleteLater();
            if (w->isError()) { // feedbackd without the Haptic interface: use theme events
                m_vibrateUnsupported = true;
                sendToFeedbackd(event);
            }
        });
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(kService, kPath, kService, QStringLiteral("TriggerFeedback"));
    msg << appId << themeEvent(event) << QVariantMap() << int(-1);
    bus.asyncCall(msg);
}
