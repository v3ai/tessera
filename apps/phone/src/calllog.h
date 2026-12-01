#pragma once
#include <QAbstractListModel>
#include <QPointer>
#include <QtQml/qqmlregistration.h>

#include "maplistmodel.h"

// The recent calls, newest first. Roles: id, number, name, direction ("out" | "in" | "missed"),
// time (ms since epoch), duration (seconds, 0 when not answered).
// Persisted as recents.json below the app data dir; in mock mode (TESSERA_MOCK) it is memory only
// and starts with a deterministic list, unless `storagePath` is set explicitly.
class CallLog : public MapListModel
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(int missedCount READ missedCount NOTIFY countChanged)
public:
    explicit CallLog(QObject *parent = nullptr);

    int missedCount() const;
    Q_INVOKABLE void add(const QString &number, const QString &name, const QString &direction,
                         int duration = 0, qint64 time = 0);
    // Calls with this number (digits compared from the right), newest first.
    Q_INVOKABLE QVariantList forNumber(const QString &number) const;
    Q_INVOKABLE void removeNumber(const QString &number);
    // Rows are addressed by their stable id: row indexes shift when calls come and go.
    Q_INVOKABLE void removeId(qint64 id);
    Q_INVOKABLE void removeIds(const QVariantList &ids);
    Q_INVOKABLE QVariantMap getById(qint64 id) const;
    // The most recent outgoing number, "" when there is none (keypad recall).
    Q_INVOKABLE QString lastOutgoing() const;
    static constexpr int kMaxRows = 500;

private:
    void seedMock();
    qint64 m_nextId = 1;
    void loaded() override;
};

// The Recents list: the call log with adjacent calls coalesced. Calls next to each other (in
// time order) with the same number, the same kind (missed vs not) and on the same day form one
// row showing the newest time and the count. `missedOnly` keeps only the missed rows (groups are
// formed over the whole log, so a row is the same in both views).
// Roles: key (stable: the id of the group's oldest call), id (newest call), ids, number, name,
// direction (of the newest call), missed, time (newest), count, calls (the group's call maps,
// newest first). Rows are inserted / removed / changed incrementally, never reset, so the list
// can animate them.
class RecentsModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(CallLog *source READ source WRITE setSource NOTIFY sourceChanged)
    Q_PROPERTY(bool missedOnly READ missedOnly WRITE setMissedOnly NOTIFY missedOnlyChanged)
    Q_PROPERTY(int count READ count NOTIFY countChanged)
public:
    explicit RecentsModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    CallLog *source() const { return m_source; }
    void setSource(CallLog *s);
    bool missedOnly() const { return m_missedOnly; }
    void setMissedOnly(bool on);
    int count() const { return int(m_groups.size()); }

    Q_INVOKABLE QVariantMap get(int row) const;
    // Row of the group with this key, -1 when gone.
    Q_INVOKABLE int rowOfKey(qint64 key) const;
    // Delete every call of the row.
    Q_INVOKABLE void removeAt(int row);
    Q_INVOKABLE void removeKey(qint64 key);

signals:
    void sourceChanged();
    void missedOnlyChanged();
    void countChanged();

private:
    struct Group {
        qint64 key = 0;
        QVariantList calls;   // newest first
        bool missed = false;
    };
    QList<Group> build() const;
    void sync();
    QVariantMap toMap(const Group &g) const;
    QPointer<CallLog> m_source;
    bool m_missedOnly = false;
    QList<Group> m_groups;
};
