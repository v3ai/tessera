// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "mobileservice.h"

#include <QAbstractListModel>
#include <QObject>
#include <QPointer>
#include <QString>
#include <QTimer>
#include <QVariantMap>
#include <QHash>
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

// The eSIMs on the chip, the one in use first. Rows keep their identity when the list is read again.
class EsimModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ANONYMOUS
public:
    enum Role { IccidRole = Qt::UserRole + 1, TitleRole, PlanRole, ActiveRole };
    using QAbstractListModel::QAbstractListModel;
    int rowCount(const QModelIndex &parent = {}) const override { return parent.isValid() ? 0 : int(m_list.size()); }
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;
    const QList<settingsapp::EsimProfile> &list() const { return m_list; }
    void setList(const QList<settingsapp::EsimProfile> &list);

private:
    QList<settingsapp::EsimProfile> m_list;
};

// The phone's eSIM: the chip (EID), its profiles and adding one from an activation code. After a
// profile is turned on the modem is moved to the eSIM's slot, after it is turned off back to the
// physical SIM (phones that run one slot at a time). One operation at a time.
class EsimService : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    // "idle" (not looked yet), "searching", "ready", "none" (no chip answers), "missing" (lpac is not installed)
    Q_PROPERTY(QString status READ status NOTIFY changed)
    Q_PROPERTY(bool available READ available NOTIFY changed)
    Q_PROPERTY(QString eid READ eid NOTIFY changed)
    Q_PROPERTY(bool eidCopied READ eidCopied NOTIFY eidCopiedChanged)    // for a moment after copyEid()
    Q_PROPERTY(EsimModel *lines READ lines CONSTANT)
    Q_PROPERTY(int count READ count NOTIFY changed)
    Q_PROPERTY(QString summary READ summary NOTIFY changed)              // for the row on Mobile Data
    Q_PROPERTY(QString switchError READ switchError NOTIFY changed)      // why the last "use this one" failed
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
    bool eidCopied() const { return m_eidCopied.isActive(); }
    EsimModel *lines() { return &m_lines; }
    int count() const { return m_lines.rowCount(); }
    const QList<settingsapp::EsimProfile> &profiles() const { return m_lines.list(); }
    const settingsapp::EsimProfile *profile(const QString &iccid) const; // nullptr when it is gone
    QString summary() const;
    QString switchError() const { return m_switchError; }
    QString activeTitle() const;
    bool physicalPresent() const;
    bool physicalActive() const;
    QString busy() const { return m_busy; }
    QString busyIccid() const { return m_busy.isEmpty() ? QString() : m_opIccid; }
    double progress() const { return m_progress; }
    bool canCancel() const;

    Q_INVOKABLE void refresh();
    Q_INVOKABLE void copyEid();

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
    void eidCopiedChanged();
    void previewReady(const QString &title, const QString &plan);
    void codeNeeded();
    // iccid: the profile it was about (the new one after a download). error "" with ok = false: cancelled.
    void finished(const QString &op, bool ok, const QString &error, const QString &iccid);

private:
    bool begin(const QString &op, const QString &iccid);
    void end(const QString &op, bool ok, const QString &error, bool needsCode);
    void followSlot(const QString &op);
    void switchSlot(int slot);
    int primarySlot() const;
    QString activeIccid() const;
    QList<settingsapp::SimSlot> simSlots() const;

    std::unique_ptr<settingsapp::EsimBackend> m_b;
    QPointer<MobileService> m_mobile;
    settingsapp::EsimBackend::Chip m_chip = settingsapp::EsimBackend::Searching;
    bool m_looked = false;
    bool m_refreshing = false;
    QString m_eid;
    EsimModel m_lines;
    QTimer m_eidCopied;
    QString m_switchError;
    QTimer m_slotSettling;       // the modem is on its way to m_wantedSlot
    int m_wantedSlot = 0;
    QString m_busy;
    QString m_opIccid;
    bool m_opWasActive = false;
    double m_progress = 0;
    bool m_previewing = false;
};

// The Add eSIM page: what is typed (or came from a QR code), the questions on the way and how it ended.
// Leaving the page while the carrier is still being asked cancels.
class EsimForm : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(EsimService *service READ service WRITE setService NOTIFY serviceChanged)
    // Text of an LPA: link or QR code to start with.
    Q_PROPERTY(QString link READ link WRITE setLink NOTIFY changed)
    // Writing a whole activation code into either of these fills both.
    Q_PROPERTY(QString server READ server WRITE setServer NOTIFY changed)
    Q_PROPERTY(QString code READ code WRITE setCode NOTIFY changed)
    Q_PROPERTY(QString confirmation READ confirmation WRITE setConfirmation NOTIFY changed)
    Q_PROPERTY(bool canAdd READ canAdd NOTIFY changed)
    Q_PROPERTY(bool working READ working NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
    Q_PROPERTY(QString carrier READ carrier NOTIFY changed)     // offered by the carrier, for the question
    Q_PROPERTY(QString plan READ plan NOTIFY changed)

public:
    explicit EsimForm(QObject *parent = nullptr);
    ~EsimForm() override;

    EsimService *service() const { return m_service; }
    void setService(EsimService *service);
    QString link() const { return m_link; }
    void setLink(const QString &text);
    QString server() const { return m_server; }
    void setServer(const QString &text);
    QString code() const { return m_code; }
    void setCode(const QString &text);
    QString confirmation() const { return m_confirmation; }
    void setConfirmation(const QString &text);
    bool canAdd() const;
    bool working() const;
    QString error() const { return m_error; }
    QString carrier() const { return m_carrier; }
    QString plan() const { return m_plan; }

    Q_INVOKABLE void add();
    Q_INVOKABLE void addWithConfirmation(const QString &code);
    Q_INVOKABLE void answer(bool accept);
    Q_INVOKABLE void scan();
    // After added(): turn the new eSIM on, or leave it off -> closed().
    Q_INVOKABLE void finish(bool useNow);

Q_SIGNALS:
    void serviceChanged();
    void changed();
    void question();             // carrier / plan are set: answer()
    // addWithConfirmation(). Before the carrier is asked when the code says so: a download that is broken off
    // can use up the code.
    void confirmationNeeded();
    void added();                // finish()
    void closed();

private:
    bool fill(const QString &text);
    void setError(const QString &text);

    QPointer<EsimService> m_service;
    QString m_link, m_server, m_code, m_confirmation, m_error, m_carrier, m_plan, m_iccid;
    bool m_wantsConfirmation = false;
};

// One eSIM, for its page. Keeps the last values while it is being deleted.
class EsimLine : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(EsimService *service READ service WRITE setService NOTIFY changed)
    Q_PROPERTY(QString iccid READ iccid WRITE setIccid NOTIFY changed)
    Q_PROPERTY(QString title READ title NOTIFY changed)
    Q_PROPERTY(QString nickname READ nickname NOTIFY changed)
    Q_PROPERTY(QString provider READ provider NOTIFY changed)
    Q_PROPERTY(QString plan READ plan NOTIFY changed)
    // Follows the switch at once and falls back when the chip refuses.
    Q_PROPERTY(bool inUse READ inUse NOTIFY changed)
    Q_PROPERTY(bool busy READ busy NOTIFY changed)
    Q_PROPERTY(QString status READ status NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)

public:
    explicit EsimLine(QObject *parent = nullptr);

    EsimService *service() const { return m_service; }
    void setService(EsimService *service);
    QString iccid() const { return m_iccid; }
    void setIccid(const QString &iccid);
    QString title() const { return m_profile.title(); }
    QString nickname() const { return m_profile.nickname; }
    QString provider() const { return m_profile.provider; }
    QString plan() const { return m_profile.plan; }
    bool inUse() const;
    bool busy() const { return m_service && !m_service->busy().isEmpty(); }
    QString status() const;
    QString error() const { return m_error; }

    Q_INVOKABLE void setInUse(bool on);
    Q_INVOKABLE void rename(const QString &name);
    Q_INVOKABLE void remove();

Q_SIGNALS:
    void changed();
    void removed();

private:
    void reload();

    QPointer<EsimService> m_service;
    QString m_iccid;
    settingsapp::EsimProfile m_profile;
    QString m_error;
};
