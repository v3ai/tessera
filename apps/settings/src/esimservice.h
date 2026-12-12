// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "mobileservice.h"

#include <QJsonValue>
#include <QObject>
#include <QPointer>
#include <QString>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

#include <memory>

class QJSEngine;
class QQmlEngine;

namespace settingsapp {

struct EsimProfile {
    QString iccid;
    QString nickname;          // the user's name for it, may be empty
    QString provider;          // carrier
    QString plan;              // the carrier's name for the plan
    bool enabled = false;

    // What the lists show: nickname, else carrier, else plan.
    QString title() const;
    bool operator==(const EsimProfile &) const = default;
};

// An activation code (GSMA SGP.22, 4.1): [LPA:]1$<server>$<matching id>[$<server OID>[$<1 = confirmation code>]].
struct ActivationCode {
    QString server;
    QString matchingId;                 // may be empty
    bool confirmationRequired = false;
    bool valid = false;
};
// Accepts the text of a carrier's QR code or link: any case of "LPA:", stray white space, %24 for $.
ActivationCode parseActivationCode(const QString &text);
bool validEsimServer(const QString &server);
bool validMatchingId(const QString &id);

// User-facing text for an lpac error: `function` is payload.message, `detail` payload.data.
QString esimErrorText(const QString &function, const QString &detail);
// How far a download is (0..1) when lpac reports this step; -1 for steps that are not part of one.
double esimStepProgress(const QString &step);

// The modem slot (1-based) that holds the eSIM: the one the modem calls an eSIM, else the one whose active
// profile is `iccid`, else the only slot not known to hold a physical card. 0: one slot, or undecided.
int pickEsimSlot(const QList<SimSlot> &sims, const QString &iccid);
// The slot of the physical SIM (a card is in it), 0 when there is none.
int pickPhysicalSlot(const QList<SimSlot> &sims, int esimSlot);

class EsimBackend : public QObject
{
    Q_OBJECT
public:
    enum Chip { Searching, Ready, NoChip, NoTool };
    Q_ENUM(Chip)
    using QObject::QObject;
    // Look for the chip and read its profiles -> chipFound(), profilesRead(). slotHint: try this modem slot first.
    virtual void refresh(int slotHint) = 0;
    // -> progress(), preview() (answer it with answerPreview), finished("download").
    virtual void download(const QString &server, const QString &matchingId, const QString &confirmation, const QString &imei) = 0;
    virtual void answerPreview(bool accept) = 0;
    // Stops a download that has not started writing to the chip yet -> finished("download", false, "").
    virtual void cancel() = 0;
    virtual void enable(const QString &iccid) = 0;
    virtual void disable(const QString &iccid) = 0;
    virtual void remove(const QString &iccid, bool enabled) = 0;
    virtual void rename(const QString &iccid, const QString &name) = 0;
Q_SIGNALS:
    void chipFound(settingsapp::EsimBackend::Chip chip, const QString &eid);
    void profilesRead(const QList<settingsapp::EsimProfile> &profiles);
    void progress(double value);
    void preview(const settingsapp::EsimProfile &profile);
    // op: "download", "enable", "disable", "remove", "rename". An empty error with ok = false: cancelled.
    // needsCode: the carrier asks for a confirmation code (none was given).
    void finished(const QString &op, bool ok, const QString &error, bool needsCode);
};

std::unique_ptr<EsimBackend> makeMockEsimBackend();
// lpac (https://github.com/estkme-group/lpac), run once per operation. `tool`: path ("" = $TESSERA_LPAC, else PATH).
// settleMs: how long the chip gets to restart after a profile was switched.
std::unique_ptr<EsimBackend> makeLpacEsimBackend(const QString &tool = QString(), int settleMs = 1500);

} // namespace settingsapp

// The phone's eSIM: the chip (EID), its profiles and adding one from an activation code. After a
// profile is turned on the modem is moved to the eSIM's slot, after it is turned off back to the
// physical SIM (phones that run one slot at a time). One operation at a time.
//
// profiles: [{iccid, title, nickname, provider, plan, enabled}], the one in use first.
class EsimService : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    // "idle" (not looked yet), "searching", "ready", "none" (no chip answers), "missing" (lpac is not installed)
    Q_PROPERTY(QString status READ status NOTIFY changed)
    Q_PROPERTY(bool available READ available NOTIFY changed)
    Q_PROPERTY(QString eid READ eid NOTIFY changed)
    Q_PROPERTY(QVariantList profiles READ profiles NOTIFY changed)
    Q_PROPERTY(QString activeTitle READ activeTitle NOTIFY changed)      // the profile in use, "" = none
    Q_PROPERTY(bool physicalPresent READ physicalPresent NOTIFY changed) // a card is in the other slot
    Q_PROPERTY(bool physicalActive READ physicalActive NOTIFY changed)
    Q_PROPERTY(QString busy READ busy NOTIFY busyChanged)                // the operation that runs, "" = none
    Q_PROPERTY(double progress READ progress NOTIFY progressChanged)     // download, 0..1
    Q_PROPERTY(bool canCancel READ canCancel NOTIFY progressChanged)     // not once the chip is written

public:
    EsimService(std::unique_ptr<settingsapp::EsimBackend> backend, MobileService *mobile, QObject *parent);
    static EsimService *create(QQmlEngine *engine, QJSEngine *);

    QString status() const;
    bool available() const { return m_chip == settingsapp::EsimBackend::Ready; }
    QString eid() const { return m_eid; }
    QVariantList profiles() const;
    QString activeTitle() const;
    bool physicalPresent() const;
    bool physicalActive() const;
    QString busy() const { return m_busy; }
    double progress() const { return m_progress; }
    bool canCancel() const;

    Q_INVOKABLE void refresh();
    // {valid, server, matchingId, confirmationRequired} of a QR code's text.
    Q_INVOKABLE static QVariantMap parse(const QString &text);
    Q_INVOKABLE static bool validDetails(const QString &server, const QString &matchingId);
    Q_INVOKABLE QVariantMap profile(const QString &iccid) const;         // {} when it is gone

    // All false while another operation runs.
    Q_INVOKABLE bool download(const QString &server, const QString &matchingId, const QString &confirmation);
    Q_INVOKABLE bool enable(const QString &iccid);
    Q_INVOKABLE bool disable(const QString &iccid);
    Q_INVOKABLE bool remove(const QString &iccid);
    Q_INVOKABLE bool rename(const QString &iccid, const QString &name);
    Q_INVOKABLE void answerPreview(bool accept);
    Q_INVOKABLE void cancel();
    Q_INVOKABLE void usePhysicalSim();
    // Opens the Camera app, which offers the eSIM codes it sees. False without a shell to ask.
    Q_INVOKABLE bool openScanner();

Q_SIGNALS:
    void changed();
    void busyChanged();
    void progressChanged();
    void previewReady(const QString &title, const QString &plan);
    void codeNeeded();
    // iccid: the profile it was about (the new one after a download). error "" with ok = false: cancelled.
    void finished(const QString &op, bool ok, const QString &error, const QString &iccid);

private:
    bool begin(const QString &op, const QString &iccid);
    void end(const QString &op, bool ok, const QString &error, bool needsCode);
    void followSlot(const QString &op);
    void switchSlot(int slot);
    QString activeIccid() const;
    QList<settingsapp::SimSlot> simSlots() const;

    std::unique_ptr<settingsapp::EsimBackend> m_b;
    QPointer<MobileService> m_mobile;
    settingsapp::EsimBackend::Chip m_chip = settingsapp::EsimBackend::Searching;
    bool m_looked = false;
    bool m_refreshing = false;
    QString m_eid;
    QList<settingsapp::EsimProfile> m_profiles;
    QString m_busy;
    QString m_opIccid;
    bool m_opWasActive = false;
    double m_progress = 0;
    bool m_previewing = false;
};
