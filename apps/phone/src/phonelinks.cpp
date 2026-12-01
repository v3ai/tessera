#include "phonelinks.h"

#include <QClipboard>
#include <QCoreApplication>
#include <QDesktopServices>
#include <QGuiApplication>
#include <QUrl>

PhoneLinks::PhoneLinks(QObject *parent)
    : QObject(parent)
    , m_mock(qEnvironmentVariableIsSet("TESSERA_MOCK"))
{
    const QStringList args = QCoreApplication::arguments();
    for (int i = 1; i < args.size(); ++i) {
        if (args.at(i).startsWith(QLatin1String("tel:"), Qt::CaseInsensitive)) {
            m_launchUri = args.at(i);
            break;
        }
    }
}

QString PhoneLinks::clipboard() const
{
    if (m_mock || !QGuiApplication::clipboard())
        return m_mockClipboard;
    return QGuiApplication::clipboard()->text();
}

void PhoneLinks::setClipboard(const QString &text)
{
    if (m_mock || !QGuiApplication::clipboard())
        m_mockClipboard = text;
    else
        QGuiApplication::clipboard()->setText(text);
    emit clipboardChanged();
}

bool PhoneLinks::open(const QString &uri)
{
    m_lastOpened = uri;
    emit lastOpenedChanged();
    if (m_mock)
        return true;
    return QDesktopServices::openUrl(QUrl(uri));
}

QVariantMap PhoneLinks::parseTel(const QString &uri)
{
    QString s = uri.trimmed();
    if (!s.startsWith(QLatin1String("tel:"), Qt::CaseInsensitive))
        return { { "number", QString() }, { "call", false } };
    s = s.mid(4);
    while (s.startsWith(QLatin1Char('/')))
        s.remove(0, 1);
    bool call = false;
    const int q = s.indexOf(QLatin1Char('?'));
    if (q >= 0) {
        for (const QString &kv : s.mid(q + 1).split(QLatin1Char('&'))) {
            const QString k = kv.section(QLatin1Char('='), 0, 0).toLower();
            const QString v = kv.section(QLatin1Char('='), 1).toLower();
            if (k == QLatin1String("call"))
                call = v.isEmpty() || v == QLatin1String("1") || v == QLatin1String("true");
        }
        s = s.left(q);
    }
    const int semi = s.indexOf(QLatin1Char(';'));
    if (semi >= 0)
        s = s.left(semi);
    s = QUrl::fromPercentEncoding(s.toUtf8()).trimmed();
    QString number;
    for (const QChar c : s)
        if (c.isDigit() || QStringLiteral("+*#,; ").contains(c) || c == QLatin1Char('-') || c == QLatin1Char('(') || c == QLatin1Char(')') || c == QLatin1Char('.'))
            number += c;
    return { { "number", number.simplified() }, { "call", call } };
}

QString PhoneLinks::smsUri(const QString &number)
{
    QString n;
    for (const QChar c : number)
        if (c.isDigit() || (c == QLatin1Char('+') && n.isEmpty()))
            n += c;
    return QStringLiteral("sms:") + n;
}

QString PhoneLinks::contactUri(const QString &what, const QString &number)
{
    QString uri = QStringLiteral("x-tessera-contact:") + what;
    if (!number.isEmpty())
        uri += QStringLiteral("?tel=") + QString::fromUtf8(QUrl::toPercentEncoding(number));
    return uri;
}
