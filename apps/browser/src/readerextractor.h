// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QString>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

// Reader: decides whether a page is an article and pulls the article out of its HTML.
//
// Both engines use it: the mock engine hands over the HTML it renders, QtWebEngine the page's
// `document.documentElement.outerHTML` (read in an isolated world after every load). The HTML is
// parsed by a small tolerant parser (no scripts are run), then:
//
//   candidate  = the element whose direct <p> children longer than 80 characters have the most
//                text, with bonuses inside <article>, <main>, [role=main] and penalties for
//                class/id words like nav, footer, comment, sidebar, share, promo
//   readable   = the best candidate has >= 3 such paragraphs and >= 600 characters
//
// Result (QVariantMap):
//   readable, title, byline, siteName, published, leadImage, excerpt, minutes, paragraphs, textLength,
//   html    article HTML rebuilt from an allow-list (p h2 h3 h4 blockquote ul ol li pre code figure
//           img figcaption a em strong b i br hr table thead tbody tr th td), only href/src/alt kept,
//           relative URLs resolved against the page URL
//   blocks  the same content as a flat list for native rendering:
//           {type: "p"|"h2"|"h3"|"h4"|"quote"|"li"|"pre"|"img"|"caption"|"hr", text (StyledText:
//           <b> <i> <a href> <br> only), src, alt, ordered, number}
//
// Original Tessera code.
class ReaderExtractor : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    explicit ReaderExtractor(QObject *parent = nullptr);

    Q_INVOKABLE static QVariantMap extract(const QString &html, const QString &pageUrl);

    // Thresholds (spec 5.7, est.).
    static constexpr int MinParagraphChars = 80;
    static constexpr int MinParagraphs = 3;
    static constexpr int MinTextChars = 600;
};
