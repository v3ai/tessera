// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "telephonybackend.h"

#include <QAbstractListModel>
#include <QElapsedTimer>
#include <QTimer>
#include <QVector>
#include <QtQml/qqmlregistration.h>

// Live list of calls (ringing / dialing / active / held). Ended calls are removed.
// Roles: id, number, name, state, direction, startedAt, duration (s, ticks once a
// second while the call is active), held.
class CallModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("Telephony.calls")
    Q_PROPERTY(int count READ rowCount NOTIFY countChanged)

public:
    enum Role { IdRole = Qt::UserRole + 1, NumberRole, NameRole, StateRole, DirectionRole,
                StartedAtRole, DurationRole, HeldRole };
    Q_ENUM(Role)

    explicit CallModel(QObject *parent = nullptr);
    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    Q_INVOKABLE QVariantMap get(int row) const;
    int indexOf(const QString &id) const;
    CallInfo info(int row) const { return m_calls.at(row).info; }
    int durationOf(int row) const;

    void upsert(const CallInfo &call);
    void remove(const QString &id);
    void clear();
    // Tests: pretend `ms` more milliseconds have passed.
    void advanceClock(qint64 ms);

Q_SIGNALS:
    void countChanged();
    void durationTick(); // once a second while any call is active

private:
    struct Entry
    {
        CallInfo info;
        qint64 activeSinceMs = -1; // clock value when it became active; -1 = never
    };
    qint64 now() const { return m_clock.elapsed() + m_offsetMs; }
    void tick();
    QVector<Entry> m_calls;
    QElapsedTimer m_clock;
    qint64 m_offsetMs = 0;
    QTimer m_ticker;
};
