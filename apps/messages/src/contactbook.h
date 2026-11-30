#pragma once
// ContactBook - read-only view of the vCard 4.0 files the Contacts app writes to
// $XDG_DATA_HOME/tessera/contacts/<uid>.vcf. Own small parser (FN, N, TEL, PHOTO is ignored);
// when a number is unknown the UI falls back to showing the number.
#include <QList>
#include <QString>
#include <QStringList>
#include <QVariantList>

struct ContactEntry {
    QString uid;
    QString name;
    QStringList numbers;
    QStringList numberLabels;   // parallel to numbers ("mobile", "home", ...)
};

class ContactBook
{
public:
    static QList<ContactEntry> parse(const QByteArray &vcf);   // may hold several cards
    static QString defaultDir();

    void setEntries(const QList<ContactEntry> &e) { m_entries = e; }
    void loadDir(const QString &dir);
    void loadBuiltin();      // deterministic mock contacts

    QString nameFor(const QString &number) const;      // "" when unknown
    // [{name, number, label, uid}] whose name or number contains the query (all when empty).
    QVariantList search(const QString &query, int limit = 30) const;
    int count() const { return m_entries.size(); }

private:
    QList<ContactEntry> m_entries;
};
