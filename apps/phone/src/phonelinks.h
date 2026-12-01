#pragma once
#include <QObject>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

// The app's doors to the outside: URIs it opens (sms:, x-tessera-contact:), the URI it was
// launched with (tel:), and the clipboard. In mock mode (TESSERA_MOCK) nothing leaves the
// process: open() and copy() are only recorded (`lastOpened`, `clipboard`), so tests and
// screenshots are hermetic.
class PhoneLinks : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QString lastOpened READ lastOpened NOTIFY lastOpenedChanged)
    Q_PROPERTY(QString clipboard READ clipboard WRITE setClipboard NOTIFY clipboardChanged)
    // The first command-line argument that is a tel: URI (Phone is the tel: handler), or "".
    Q_PROPERTY(QString launchUri READ launchUri CONSTANT)
public:
    explicit PhoneLinks(QObject *parent = nullptr);

    QString lastOpened() const { return m_lastOpened; }
    QString clipboard() const;
    void setClipboard(const QString &text);
    QString launchUri() const { return m_launchUri; }

    // Hand a URI to its handler app. Returns false when nothing could open it.
    Q_INVOKABLE bool open(const QString &uri);
    Q_INVOKABLE void copy(const QString &text) { setClipboard(text); }

    // "tel:+1%20555%200100?call=1" -> {number: "+1 555 0100", call: true}; {number: ""} if not tel:.
    // Parameters after ';' (phone-context, ...) are dropped.
    Q_INVOKABLE static QVariantMap parseTel(const QString &uri);
    // sms:<number> / x-tessera-contact:new?tel=<number> for a number (percent-encoded).
    Q_INVOKABLE static QString smsUri(const QString &number);
    Q_INVOKABLE static QString contactUri(const QString &what, const QString &number = QString());

signals:
    void lastOpenedChanged();
    void clipboardChanged();

private:
    bool m_mock = false;
    QString m_lastOpened;
    QString m_mockClipboard;
    QString m_launchUri;
};
