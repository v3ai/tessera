#pragma once
// ContactStore - the shared contact store (one vCard 4.0 file per contact) as a QML singleton and
// a filtered, sorted list model. Memory-only with deterministic mock data under TESSERA_MOCK=1.
#include <QAbstractListModel>
#include <QFileSystemWatcher>
#include <QHash>
#include <QTemporaryDir>
#include <memory>
#include <QSet>
#include <QStringList>
#include <QTimer>
#include <QtQml/qqmlregistration.h>

#include "vcard.h"

class ContactStore : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString filter READ filter WRITE setFilter NOTIFY filterChanged)
    Q_PROPERTY(int count READ rowCount NOTIFY countChanged)
    Q_PROPERTY(int totalCount READ totalCount NOTIFY totalCountChanged)
    Q_PROPERTY(QStringList sections READ sections NOTIFY sectionsChanged)
    Q_PROPERTY(QString directory READ directory NOTIFY directoryChanged)
    Q_PROPERTY(bool memoryOnly READ memoryOnly NOTIFY directoryChanged)
    Q_PROPERTY(QVariantMap me READ me NOTIFY meChanged)
    Q_PROPERTY(bool hasMe READ hasMe NOTIFY meChanged)
    Q_PROPERTY(QString lastOpened READ lastOpened NOTIFY lastOpenedChanged)

public:
    enum Role { UidRole = Qt::UserRole + 1, NameRole, LeadRole, BoldRole, SectionRole, SubtitleRole, HasPhoneRole };
    Q_ENUM(Role)

    explicit ContactStore(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    QString filter() const { return m_filter; }
    void setFilter(const QString &f);
    int totalCount() const { return m_all.size(); }
    QStringList sections() const { return m_sections; }
    QString directory() const { return m_dir; }
    bool memoryOnly() const { return m_dir.isEmpty(); }
    QVariantMap me() const;
    bool hasMe() const { return !m_meContact.isEmpty(); }
    QString lastOpened() const { return m_lastOpened; }

    // Storage selection. An empty directory = memory only. Reloads everything.
    Q_INVOKABLE void setDirectory(const QString &dir);
    Q_INVOKABLE void useDefaults();          // XDG location, or mock data under TESSERA_MOCK=1
    Q_INVOKABLE void loadMock();             // memory only, deterministic sample contacts
    Q_INVOKABLE void reload();
    static QString defaultDirectory();       // $XDG_DATA_HOME/tessera/contacts

    Q_INVOKABLE QVariantMap contact(const QString &uid) const;
    Q_INVOKABLE QVariantMap blank() const;
    Q_INVOKABLE QString save(const QVariantMap &c);       // returns the uid, "" if the contact is empty
    Q_INVOKABLE bool remove(const QString &uid);
    Q_INVOKABLE void saveMe(const QVariantMap &c);
    Q_INVOKABLE int indexOfSection(const QString &letter) const;
    Q_INVOKABLE QStringList phoneTypes() const;           // mobile, home, work, fax, other
    Q_INVOKABLE QStringList addressTypes() const;

    // Import / export.
    Q_INVOKABLE QVariantList importCandidates() const;    // [{path, name}] .vcf files in Downloads, Documents, home
    Q_INVOKABLE int importFile(const QString &path);      // number of contacts imported, -1 on error
    Q_INVOKABLE QString exportAll();                      // written file path, "" on error
    Q_INVOKABLE QString exportContact(const QString &uid);
    Q_INVOKABLE QString exportDirectory() const;

    // Side effects, recorded instead of performed in mock mode.
    Q_INVOKABLE bool openUri(const QString &uri);        // false (and openFailed) when no app handles it
    Q_INVOKABLE void copyText(const QString &text);
    Q_INVOKABLE QString formatBirthday(const QString &b) const;   // "15 March 1990" / "15 March"

    // Links into the app (spec 4.1): x-tessera-contact:<uid>[?edit=1], x-tessera-contact:new?tel=&name=,
    // x-tessera-contact:add?tel=. Returns {action: "show"|"edit"|"new"|"add"|"", uid, tel, name}.
    Q_INVOKABLE QVariantMap parseContactUri(const QString &uri) const;
    // The first x-tessera-contact: argument of the command line or of TESSERA_APP_ARGS, else "".
    Q_INVOKABLE QString launchArgument() const;

signals:
    void filterChanged();
    void countChanged();
    void totalCountChanged();
    void sectionsChanged();
    void directoryChanged();
    void meChanged();
    void lastOpenedChanged();
    void changedExternally();
    void openFailed(const QString &uri);

private:
    struct Entry {
        vcard::Contact c;
        QString section;
        QString sortKey;
    };
    QString mePath() const;
    QString pathFor(const QString &uid) const;
    bool writeContact(const vcard::Contact &c);
    void rebuildAll(const QString &touched = {});
    void applyView(const QString &touched = {});
    void scheduleRescan();
    void rescan();
    QString signature() const;
    bool matches(const Entry &e, const QString &needle, const QString &digits) const;
    static QString sectionOf(const QString &key);
    QString writeExport(const QString &name, const QByteArray &data);

    QString m_dir;
    bool m_mock = false;
    QString m_filter;
    QHash<QString, Entry> m_all;
    QSet<QString> m_locked;     // uids whose file could not be split: never overwritten or deleted
    mutable std::unique_ptr<QTemporaryDir> m_mockTmp;   // per-process scratch dir for mock exports
    QHash<QString, QString> m_paths;   // uid -> file the contact was read from / written to
    QStringList m_order;        // all uids, sorted
    QStringList m_view;         // filtered uids
    QStringList m_sections;
    vcard::Contact m_meContact;
    QFileSystemWatcher m_watcher;
    QTimer m_rescan;
    QString m_signature;
    QString m_lastOpened;
};
