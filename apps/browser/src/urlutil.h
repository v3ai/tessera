// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QString>
#include <QtQml/qqmlregistration.h>

// Address-bar text <-> URL helpers. Pure functions, no state.
class UrlUtil : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    explicit UrlUtil(QObject *parent = nullptr) : QObject(parent) {}

    static QString searchTemplate() { return QStringLiteral("https://duckduckgo.com/?q=%1"); }

    // "example.org/a" -> https://example.org/a ; "two words" -> search URL ; schemes are kept.
    Q_INVOKABLE static QString resolve(const QString &input);
    // True when the text should be treated as an address and not as search terms.
    Q_INVOKABLE static bool looksLikeUrl(const QString &input);
    // Host without a leading "www.", "" for the start page / empty.
    Q_INVOKABLE static QString displayHost(const QString &url);
    // Host plus path (for suggestion subtitles), without scheme and trailing slash.
    Q_INVOKABLE static QString shortUrl(const QString &url);
    Q_INVOKABLE static bool isSecure(const QString &url);
    // The start page ("" or tessera://start).
    Q_INVOKABLE static bool isStart(const QString &url);
    // Normalised form used for de-duplication (lower-case host, no fragment, no trailing slash).
    Q_INVOKABLE static QString normalized(const QString &url);
};
