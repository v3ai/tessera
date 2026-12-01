// ReminderNotifier - posts a desktop notification (org.freedesktop.Notifications) when a
// reminder comes due while the app runs. The backend is swappable: a mock sink records the
// notifications instead (TESSERA_MOCK / screenshot mode / tests).
#pragma once

#include <QObject>
#include <QTimer>
#include <QVariantList>
#include <functional>
#include <QtQml/qqmlregistration.h>

#include "reminderstore.h"

class ReminderNotifier : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(ReminderStore *store READ store WRITE setStore NOTIFY storeChanged)
    Q_PROPERTY(bool running READ running WRITE setRunning NOTIFY runningChanged)
    Q_PROPERTY(int interval READ interval WRITE setInterval NOTIFY intervalChanged)
    Q_PROPERTY(QVariantList sent READ sent NOTIFY sentChanged)

public:
    // sink(summary, body, reminderId) -> delivered?
    using Sink = std::function<bool(const QString &, const QString &, const QString &)>;

    explicit ReminderNotifier(QObject *parent = nullptr);

    ReminderStore *store() const { return m_store; }
    void setStore(ReminderStore *s);
    bool running() const { return m_timer.isActive(); }
    void setRunning(bool r);
    int interval() const { return m_timer.interval(); }
    void setInterval(int ms);
    QVariantList sent() const { return m_sent; }

    void setSink(Sink sink) { m_sink = std::move(sink); m_customSink = true; }
    Q_INVOKABLE int check();                  // announce what is due now; returns how many

signals:
    void storeChanged();
    void runningChanged();
    void intervalChanged();
    void sentChanged();

private:
    bool deliver(const QString &summary, const QString &body, const QString &id);

    ReminderStore *m_store = nullptr;
    QTimer m_timer;
    Sink m_sink;
    bool m_customSink = false;
    QVariantList m_sent;
};
