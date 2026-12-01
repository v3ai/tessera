// SPDX-License-Identifier: GPL-3.0-or-later
#include "kitclipboard.h"

#include <QClipboard>
#include <QGuiApplication>

KitClipboard::KitClipboard(QObject *parent)
    : QObject(parent)
{
    if (QClipboard *c = QGuiApplication::clipboard())
        connect(c, &QClipboard::dataChanged, this, &KitClipboard::changed);
}

QString KitClipboard::text() const
{
    QClipboard *c = QGuiApplication::clipboard();
    return c ? c->text() : QString();
}

void KitClipboard::setText(const QString &text)
{
    QClipboard *c = QGuiApplication::clipboard();
    if (!c || c->text() == text)
        return;
    c->setText(text);
    // Some platforms report the change asynchronously (or not at all for our own data).
    emit changed();
}

void KitClipboard::clear()
{
    if (QClipboard *c = QGuiApplication::clipboard())
        c->clear();
    emit changed();
}
