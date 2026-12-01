#pragma once
// ContactBook - read-only view of the vCard 4.0 files the Contacts app writes to
// $XDG_DATA_HOME/tessera/contacts/<uid>.vcf. Own small parser (FN, N, TEL, PHOTO is ignored);
// when a number is unknown the UI falls back to showing the number.
#include <QList>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>

struct ContactEntry {
    QString uid;
    QString name;
    QStringList numbers;
    QStringList numberLabels;   // parallel to numbers ("mobile", "home", ...)
    bool owner = false;         // the phone owner's own card (mock book only): never a recipient
};

class ContactBook
{
public:
    static QList<ContactEntry> parse(const QByteArray &vcf);   // may hold several cards
    static QString defaultDir();

    void setEntries(const QList<ContactEntry> &e) { m_entries = e; }
    void loadDir(const QString &dir);
    // Mock mode: the shared fictional address book (assets/mock-contacts.vcf, the same file
    // Contacts loads), so every name in a mock thread exists in the other apps too.
    void loadBuiltin();
    static QString mockBookPath();

    QString nameFor(const QString &number) const;      // "" when unknown
    // The contact that owns this number: {uid, name, number (as stored), label}; empty when
    // unknown. A digit-for-digit match wins over a tail match (spec 2.1).
    QVariantMap contactFor(const QString &number) const;
    // [{name, number, label, uid}] whose name or number contains the query (all when empty).
    QVariantList search(const QString &query, int limit = 30) const;
    int count() const { return m_entries.size(); }
    const QList<ContactEntry> &entries() const { return m_entries; }

private:
    QList<ContactEntry> m_entries;
};
