#pragma once
#include <QAbstractListModel>
#include <QFileSystemWatcher>
#include <QtQml/qqmlregistration.h>

#include "vcard.h"

// Read-only view of the shared contact store: vCard 4.0 files in
// $XDG_DATA_HOME/tessera/contacts/<uid>.vcf (written by the Contacts app) and the owner's card
// $XDG_DATA_HOME/tessera/contacts-me.vcf. Sorted by family, given, company (accents ignored).
// Roles: uid, name, lead + bold (the regular and the bold part of the row title), org, number
// (first), numbers ([{label, number}]), section (A-Z or "#").
// In mock mode (TESSERA_MOCK) and without an explicit `directory` the fixture
// assets/mock-contacts.vcf (the Contacts app's mock book, with My Card) is used.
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
    // Letters that have rows in the current (filtered) list, in order.
    Q_PROPERTY(QStringList sections READ sections NOTIFY countChanged)
    // The owner's card as a contact map (see contact()), or an empty map.
    Q_PROPERTY(QVariantMap me READ me NOTIFY revisionChanged)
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
    // Only contacts matching the text (given, family, company, nickname, e-mail) or whose number
    // contains its digits are listed.
    void setFilter(const QString &f);
    QStringList sections() const;
    QVariantMap me() const;

    Q_INVOKABLE void reload();
    // Display name for a number, or "" when nobody has it.
    Q_INVOKABLE QString nameFor(const QString &number) const;
    // {uid, name, number, label} of the contact owning the number, or an empty map. When two
    // contacts share the tail of a number, the one whose stored number has exactly the same
    // digits wins, else the first in sort order.
    Q_INVOKABLE QVariantMap contactFor(const QString &number) const;
    // Everything about one contact: uid, name, given, family, org, title, nickname,
    // numbers [{label, number}], emails [{label, value}], addresses [{label, value}],
    // birthday ("YYYY-MM-DD" | "--MM-DD" | ""), note. Empty map for an unknown uid.
    Q_INVOKABLE QVariantMap contact(const QString &uid) const;
    // Row of the first contact in `section` (filtered list), -1 when none.
    Q_INVOKABLE int rowForSection(const QString &section) const;
    Q_INVOKABLE QVariantMap get(int row) const;

    static QVariantMap toMap(const phone::VCard &c);

signals:
    void directoryChanged();
    void countChanged();
    void filterChanged();
    void revisionChanged();

private:
    void setCards(QList<phone::VCard> cards);
    void applyFilter();
    void updateWatch();
    QString mePath() const;
    QList<phone::VCard> m_all;   // everything, sorted
    QList<phone::VCard> m_cards; // what the model shows
    phone::VCard m_me;
    QString m_filter;
    int m_rev = 0;
    QString m_dir;
    bool m_mock = false;
    QFileSystemWatcher m_watcher;
};
