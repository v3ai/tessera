// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QString>
#include <QtQml/qqmlregistration.h>

// The home screen layout on disk (~/.config/tessera/homescreen.json). QML owns the
// layout logic (HomeLayout.js); this class only reads and writes the JSON text,
// atomically, and never throws: a missing/unreadable file is "no layout yet".
class LayoutFile : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QString path READ path WRITE setPath NOTIFY pathChanged)

public:
    explicit LayoutFile(QObject *parent = nullptr) : QObject(parent) {}

    QString path() const { return m_path; }
    void setPath(const QString &p);

    // File contents, or "" when the file does not exist or cannot be read.
    Q_INVOKABLE QString load() const;
    // Atomically replace the file (creates the directory). Returns false on failure.
    Q_INVOKABLE bool save(const QString &json) const;
    Q_INVOKABLE bool remove() const;

Q_SIGNALS:
    void pathChanged();

private:
    QString m_path;
};
