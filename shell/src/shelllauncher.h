// SPDX-License-Identifier: GPL-3.0-or-later
// ShellLauncher — lets apps start or raise another app, optionally with a URI or
// file (apps-media T33, Camera -> Photos hand-off). OWNED BY CORE (shell).
//
// D-Bus (session bus, only while tessera is the compositor and not in mock mode):
//   name org.tessera.Shell, object /org/tessera/Launcher, interface org.tessera.Launcher
//     Launch(s appId) -> b                 start or raise an installed app
//     OpenUri(s uri) -> s                  start the handler of uri, returns its app id ("" = none)
//     OpenUriWith(s appId, s uri) -> b     start appId with uri
//     HandlerFor(s uri) -> s               the app id OpenUri would use
//   uri: "scheme:..." (tel:, sms:, https:, x-tessera-contact: ...), "file:///abs/path"
//   or an absolute path. The handler is the installed app whose .desktop MimeType=
//   lists x-scheme-handler/<scheme>, or the file's MIME type, one of its parents, or
//   "<major>/*". The URI replaces %u / %U in its Exec line (AppModel.launchWithUrl),
//   so a running single-instance app receives it and raises its window.
// Every launch goes through AppModel: launch animation, switcher card, usage.
#pragma once

#include <QDBusConnection>
#include <QObject>
#include <QQmlEngine>
#include <QStringList>

class ShellLauncher : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_CLASSINFO("D-Bus Interface", "org.tessera.Launcher")
    // Register on the session bus (set by the shell when it is the compositor).
    Q_PROPERTY(bool exported READ exported WRITE setExported NOTIFY exportedChanged)
    Q_PROPERTY(bool registered READ registered NOTIFY registeredChanged)

public:
    static constexpr int kMaxUriLength = 4096;

    explicit ShellLauncher(QObject *parent = nullptr);
    ~ShellLauncher() override;

    bool exported() const { return m_exported; }
    void setExported(bool on);
    bool registered() const { return m_registered; }
    // Own the name and export the object on `bus` (the session bus when `exported`;
    // tests pass a private one). False when the name is taken.
    bool registerOn(const QDBusConnection &bus);
    void unregister();

    // Candidates to look up in the .desktop MimeType lists, most specific first:
    // "x-scheme-handler/tel" for tel:..., "image/jpeg", "image/*" for a .jpg file.
    // Empty for a malformed / refused URI.
    Q_INVOKABLE static QStringList mimeCandidates(const QString &uri);
    // The URI as handed to the app: absolute paths become file:// URLs. "" when refused
    // (empty, too long, relative, or starting with '-', which would read as an option).
    Q_INVOKABLE static QString normalizedUri(const QString &uri);

public Q_SLOTS:
    Q_SCRIPTABLE bool Launch(const QString &appId);
    Q_SCRIPTABLE QString OpenUri(const QString &uri);
    Q_SCRIPTABLE bool OpenUriWith(const QString &appId, const QString &uri);
    Q_SCRIPTABLE QString HandlerFor(const QString &uri);

Q_SIGNALS:
    void exportedChanged();
    void registeredChanged();
    // A launch was asked for (tests, logging): appId, uri ("" for a plain launch).
    void launchRequested(const QString &appId, const QString &uri);

private:
    void updateRegistration();

    bool m_exported = false;
    bool m_registered = false;
    QString m_busName; // QDBusConnection name we registered on
};
