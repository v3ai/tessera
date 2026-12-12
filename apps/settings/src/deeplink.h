// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QString>
#include <QtQml/qqmlregistration.h>

// tessera-settings://<panel> deep links. The .desktop file lists MimeType x-scheme-handler/tessera-settings
// and Exec ... %u, so the shell starts the app with the URL as its argument. If an instance is already
// running (session bus name org.tessera.Settings) the new process forwards the URL to it and quits.
// Accepted forms: tessera-settings:wifi, tessera-settings:/wifi, tessera-settings://wifi[/...][?...].
// Settings also handles LPA:1$... links (eSIM activation codes, what carriers put into QR codes): they open
// Add eSIM with the code filled in. Nothing is installed until the user says so.
class DeepLink : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_CLASSINFO("D-Bus Interface", "org.tessera.Settings")
    // The panel this process was started with ("" for none); consumed by Main.qml once the UI exists.
    Q_PROPERTY(QString startPanel READ startPanel CONSTANT)

public:
    explicit DeepLink(QObject *parent = nullptr);

    QString startPanel() const { return m_start; }

    static QString panelOf(const QString &urlOrPanel);
    // First argument that is a settings link, as a panel id.
    static QString panelFromArguments(const QStringList &args);
    static bool isEsimLink(const QString &url);
    // The activation code of the last LPA: link, once ("" afterwards).
    Q_INVOKABLE QString takeActivationCode();

    Q_INVOKABLE void request(const QString &urlOrPanel); // also what tests and the shell-less mock use

public Q_SLOTS:
    Q_SCRIPTABLE void Open(const QString &url);

Q_SIGNALS:
    void panelRequested(const QString &panel);

private:
    static QString linkFromArguments(const QStringList &args);
    QString m_start;
    QString m_activationCode;
};
