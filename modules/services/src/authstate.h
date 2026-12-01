// SPDX-License-Identifier: GPL-3.0-or-later
// Persistent authentication state shared by PasscodeAuth and FaceAuth
// (docs/specs/biometrics.md 3.2, 4.6, 5.2):
//
//   $XDG_STATE_HOME/tessera/auth-state.json   (default ~/.local/state; file 0600, dir 0700)
//   { "bootId": "...", "lastPasscodeUnlockMs": 123, "lastAnyUnlockMs": 456, "lastFaceUnlockMs": 789,
//     "faceFailures": 0, "forced": "lockdown", "failed": 0, "lockoutEndMs": 0 }
//
// Every *Ms value is CLOCK_BOOTTIME milliseconds (keeps counting through suspend, ignores
// wall-clock steps) and only means something for `bootId`. The wall clock is never used: the
// phone's clock was a week off on the first device run.
//
// Under Session.ephemeral (mock, tests) the state lives in memory unless a test sets a path.
#pragma once

#include <QJsonObject>
#include <QObject>
#include <QString>
#include <QVariant>

namespace AuthClock {
// CLOCK_BOOTTIME in ms (or the test override).
qint64 nowMs();
// /proc/sys/kernel/random/boot_id (or the test override).
QString bootId();
// Test hook: fix the clock and boot id. ms < 0 restores the real clock; an empty bootId
// restores the real boot id.
void setOverride(qint64 ms, const QString &bootId);
bool overridden();
} // namespace AuthClock

class AuthState : public QObject
{
    Q_OBJECT
public:
    static AuthState *instance();

    // The default location ($XDG_STATE_HOME/tessera/auth-state.json), "" when ephemeral.
    static QString defaultPath();
    QString path() const { return m_path; }
    // Re-target (tests); "" = memory only. Loads the file at the new path.
    void setPath(const QString &path);

    QVariant value(const QString &key, const QVariant &fallback = {}) const;
    // Writes and persists (atomically, 0600). Several keys at once = one write.
    void set(const QVariantMap &values);
    void set(const QString &key, const QVariant &value) { set(QVariantMap{{key, value}}); }
    QJsonObject data() const { return m_data; }
    // Forget everything (tests); persists an empty object when a path is set.
    void clear();
    // True when the stored state was written in this boot (same boot id). Every write stamps the
    // current boot id; writing in a new boot first drops the previous boot's unlock clocks.
    bool sameBoot() const;
    // The boot id the file carried when it was loaded ("" = none).
    QString loadedBootId() const { return m_loadedBootId; }
    // Whether the file existed when it was (last) loaded; migration uses this.
    bool existedOnLoad() const { return m_existed; }

Q_SIGNALS:
    void changed();

private:
    explicit AuthState(QObject *parent = nullptr);
    void load();
    bool save() const;

    QString m_path;
    QJsonObject m_data;
    QString m_loadedBootId;
    bool m_existed = false;
};
