// SPDX-License-Identifier: GPL-3.0-or-later
#include "kbdictation.h"

#include "registry.h"

#include <QMetaMethod>
#include <QRegularExpression>

namespace {
const QString kRegistryName = QStringLiteral("VoiceEngine");
}

KbDictation::KbDictation(QObject *parent)
    : QObject(parent)
{
    m_hintTimer.setSingleShot(true);
    connect(&m_hintTimer, &QTimer::timeout, this, [this] {
        if (!m_listening)
            setHint(QString(), false);
    });
    connect(Registry::instance(), &Registry::changed, this, &KbDictation::followRegistry);
    followRegistry();
}

void KbDictation::setVoice(QObject *voice)
{
    m_pinned = voice != nullptr;
    if (!m_pinned) {
        followRegistry();
        return;
    }
    attach(voice);
}

void KbDictation::followRegistry()
{
    if (!m_pinned)
        attach(Registry::instance()->object(kRegistryName));
}

void KbDictation::attach(QObject *voice)
{
    if (voice == m_voice)
        return;
    const bool wasAvailable = available();
    if (m_voice) {
        if (m_listening)
            invoke(m_voice, "cancel");
        disconnect(m_voice, nullptr, this, nullptr);
    }
    m_voice = voice;
    if (voice) {
        // String-based: the engine's class is not known here (and may be a QML object).
        const QMetaObject *mo = voice->metaObject();
        auto hook = [&](const char *signal, const char *slot) {
            if (mo->indexOfSignal(QMetaObject::normalizedSignature(signal + 1).constData()) >= 0)
                connect(voice, signal, this, slot);
        };
        hook(SIGNAL(partialResult(QString)), SLOT(onPartial(QString)));
        hook(SIGNAL(finalResult(QString)), SLOT(onFinal(QString)));
        hook(SIGNAL(errorOccurred(QString)), SLOT(onError(QString)));
        hook(SIGNAL(availableChanged()), SLOT(onVoiceAvailableChanged()));
        hook(SIGNAL(stateChanged()), SLOT(onVoiceStateChanged()));
    }
    setListening(false);
    emit voiceChanged();
    if (wasAvailable != available())
        emit availableChanged();
    emit stateChanged();
}

bool KbDictation::available() const
{
    return m_voice && m_voice->property("available").toBool();
}

QString KbDictation::state() const
{
    if (m_listening)
        return QStringLiteral("listening");
    return available() ? QStringLiteral("idle") : QStringLiteral("unavailable");
}

void KbDictation::setHintMs(int ms)
{
    if (ms == m_hintMs)
        return;
    m_hintMs = ms;
    emit hintMsChanged();
}

void KbDictation::toggle()
{
    if (m_listening) {
        // The final result follows (at once for the mock engine, after a flush for a real one).
        invoke(m_voice, "stopListening");
        return;
    }
    if (!available()) {
        const QString why = m_voice ? m_voice->property("errorString").toString() : QString();
        setHint(why.isEmpty() ? tr("Dictation is not available") : why, true);
        emit feedback(QStringLiteral("error"));
        return;
    }
    const QString source = QStringLiteral("dictation");
    setListening(true);
    setHint(tr("Listening"), false);
    emit feedback(QStringLiteral("selection"));
    if (!invoke(m_voice, "startListening", &source)) {
        setListening(false);
        setHint(tr("Dictation is not available"), true);
        emit feedback(QStringLiteral("error"));
    }
}

void KbDictation::cancel()
{
    if (!m_listening)
        return;
    setListening(false);
    invoke(m_voice, "cancel");
    setHint(QString(), false);
}

void KbDictation::onPartial(const QString &text)
{
    if (m_listening && !text.trimmed().isEmpty())
        setHint(normalized(text.trimmed()), false);
}

void KbDictation::onFinal(const QString &text)
{
    if (!m_listening)
        return; // someone else's request (the assistant shares the engine)
    setListening(false);
    setHint(QString(), false);
    const QString t = normalized(text.trimmed());
    if (!t.isEmpty())
        emit textReady(t);
}

void KbDictation::onError(const QString &message)
{
    if (!m_listening)
        return;
    setListening(false);
    setHint(message.isEmpty() ? tr("Dictation is not available") : message, true);
    emit feedback(QStringLiteral("error"));
}

void KbDictation::onVoiceAvailableChanged()
{
    emit availableChanged();
    emit stateChanged();
}

void KbDictation::onVoiceStateChanged()
{
    if (!m_listening)
        return;
    // The engine announces "idle" right before its final result: look again once the
    // current emission is over. Still listening then means someone else cancelled the
    // engine (the assistant opened): stop waiting for a result that will not come.
    QTimer::singleShot(0, this, [this] {
        if (m_listening && m_voice && m_voice->property("state").toString() != QLatin1String("listening")) {
            setListening(false);
            setHint(QString(), false);
        }
    });
}

void KbDictation::setListening(bool on)
{
    if (on == m_listening)
        return;
    m_listening = on;
    emit listeningChanged();
    emit stateChanged();
}

void KbDictation::setHint(const QString &hint, bool transient)
{
    if (transient)
        m_hintTimer.start(m_hintMs);
    else
        m_hintTimer.stop();
    if (hint == m_hint)
        return;
    m_hint = hint;
    emit hintChanged();
}

QString KbDictation::normalized(const QString &raw)
{
    QString t = raw.simplified();
    if (t.isEmpty() || t != t.toUpper())
        return t;
    t = t.toLower();
    static const QRegularExpression loneI(QStringLiteral("\\bi\\b"));
    t.replace(loneI, QStringLiteral("I"));
    return t;
}

bool KbDictation::invoke(QObject *target, const char *method, const QString *arg)
{
    if (!target)
        return false;
    // Works for C++ slots taking QString and for QML functions (typed or untyped).
    const QMetaObject *mo = target->metaObject();
    const QByteArray name(method);
    for (int i = 0; i < mo->methodCount(); ++i) {
        const QMetaMethod m = mo->method(i);
        if (m.name() != name || m.parameterCount() != (arg ? 1 : 0))
            continue;
        if (!arg)
            return m.invoke(target, Qt::DirectConnection);
        if (m.parameterMetaType(0) == QMetaType::fromType<QString>())
            return m.invoke(target, Qt::DirectConnection, Q_ARG(QString, *arg));
        if (m.parameterMetaType(0) == QMetaType::fromType<QVariant>())
            return m.invoke(target, Qt::DirectConnection, Q_ARG(QVariant, QVariant(*arg)));
    }
    return false;
}
