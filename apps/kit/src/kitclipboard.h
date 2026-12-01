// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QString>
#include <QtQml/qqmlregistration.h>

// Plain-text clipboard for apps (the system clipboard through QGuiApplication; over
// Wayland that is the data-device selection). Used by the text fields' edit menu.
//   KitClipboard.text = "copied"     KitClipboard.hasText     KitClipboard.clear()
class KitClipboard : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(QString text READ text WRITE setText NOTIFY changed)
    Q_PROPERTY(bool hasText READ hasText NOTIFY changed)

public:
    explicit KitClipboard(QObject *parent = nullptr);

    QString text() const;
    void setText(const QString &text);
    bool hasText() const { return !text().isEmpty(); }
    Q_INVOKABLE void clear();

Q_SIGNALS:
    void changed();
};
