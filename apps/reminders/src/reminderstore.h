// ReminderStore - reminders and lists, persisted as JSON under
// $XDG_DATA_HOME/tessera/reminders/reminders.json. Memory-only (seeded) in mock mode.
#pragma once

#include <QDateTime>
#include <QObject>
#include <QString>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class ReminderStore : public QObject
{
    Q_OBJECT
    QML_NAMED_ELEMENT(Reminders)
    QML_SINGLETON
    Q_PROPERTY(int revision READ revision NOTIFY changed)
    Q_PROPERTY(QVariantList lists READ lists NOTIFY changed)
    Q_PROPERTY(QVariantMap counts READ counts NOTIFY changed)           // {today, scheduled, all, flagged, completed}
    Q_PROPERTY(QVariantMap openCounts READ openCounts NOTIFY changed)   // list id -> open reminders
    Q_PROPERTY(QString path READ path NOTIFY changed)
    Q_PROPERTY(bool mock READ isMock CONSTANT)

public:
    // The QML singleton is built with the default constructor: it reads the environment
    // (TESSERA_MOCK -> seeded memory-only data, TESSERA_REMINDERS_DIR, else $XDG_DATA_HOME/tessera/reminders).
    explicit ReminderStore(QObject *parent = nullptr);
    // An empty, memory-only store (unit tests).
    struct Blank {};
    explicit ReminderStore(Blank, QObject *parent = nullptr);

    int revision() const { return m_revision; }
    QVariantList lists() const { return m_lists; }
    QString path() const { return m_path; }
    bool isMock() const { return m_mock; }
    void setMock(bool m) { m_mock = m; }

    // Persistence. open() loads (or creates) the file; a corrupt file is moved aside.
    Q_INVOKABLE void open(const QString &filePath);
    Q_INVOKABLE void openMemory(bool seed);
    Q_INVOKABLE void resetSeed();                 // memory-only: back to the mock data

    // Clock (TESSERA_REMINDERS_NOW overrides; in mock mode today at 09:30).
    Q_INVOKABLE QDateTime now() const;
    void setNow(const QDateTime &t) { m_now = t; }

    // Lists
    Q_INVOKABLE QString addList(const QString &name, const QString &color, const QString &icon);
    Q_INVOKABLE void updateList(const QString &id, const QVariantMap &patch);
    Q_INVOKABLE void removeList(const QString &id);
    Q_INVOKABLE QVariantMap list(const QString &id) const;
    Q_INVOKABLE QString defaultListId() const;

    // Reminders. Fields: id, listId, title, notes, due (local ISO "yyyy-MM-ddTHH:mm:ss" or ""),
    // hasTime, priority (0..3), flagged, completed, completedAt, subtasks [{id,title,done}], created.
    Q_INVOKABLE QString add(const QString &listId, const QString &title, const QVariantMap &extra = {});
    Q_INVOKABLE void update(const QString &id, const QVariantMap &patch);
    Q_INVOKABLE void remove(const QString &id);        // emits reminderRemoved(title)
    Q_INVOKABLE bool restoreRemoved();                 // undo the last remove()
    Q_INVOKABLE void setCompleted(const QString &id, bool done);
    Q_INVOKABLE QVariantMap get(const QString &id) const;       // full record, {} if unknown
    Q_INVOKABLE int clearCompleted(const QString &listId = QString());

    // filter: today | scheduled | all | flagged | completed | list | search. Rows are flat
    // scalar maps (see decorate()) so they fit a ListModel.
    Q_INVOKABLE QVariantList query(const QString &filter, const QString &listId = QString(),
                                   const QString &text = QString()) const;
    QVariantMap counts() const;
    QVariantMap openCounts() const;
    Q_INVOKABLE int openCount(const QString &listId) const;

    // Due text for the UI ("Today, 9:30 AM", "Tomorrow", "Mon 12 Oct").
    Q_INVOKABLE QString dueText(const QString &isoDue, bool hasTime) const;

    // Reminders that came due and were not announced yet. Does NOT mark them: call
    // markNotified(id) once delivery succeeded, so a failed delivery is retried.
    // Overdue by more than `maxAgeSecs` are retired silently without being returned.
    QVariantList takeDue(int maxAgeSecs = 86400);
    bool markNotified(const QString &id);

signals:
    void changed();
    void reminderRemoved(const QString &title);

private:
    QVariantMap m_lastRemoved;
    int reminderIndex(const QString &id) const;
    int listIndex(const QString &id) const;
    QVariantMap decorate(const QVariantMap &r, const QString &group) const;
    QString groupFor(const QVariantMap &r, const QString &filter, int *rank = nullptr) const;
    void touch();
    void save();
    void ensureDefaultList();
    void seed();
    static QString newId();

    QVariantList m_lists;
    QVariantList m_reminders;
    QString m_path;
    bool m_mock = false;
    bool m_persist = false;
    int m_revision = 0;
    QDateTime m_now;
};
