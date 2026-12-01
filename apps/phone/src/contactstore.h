#pragma once
#include <QAbstractListModel>
#include <QFileSystemWatcher>
#include <QtQml/qqmlregistration.h>

#include "vcard.h"

// Read-only view of the shared contact store: vCard 4.0 files in
// $XDG_DATA_HOME/tessera/contacts/<uid>.vcf (written by the Contacts app). Sorted by name.
// Roles: uid, name, number (first), numbers ([{label, number}]), section (first letter or "#").
// In mock mode (TESSERA_MOCK) and without an explicit `directory` a built-in list is used.
class ContactStore : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QString directory READ directory WRITE setDirectory NOTIFY directoryChanged)
    Q_PROPERTY(int count READ count NOTIFY countChanged)
    Q_PROPERTY(int total READ total NOTIFY countChanged)
    // Bumped whenever the files were re-read: bind name lookups to it (`contacts.revision`).
    Q_PROPERTY(int revision READ revision NOTIFY revisionChanged)
    Q_PROPERTY(QString filter READ filter WRITE setFilter NOTIFY filterChanged)
public:
    explicit ContactStore(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    QString directory() const { return m_dir; }
    void setDirectory(const QString &dir);
    int count() const { return int(m_cards.size()); }
    int total() const { return int(m_all.size()); }
    int revision() const { return m_rev; }
    QString filter() const { return m_filter; }
    // Only contacts whose name contains the text (or whose number contains the digits) are listed.
    void setFilter(const QString &f);

    Q_INVOKABLE void reload();
    // Display name for a number, or "" when nobody has it.
    Q_INVOKABLE QString nameFor(const QString &number) const;
    // {uid, name, number, label} of the contact owning the number, or an empty map.
    Q_INVOKABLE QVariantMap contactFor(const QString &number) const;
    Q_INVOKABLE QVariantMap get(int row) const;

signals:
    void directoryChanged();
    void countChanged();
    void filterChanged();
    void revisionChanged();

private:
    void setCards(QList<phone::VCard> cards);
    void applyFilter();
    QList<phone::VCard> m_all;   // everything, sorted
    QList<phone::VCard> m_cards; // what the model shows
    QString m_filter;
    int m_rev = 0;
    QString m_dir;
    bool m_mock = false;
    void updateWatch();
    QFileSystemWatcher m_watcher;
};
