// VoiceIntents: what the user said -> what Vera should do. Pure text processing (no services):
// English phrasings with filler words ("hey vera, could you please ..."), spoken numbers ("twenty
// five minutes"), common speech-to-text slips ("blue tooth", "wi fi", "flash light", "turn of")
// and fuzzy name matching (similarity()). The result is a map:
//
//   intent  "open" "call" "text" "timer" "timer.cancel" "timer.status" "alarm" "alarm.cancel" "toggle"
//           "toggle.status" "level" "time" "date" "day" "battery" "weather" "camera" "media" "search"
//           "home" "lock" "help" "chat" "cancel" "unknown"
//   plus the slots of that intent (app, contact, number, message, rest, seconds, hour, minute, ampm,
//   ambiguous, target, on, toggle, mode, value, action, query, kind, what, label) and `missing`
//   ("contact" "message" "duration" "time") when the assistant must ask a follow-up question.
#pragma once

#include <QObject>
#include <QString>
#include <QStringList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

class VoiceIntents : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    explicit VoiceIntents(QObject *parent = nullptr);
    static VoiceIntents *instance();
    static VoiceIntents *create(QQmlEngine *, QJSEngine *);

    Q_INVOKABLE QVariantMap parse(const QString &text) const;
    // The answer to a follow-up question: kind "contact" | "message" | "duration" | "time".
    // Returns {ok, ...slots} (same slot names as parse()).
    Q_INVOKABLE QVariantMap parseAnswer(const QString &kind, const QString &text) const;
    // Lower-case, punctuation and fillers removed, spoken numbers as digits, speech slips fixed.
    Q_INVOKABLE QString normalize(const QString &text) const;
    // 0..1: how alike two names sound / look ("calender" ~ "calendar", "fone" ~ "phone").
    Q_INVOKABLE qreal similarity(const QString &a, const QString &b) const;
    // Best match of `query` among `candidates` (a candidate may list alternatives separated by '|'):
    // {index, score}; index -1 when nothing reaches `threshold`.
    Q_INVOKABLE QVariantMap bestMatch(const QString &query, const QStringList &candidates, qreal threshold = 0.78) const;

    // "turn off bluetooth and then turn on wifi": the intents in order (at most 3) when every part is a
    // known request; otherwise one entry, with `partial` set when a later part was not understood.
    Q_INVOKABLE QVariantList parseCompound(const QString &text) const;

    // Seconds of "5 minutes", "an hour and a half", "half an hour"; 0 when there is no duration.
    static int parseDuration(const QString &normalized, bool bareMinutes = false);
    // {hour 0-23 (1-12 when `ambiguous`), minute, ampm, ambiguous}; empty map when no time.
    static QVariantMap parseTime(const QString &normalized, bool preferMorning = false);
};
