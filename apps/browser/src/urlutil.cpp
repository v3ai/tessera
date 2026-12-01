// SPDX-License-Identifier: GPL-3.0-or-later
#include "urlutil.h"

#include <QRegularExpression>
#include <QUrl>

namespace {
const QRegularExpression &schemeRe()
{
    static const QRegularExpression re(QStringLiteral("^[a-zA-Z][a-zA-Z0-9+.-]*://"));
    return re;
}
}

bool UrlUtil::looksLikeUrl(const QString &input)
{
    const QString t = input.trimmed();
    if (t.isEmpty() || t.contains(QLatin1Char(' ')))
        return false;
    if (schemeRe().match(t).hasMatch() || t.startsWith(QLatin1String("about:")))
        return true;
    // host[:port][/path]
    const QString host = t.section(QLatin1Char('/'), 0, 0).section(QLatin1Char(':'), 0, 0);
    if (host.compare(QLatin1String("localhost"), Qt::CaseInsensitive) == 0)
        return true;
    static const QRegularExpression ip(QStringLiteral("^\\d{1,3}(\\.\\d{1,3}){3}$"));
    if (ip.match(host).hasMatch())
        return true;
    static const QRegularExpression domain(QStringLiteral("^([a-zA-Z0-9]([a-zA-Z0-9-]*[a-zA-Z0-9])?\\.)+[a-zA-Z]{2,}$"));
    return domain.match(host).hasMatch();
}

QString UrlUtil::resolve(const QString &input)
{
    const QString t = input.trimmed();
    if (t.isEmpty())
        return QString();
    if (looksLikeUrl(t)) {
        if (schemeRe().match(t).hasMatch() || t.startsWith(QLatin1String("about:")))
            return t;
        return QStringLiteral("https://") + t;
    }
    return searchTemplate().arg(QString::fromLatin1(QUrl::toPercentEncoding(t)));
}

QString UrlUtil::displayHost(const QString &url)
{
    if (isStart(url))
        return QString();
    const QUrl u(url);
    QString h = u.host();
    if (h.isEmpty())
        return u.isLocalFile() ? u.fileName() : QString();
    if (h.startsWith(QLatin1String("www.")))
        h = h.mid(4);
    return h;
}

QString UrlUtil::shortUrl(const QString &url)
{
    const QUrl u(url);
    QString s = displayHost(url);
    if (s.isEmpty())
        return url;
    const QString p = u.path();
    if (!p.isEmpty() && p != QLatin1String("/"))
        s += p;
    if (s.endsWith(QLatin1Char('/')))
        s.chop(1);
    return s;
}

bool UrlUtil::isSecure(const QString &url)
{
    return url.startsWith(QLatin1String("https://"), Qt::CaseInsensitive);
}

bool UrlUtil::isStart(const QString &url)
{
    return url.isEmpty() || url == QLatin1String("tessera://start");
}

QString UrlUtil::normalized(const QString &url)
{
    QUrl u(url.trimmed());
    u.setFragment(QString());
    u.setHost(u.host().toLower());
    QString s = u.toString(QUrl::FullyEncoded);
    if (s.endsWith(QLatin1Char('/')) && u.path() == QLatin1String("/"))
        s.chop(1);
    return s;
}
