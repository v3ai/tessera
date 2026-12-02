// SPDX-License-Identifier: GPL-3.0-or-later
// AppBus — the shell side of the edge-to-edge contract with Kit apps (safe-area insets and
// status bar style; docs/specs/foundations.md 2.3, overlays.md 3.4). OWNED BY CORE (shell).
//
// D-Bus (session bus, only while tessera is the compositor and not in mock mode):
//   name org.tessera.Shell (owned by ShellLauncher), object /org/tessera/Shell1,
//   interface org.tessera.Shell1
//     SafeArea(s appId) -> s          "top,right,bottom,left" in the client's units for an
//                                     edge-to-edge app (X-Tessera-App), "" for any other app
//     SetStatusBarStyle(s style)      "dark" | "light" content over the caller's windows, ""
//                                     follows the appearance again; the caller is identified by
//                                     its pid (the Wayland client of the same process)
//   signals (sent by AppWindowModel from the same path):
//     SafeAreaChanged(s insets)       the insets changed (keyboard up / down, device geometry)
//     ScrollToTop(s appId)            status bar tap
// Apps started by the shell also find the insets in TESSERA_SAFE_AREA (AppModel), so the
// first frame is right without a round trip; SafeArea() is for Kit apps started otherwise.
#pragma once

#include <QDBusConnection>
#include <QDBusContext>
#include <QObject>
#include <QQmlEngine>
#include <functional>

class AppBus : public QObject, protected QDBusContext
{
    Q_OBJECT
    QML_ELEMENT
    Q_CLASSINFO("D-Bus Interface", "org.tessera.Shell1")
    // Export on the session bus (set by the shell when it is the compositor).
    Q_PROPERTY(bool exported READ exported WRITE setExported NOTIFY exportedChanged)
    Q_PROPERTY(bool registered READ registered NOTIFY registeredChanged)

public:
    explicit AppBus(QObject *parent = nullptr);
    ~AppBus() override;

    bool exported() const { return m_exported; }
    void setExported(bool on);
    bool registered() const { return m_registered; }
    // Export the object on `bus` (the session bus when `exported`; tests pass a private one).
    bool registerOn(const QDBusConnection &bus);
    void unregister();

    // Tests: how a caller's pid is found (default: the bus daemon's answer for the sender).
    using PidLookup = std::function<qint64(const QString &sender)>;
    void setPidLookup(PidLookup lookup) { m_pidLookup = std::move(lookup); }

public Q_SLOTS:
    Q_SCRIPTABLE QString SafeArea(const QString &appId);
    Q_SCRIPTABLE void SetStatusBarStyle(const QString &style);

Q_SIGNALS:
    void exportedChanged();
    void registeredChanged();
    // A style report arrived (tests, logging): caller pid, style, windows it applied to.
    void statusBarStyleReported(qint64 pid, const QString &style, int windows);

private:
    void updateRegistration();

    bool m_exported = false;
    bool m_registered = false;
    QString m_busName;
    PidLookup m_pidLookup;
};
