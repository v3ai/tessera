// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QByteArray>
#include <QHash>
#include <QList>
#include <QObject>
#include <QPointer>
#include <QString>
#include <QStringList>
#include <QUrl>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>
#include <functional>

class QNetworkAccessManager;
class QNetworkReply;

// Home Screen > Icon Pack (docs/ICON-PACKS.md): adds, lists, picks and deletes icon packs.
//
// A pack comes from a GitHub project the user names. Two layouts work: a Vera pack (pictures named by
// desktop id, "org.tessera.Phone.svg") and an Android launcher pack (appfilter.xml says which picture
// belongs to which Android app; Vera's apps take the picture of their usual Android counterparts).
// Only the pictures Vera has an app for are downloaded. Android pictures are decoded here and saved
// as PNG. The shell (core, iconpacks.h) reads the folder and follows homescreen.iconPack live.
//
// packs: [{id, name, source, count, bytes, previews: [file urls]}] by name.
// Mock: one pack; adding one takes 300 ms and "owner/missing" fails.
class IconPackService : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QVariantList packs READ packs NOTIFY packsChanged)
    Q_PROPERTY(QString current READ current NOTIFY currentChanged)          // "" = Vera's own icons
    Q_PROPERTY(QString currentName READ currentName NOTIFY currentChanged)  // "Vera" without a pack
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)                // why the last one failed

public:
    explicit IconPackService(QObject *parent = nullptr);
    ~IconPackService() override;

    QVariantList packs() const { return m_packs; }
    QString current() const;
    QString currentName() const;
    bool busy() const { return m_busy; }
    QString error() const { return m_error; }

    // Downloads the pack of a GitHub project ("owner/name" or its address) and switches to it.
    Q_INVOKABLE void install(const QString &source);
    Q_INVOKABLE void cancel();
    Q_INVOKABLE void choose(const QString &id);
    Q_INVOKABLE void remove(const QString &id);
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void mockReset();

    // "owner/name" of what was typed, "" when it is not a GitHub project.
    static QString projectOf(const QString &source);
    // Which picture each app gets: desktop id -> path in the project.
    static QHash<QString, QString> veraPictures(const QStringList &files);
    static QHash<QString, QString> androidPictures(const QStringList &files, const QByteArray &appfilter);
    // The project's appfilter.xml, "" when it has none.
    static QString appfilterPath(const QStringList &files);
    // Tests: other servers than GitHub's, another folder than IconPacks::root().
    void setServers(const QUrl &api, const QUrl &raw) { m_api = api; m_raw = raw; }
    void setRoot(const QString &root);

Q_SIGNALS:
    void packsChanged();
    void currentChanged();
    void busyChanged();
    void errorChanged();
    void finished(bool ok);

private:
    using Done = std::function<void(const QByteArray &)>;
    void get(const QUrl &url, qint64 maxBytes, const QString &missing, Done done);
    QUrl fileUrl(const QString &path) const;
    void fetchPictures(const QHash<QString, QString> &pictures);
    void save();
    void finish(const QString &error);
    void setError(const QString &error);

    bool m_mock = false;
    bool m_busy = false;
    QString m_error;
    QString m_root;
    QUrl m_api;
    QUrl m_raw;
    QVariantList m_packs;
    QNetworkAccessManager *m_net = nullptr;
    // the download that runs
    int m_run = 0;
    QString m_project;
    QList<QPointer<QNetworkReply>> m_replies;
    QHash<QString, QByteArray> m_files;   // "<desktop id>.<ext>" -> contents
    int m_left = 0;
};
