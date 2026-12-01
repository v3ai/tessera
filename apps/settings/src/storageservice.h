// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

#include <atomic>
#include <memory>

// General > Storage: what fills the phone. Sizes are computed on a worker thread (walking the
// home folders can take seconds); `ready` turns true when the result arrives. Mock: fixed numbers.
//
// Categories: Apps (per-app data in ~/.local/share, ~/.cache, ~/.config, ~/.var/app matching the
// app's id), Photos (Pictures, DCIM), Media (Music, Videos), Documents (Documents, Downloads,
// Desktop), System (used space outside the home folder), Other (the rest of home).
class StorageService : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool ready READ ready NOTIFY changed)
    Q_PROPERTY(qint64 total READ total NOTIFY changed)
    Q_PROPERTY(qint64 used READ used NOTIFY changed)
    Q_PROPERTY(QVariantList categories READ categories NOTIFY changed)   // [{id, name, bytes, color}]
    Q_PROPERTY(QVariantList apps READ apps NOTIFY changed)               // [{id, name, icon, bytes}] largest first

public:
    struct Input {
        QString home;
        QString root = QStringLiteral("/");
        QVariantList apps;                 // [{id, name, icon}] (AppCatalog shape)
        QStringList dataRoots;             // where per-app data lives (default: under home)
    };
    struct Result {
        qint64 total = 0, used = 0;
        QVariantList categories, apps;
    };

    explicit StorageService(QObject *parent = nullptr);
    ~StorageService() override;

    bool ready() const { return m_ready; }
    qint64 total() const { return m_result.total; }
    qint64 used() const { return m_result.used; }
    QVariantList categories() const { return m_result.categories; }
    QVariantList apps() const { return m_result.apps; }

    // Starts a (re)computation on a worker thread; `changed` follows when it is done.
    Q_INVOKABLE void refresh();
    // The synchronous worker body (also used by the tests).
    static Result compute(const Input &in);
    static qint64 treeBytes(const QString &path);
    void setInput(const Input &in) { m_input = in; m_haveInput = true; }

Q_SIGNALS:
    void changed();

private:
    Input defaultInput() const;
    bool m_ready = false;
    bool m_haveInput = false;
    Input m_input;
    Result m_result;
    std::shared_ptr<std::atomic_bool> m_alive;
};
