#pragma once
#include <QSortFilterProxyModel>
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

private:
    void seedMock();
    qint64 m_nextId = 1;
    void loaded() override;
};

// The same list, optionally only the missed calls. Rows keep their source indexes for removeAt().
class CallLogFilter : public QSortFilterProxyModel
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(CallLog *source READ source WRITE setSource NOTIFY sourceChanged)
    Q_PROPERTY(bool missedOnly READ missedOnly WRITE setMissedOnly NOTIFY missedOnlyChanged)
    Q_PROPERTY(int count READ count NOTIFY countChanged)
public:
    explicit CallLogFilter(QObject *parent = nullptr);
    CallLog *source() const { return m_source; }
    void setSource(CallLog *s);
    bool missedOnly() const { return m_missedOnly; }
    void setMissedOnly(bool on);
    int count() const { return rowCount(); }

    Q_INVOKABLE QVariantMap get(int row) const;
    Q_INVOKABLE void removeAt(int row);

signals:
    void sourceChanged();
    void missedOnlyChanged();
    void countChanged();

protected:
    bool filterAcceptsRow(int row, const QModelIndex &parent) const override;

private:
    CallLog *m_source = nullptr;
    bool m_missedOnly = false;
};
