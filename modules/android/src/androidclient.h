// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QDBusConnection>
#include <QObject>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

class QDBusServiceWatcher;
class QDBusPendingCallWatcher;

// The org.tessera.Android1 contract from the client side, for UI that only sees
// the bus (Settings, Files) or wants to prove it copes with a missing service.
// `available` is false while nobody owns the name; statusText then reads
// "Android apps unavailable" and the actions do nothing.
//
//   AndroidClient { id: android }
//   Text { text: android.statusText }
class AndroidClient : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool available READ available NOTIFY availableChanged)
    Q_PROPERTY(QString state READ state NOTIFY stateChanged)
    Q_PROPERTY(QString variant READ variant NOTIFY variantChanged)
    Q_PROPERTY(QString statusText READ statusText NOTIFY statusTextChanged)
    Q_PROPERTY(int setupPercent READ setupPercent NOTIFY setupProgressChanged)
    Q_PROPERTY(QString setupMessage READ setupMessage NOTIFY setupProgressChanged)
    // [{packageName, label, desktopId}]
    Q_PROPERTY(QVariantList apps READ apps NOTIFY appsChanged)

public:
    explicit AndroidClient(QObject *parent = nullptr);
    // Tests: talk on another bus (call before the event loop runs).
    void setConnection(const QDBusConnection &bus);

    bool available() const { return m_available; }
    QString state() const { return m_state; }
    QString variant() const { return m_variant; }
    QString statusText() const;
    int setupPercent() const { return m_setupPercent; }
    QString setupMessage() const { return m_setupMessage; }
    QVariantList apps() const { return m_apps; }

    Q_INVOKABLE void refresh();
    Q_INVOKABLE void setup(const QString &variant);
    Q_INVOKABLE void startSession();
    Q_INVOKABLE void stopSession();
    // Results: operationFinished("install" | "remove", argument, ok, message).
    Q_INVOKABLE void installApk(const QString &path);
    Q_INVOKABLE void removeApp(const QString &packageName);

Q_SIGNALS:
    void availableChanged();
    void stateChanged();
    void variantChanged();
    void statusTextChanged();
    void setupProgressChanged();
    void appsChanged();
    void operationFinished(const QString &operation, const QString &argument, bool ok, const QString &message);

private Q_SLOTS:
    void onStateChanged(const QString &state);
    void onSetupProgress(int percent, const QString &message);
    void onAppsChanged();

private:
    void attach();
    void setAvailable(bool available);
    void setState(const QString &state);
    void setVariant(const QString &variant);
    void fetchApps();
    void fetchProperties();
    void callNoReply(const QString &method, const QVariantList &args = {});
    void callResult(const QString &operation, const QString &method, const QString &arg);

    QDBusConnection m_bus;
    QDBusServiceWatcher *m_watcher = nullptr;
    bool m_attached = false;
    bool m_available = false;
    QString m_state;
    QString m_variant;
    int m_setupPercent = 0;
    QString m_setupMessage;
    QVariantList m_apps;
};
