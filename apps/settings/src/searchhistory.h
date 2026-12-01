// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QString>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

// The last search results the person opened in Settings (newest first, at most `limit`).
// Stored in the app's own data folder (search.json), never in the shell's settings; memory-only in
// mock mode. Entries are the result maps of Catalog.search ({title, panel, parent, row, ...}).
class SearchHistory : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QVariantList recents READ recents NOTIFY changed)
    Q_PROPERTY(int limit READ limit CONSTANT)

public:
    explicit SearchHistory(QObject *parent = nullptr);

    QVariantList recents() const { return m_recents; }
    int limit() const { return 6; }

    // Moves an entry (matched by title + panel) to the front; drops the oldest beyond the limit.
    Q_INVOKABLE void add(const QVariantMap &entry);
    Q_INVOKABLE void removeAt(int index);
    Q_INVOKABLE void clear();

    // Test hook: where the file lives ("" = memory only).
    void setFile(const QString &path);

Q_SIGNALS:
    void changed();

private:
    void load();
    void save() const;
    QString m_file;
    QVariantList m_recents;
};
