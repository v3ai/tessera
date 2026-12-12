// SPDX-License-Identifier: GPL-3.0-or-later
// eSIM: activation codes, slot choice, and the lpac backend against a fake `lpac` that prints what
// lpac 2.3.0 prints (one JSON object per line) and keeps its profiles in files.
#include "deeplink.h"
#include "esimservice.h"
#include "mobileservice.h"

#include <QDir>
#include <QFile>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QtTest>

using namespace settingsapp;

namespace {

constexpr int kWait = 20000;       // generous: the package build runs the tests under emulation

// $FAKE_LPAC_DIR: log (one line per call), slot (the slot the chip answers on), profiles/<iccid> = "state|provider|plan|class",
// and switches: noflag (refresh flag 1 fails), offline (notifications fail), silent (no output at all).
const char kFake[] = R"SH(#!/bin/sh
D="$FAKE_LPAC_DIR"
echo "$LPAC_APDU $LPAC_APDU_QMI_UIM_SLOT $*" >> "$D/log"
ok() { printf '{"type":"lpa","payload":{"code":0,"message":"success","data":%s}}\n' "${1:-null}"; exit 0; }
bad() { printf '{"type":"lpa","payload":{"code":-1,"message":"%s","data":"%s"}}\n' "$1" "$2"; exit 255; }
step() { printf '{"type":"progress","payload":{"code":0,"message":"%s","data":%s}}\n' "$1" "${2:-null}"; }
[ -e "$D/silent" ] && { echo "error: connect to QRTR bus failed" >&2; exit 255; }
[ "$LPAC_APDU_QMI_UIM_SLOT" = "$(cat "$D/slot")" ] || bad euicc_init ""
state() { IFS='|' read -r st prov plan class < "$D/profiles/$1"; }
put() { printf '%s|%s|%s|%s\n' "$2" "$prov" "$plan" "$class" > "$D/profiles/$1"; }
case "$1 $2" in
"chip info") ok '{"eidValue":"89049032000000000000000000012345","EUICCInfo2":null}' ;;
"profile list")
    out=""
    for f in "$D"/profiles/*; do
        [ -e "$f" ] || continue
        i="$(basename "$f")"; state "$i"
        out="$out${out:+,}{\"iccid\":\"$i\",\"isdpAid\":\"A0\",\"profileState\":\"$st\",\"profileNickname\":null,\"serviceProviderName\":\"$prov\",\"profileName\":\"$plan\",\"iconType\":\"none\",\"icon\":null,\"profileClass\":\"$class\"}"
    done
    ok "[$out]" ;;
"profile enable")
    [ -e "$D/profiles/$3" ] || bad es10c_enable_profile "iccid or aid not found"
    [ -e "$D/noflag" ] && [ "$4" = 1 ] && bad es10c_enable_profile unknown
    for f in "$D"/profiles/*; do i="$(basename "$f")"; state "$i"; put "$i" disabled; done
    state "$3"; put "$3" enabled; ok ;;
"profile disable") state "$3"; put "$3" disabled; ok ;;
"profile delete")
    state "$3"
    [ "$st" = enabled ] && bad es10c_delete_profile "profile not in disabled state"
    rm "$D/profiles/$3"; ok ;;
"notification process") [ -e "$D/offline" ] && bad es9p_handle_notification ""; ok ;;
"profile download")
    shift 2
    while getopts "s:m:i:c:a:p" o; do case "$o" in m) id="$OPTARG" ;; c) cc="$OPTARG" ;; esac; done
    step es10b_get_euicc_challenge_and_info '"smdp.example.com"'
    step es9p_initiate_authentication '"smdp.example.com"'
    step es10b_authenticate_server '"smdp.example.com"'
    step es9p_authenticate_client '"smdp.example.com"'
    [ "$id" = USED ] && bad es9p_authenticate_client "The Profile has already been downloaded"
    step es8p_meatadata_parse '{"iccid":"8931000000000000029","serviceProviderName":"Harbor Mobile","profileName":"Unlimited","iconType":"none","icon":null,"profileClass":"operational"}'
    step preview '"y/n"'
    read -r a
    [ "$a" = y ] || { step es10b_cancel_session; bad cancelled ""; }
    step es10b_prepare_download '"smdp.example.com"'
    [ "$id" = CONFIRM ] && [ -z "$cc" ] && bad es10b_prepare_download ""
    step es9p_get_bound_profile_package '"smdp.example.com"'
    step es10b_load_bound_profile_package '"smdp.example.com"'
    echo "disabled|Harbor Mobile|Unlimited|operational" > "$D/profiles/8931000000000000029"
    ok '{"seqNumber":4,"bppCommandId":"unknown","errorReason":"unknown"}' ;;
esac
bad usage ""
)SH";

const QString kOld = QStringLiteral("8931000000000000011");
const QString kNew = QStringLiteral("8931000000000000029");

} // namespace

class TstEsim : public QObject
{
    Q_OBJECT
    std::unique_ptr<QTemporaryDir> m_dir;

    void put(const QString &name, const QByteArray &data)
    {
        QDir().mkpath(m_dir->filePath("profiles"));
        QFile f(m_dir->filePath(name));
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write(data);
    }
    QStringList log() const
    {
        QFile f(m_dir->filePath("log"));
        return f.open(QIODevice::ReadOnly) ? QString::fromUtf8(f.readAll()).split('\n', Qt::SkipEmptyParts) : QStringList();
    }
    bool logged(const QString &call) const
    {
        for (const QString &l : log())
            if (l.endsWith(call))
                return true;
        return false;
    }
    std::unique_ptr<EsimService> make(MobileService *mobile = nullptr)
    {
        return std::make_unique<EsimService>(makeLpacEsimBackend(m_dir->filePath("lpac"), 20), mobile, nullptr);
    }
    void ready(EsimService &s)
    {
        s.refresh();
        QTRY_COMPARE_WITH_TIMEOUT(s.status(), QString("ready"), kWait);
    }

private Q_SLOTS:
    void init()
    {
        qunsetenv("LPAC_APDU");
        m_dir = std::make_unique<QTemporaryDir>();
        QVERIFY(m_dir->isValid());
        qputenv("FAKE_LPAC_DIR", m_dir->path().toUtf8());
        put("lpac", kFake);
        QVERIFY(QFile::setPermissions(m_dir->filePath("lpac"), QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        put("slot", "2\n");
        put("profiles/" + kOld, "enabled|Vera Travel|Europe 10 GB|operational\n");
        put("profiles/8900000000000000001", "disabled|Factory|Test|test\n");
    }

    // ---- codes and text

    void activationCodes_data()
    {
        QTest::addColumn<QString>("text");
        QTest::addColumn<bool>("valid");
        QTest::addColumn<QString>("server");
        QTest::addColumn<QString>("id");
        QTest::addColumn<bool>("confirm");
        QTest::newRow("plain") << "LPA:1$smdp.example.com$ABC-123" << true << "smdp.example.com" << "ABC-123" << false;
        QTest::newRow("lower case scheme") << "lpa:1$smdp.example.com$abc" << true << "smdp.example.com" << "abc" << false;
        QTest::newRow("no scheme") << "1$smdp.example.com$ABC" << true << "smdp.example.com" << "ABC" << false;
        QTest::newRow("line breaks") << " LPA:1$smdp.example.com\n$ABC \r\n" << true << "smdp.example.com" << "ABC" << false;
        QTest::newRow("percent encoded") << "LPA:1%24smdp.example.com%24ABC" << true << "smdp.example.com" << "ABC" << false;
        QTest::newRow("confirmation") << "LPA:1$smdp.example.com$ABC$$1" << true << "smdp.example.com" << "ABC" << true;
        QTest::newRow("oid") << "LPA:1$smdp.example.com$ABC$1.3.6.1" << true << "smdp.example.com" << "ABC" << false;
        QTest::newRow("no matching id") << "LPA:1$smdp.example.com$" << true << "smdp.example.com" << "" << false;
        QTest::newRow("other version") << "LPA:2$smdp.example.com$ABC" << false << "" << "" << false;
        QTest::newRow("bad server") << "LPA:1$-s evil$ABC" << false << "-sevil" << "ABC" << false;
        QTest::newRow("path in server") << "LPA:1$example.com/x$ABC" << false << "example.com/x" << "ABC" << false;
        QTest::newRow("bad id") << "LPA:1$smdp.example.com$A;B" << false << "smdp.example.com" << "A;B" << false;
        QTest::newRow("web address") << "https://example.com" << false << "" << "" << false;
        QTest::newRow("empty") << "" << false << "" << "" << false;
    }
    void activationCodes()
    {
        QFETCH(QString, text);
        const ActivationCode c = parseActivationCode(text);
        QTEST(c.valid, "valid");
        QTEST(c.server, "server");
        QTEST(c.matchingId, "id");
        QTEST(c.confirmationRequired, "confirm");
    }

    void links()
    {
        QCOMPARE(DeepLink::panelOf("LPA:1$smdp.example.com$ABC"), QString("addesim"));
        QCOMPARE(DeepLink::panelFromArguments({"app", "lpa:1$smdp.example.com$ABC"}), QString("addesim"));
        DeepLink d;
        QSignalSpy asked(&d, &DeepLink::panelRequested);
        d.request("LPA:1$smdp.example.com$ABC");
        QCOMPARE(asked.count(), 1);
        QCOMPARE(d.takeActivationCode(), QString("LPA:1$smdp.example.com$ABC"));
        QCOMPARE(d.takeActivationCode(), QString());       // once
        d.request("tessera-settings://wifi");
        QCOMPARE(d.takeActivationCode(), QString());
    }

    void errorTexts()
    {
        QVERIFY(esimErrorText("es9p_initiate_authentication", "HTTP transport failed").contains("Wi-Fi"));
        QCOMPARE(esimErrorText("es9p_authenticate_client", "The Profile has already been downloaded"),
                 QString("The carrier refused: The Profile has already been downloaded"));
        QVERIFY(esimErrorText("es9p_authenticate_client", "unknown").contains("already have been used"));
        QVERIFY(esimErrorText("es10b_load_bound_profile_package",
                              "load_profile_elements,install_failed_due_to_iccid_already_exists_on_euicc").contains("already on this phone"));
        QVERIFY(esimErrorText("es10c_delete_profile", "disallowed by policy").contains("carrier"));
    }

    void slotChoice()
    {
        const SimSlot card{true, SimSlot::Physical, "8931000000000000003"}, esim{true, SimSlot::Esim, {}}, empty{},
            unknown{true, SimSlot::Unknown, "8931000000000000029F"};
        QCOMPARE(pickEsimSlot({}, kNew), 0);                // one fixed slot: nothing to switch
        QCOMPARE(pickEsimSlot({card}, kNew), 0);
        QCOMPARE(pickEsimSlot({card, esim}, {}), 2);
        QCOMPARE(pickEsimSlot({esim, card}, {}), 1);
        QCOMPARE(pickEsimSlot({empty, unknown}, kNew), 2);  // by its profile, padding ignored
        QCOMPARE(pickEsimSlot({card, empty}, {}), 2);       // the only one that is not a card
        QCOMPARE(pickEsimSlot({empty, empty}, {}), 0);      // undecided
        QCOMPARE(pickPhysicalSlot({card, esim}, 2), 1);
        QCOMPARE(pickPhysicalSlot({empty, esim}, 2), 0);
    }

    // ---- lpac

    void findsTheChipAndItsProfiles()
    {
        auto s = make();
        QCOMPARE(s->status(), QString("idle"));
        ready(*s);
        QCOMPARE(s->eid(), QString("89049032000000000000000000012345"));
        QCOMPARE(s->profiles().size(), 1);                  // the test profile is not a line
        QCOMPARE(s->profiles().first().title(), QString("Vera Travel"));
        QCOMPARE(s->profiles().first().enabled, true);
        QCOMPARE(s->summary(), QString("Vera Travel"));
        const QStringList calls = log();
        QCOMPARE(calls.value(0), QString("qmi_qrtr 1 chip info"));
        QCOMPARE(calls.value(1), QString("qmi_qrtr 2 chip info"));
        QCOMPARE(calls.value(2), QString("qmi_qrtr 2 profile list"));
        QTRY_VERIFY_WITH_TIMEOUT(logged("2 notification process -a -r"), kWait);   // what an earlier run could not send
    }

    void noChipNoToolNoOutput()
    {
        put("slot", "9\n");
        auto s = make();
        s->refresh();
        QTRY_COMPARE_WITH_TIMEOUT(s->status(), QString("none"), kWait);
        QVERIFY(!s->download("smdp.example.com", "ABC", {}));
        put("silent", "");
        s->refresh();
        QTRY_COMPARE_WITH_TIMEOUT(s->status(), QString("none"), kWait);
        EsimService gone(makeLpacEsimBackend(m_dir->filePath("not-there"), 20), nullptr, nullptr);
        gone.refresh();
        QTRY_COMPARE_WITH_TIMEOUT(gone.status(), QString("none"), kWait);
    }

    void downloadAsksThenInstalls()
    {
        MobileService mobile(makeMockModemBackend());
        auto s = make(&mobile);
        ready(*s);
        QSignalSpy preview(s.get(), &EsimService::previewReady), done(s.get(), &EsimService::finished);
        QVERIFY(!s->download("not a server", "ABC", {}));
        QVERIFY(s->download(" smdp.example.com ", "ABC", {}));
        QCOMPARE(s->busy(), QString("download"));
        QVERIFY(!s->enable(kOld));                         // one operation at a time
        QTRY_COMPARE_WITH_TIMEOUT(preview.count(), 1, kWait);
        QCOMPARE(preview.first().at(0).toString(), QString("Harbor Mobile"));
        QCOMPARE(preview.first().at(1).toString(), QString("Unlimited"));
        QVERIFY(s->canCancel());
        QVERIFY(!QFile::exists(m_dir->filePath("profiles/" + kNew)));      // nothing before the answer
        s->answerPreview(true);
        QTRY_COMPARE_WITH_TIMEOUT(done.count(), 1, kWait);
        QCOMPARE(done.first().at(1).toBool(), true);
        QCOMPARE(done.first().at(3).toString(), kNew);
        QCOMPARE(s->profiles().size(), 2);
        QVERIFY(logged("profile download -p -s smdp.example.com -m ABC -i " + mobile.imei()));
        QTRY_VERIFY_WITH_TIMEOUT(log().filter("notification process").size() >= 2, kWait);
    }

    void downloadDeclined()
    {
        auto s = make();
        ready(*s);
        QSignalSpy preview(s.get(), &EsimService::previewReady), done(s.get(), &EsimService::finished);
        QVERIFY(s->download("smdp.example.com", "ABC", {}));
        QTRY_COMPARE_WITH_TIMEOUT(preview.count(), 1, kWait);
        s->answerPreview(false);
        QTRY_COMPARE_WITH_TIMEOUT(done.count(), 1, kWait);
        QCOMPARE(done.first().at(1).toBool(), false);
        QCOMPARE(done.first().at(2).toString(), QString());                // cancelled, not an error
        QCOMPARE(s->profiles().size(), 1);
        QCOMPARE(s->busy(), QString());
    }

    void confirmationCode()
    {
        auto s = make();
        ready(*s);
        QSignalSpy preview(s.get(), &EsimService::previewReady), done(s.get(), &EsimService::finished), code(s.get(), &EsimService::codeNeeded);
        connect(s.get(), &EsimService::previewReady, s.get(), [&] { s->answerPreview(true); });
        QVERIFY(s->download("smdp.example.com", "CONFIRM", {}));
        QTRY_COMPARE_WITH_TIMEOUT(code.count(), 1, kWait);
        QCOMPARE(done.count(), 0);
        QVERIFY(s->download("smdp.example.com", "CONFIRM", "4711"));
        QTRY_COMPARE_WITH_TIMEOUT(done.count(), 1, kWait);
        QCOMPARE(done.first().at(1).toBool(), true);
    }

    void carrierRefuses()
    {
        auto s = make();
        ready(*s);
        QSignalSpy done(s.get(), &EsimService::finished);
        QVERIFY(s->download("smdp.example.com", "USED", {}));
        QTRY_COMPARE_WITH_TIMEOUT(done.count(), 1, kWait);
        QCOMPARE(done.first().at(1).toBool(), false);
        QVERIFY(done.first().at(2).toString().contains("already been downloaded"));
    }

    // Turning an eSIM on re-reads the card (flag 1) and moves the modem to its slot; deleting the one in use
    // turns it off first and moves the modem back to the physical SIM.
    void switchAndDeleteFollowTheSlot()
    {
        put("profiles/" + kOld, "disabled|Vera Travel|Europe 10 GB|operational\n");
        MobileService mobile(makeMockModemBackend());
        auto s = make(&mobile);
        ready(*s);
        QVERIFY(s->physicalPresent());
        QVERIFY(s->physicalActive());
        QSignalSpy done(s.get(), &EsimService::finished);
        QVERIFY(s->enable(kOld));
        QTRY_COMPARE_WITH_TIMEOUT(done.count(), 1, kWait);
        QVERIFY(done.first().at(1).toBool());
        QVERIFY(logged("profile enable " + kOld + " 1"));
        QCOMPARE(mobile.modemInfo().primarySlot, 2);
        QVERIFY(!s->physicalActive());
        QCOMPARE(s->activeTitle(), QString("Vera Travel"));

        QVERIFY(s->remove(kOld));
        QTRY_COMPARE_WITH_TIMEOUT(done.count(), 2, kWait);
        QVERIFY2(done.last().at(1).toBool(), qPrintable(done.last().at(2).toString()));
        QVERIFY(logged("profile disable " + kOld + " 1"));
        QVERIFY(logged("profile delete " + kOld));
        QCOMPARE(s->profiles().size(), 0);
        QCOMPARE(mobile.modemInfo().primarySlot, 1);
    }

    void chipsWithoutTheRefreshFlag()
    {
        put("profiles/" + kOld, "disabled|Vera Travel|Europe 10 GB|operational\n");
        put("noflag", "");
        auto s = make();
        ready(*s);
        QSignalSpy done(s.get(), &EsimService::finished);
        QVERIFY(s->enable(kOld));
        QTRY_COMPARE_WITH_TIMEOUT(done.count(), 1, kWait);
        QVERIFY(done.first().at(1).toBool());
        QVERIFY(logged("profile enable " + kOld + " 0"));
    }

    // Offline the change still counts; the carrier is told on the next look.
    void carrierIsToldLater()
    {
        put("offline", "");
        auto s = make();
        ready(*s);
        QSignalSpy done(s.get(), &EsimService::finished);
        QVERIFY(s->disable(kOld));
        QTRY_COMPARE_WITH_TIMEOUT(done.count(), 1, kWait);
        QVERIFY(done.first().at(1).toBool());
        QTRY_VERIFY_WITH_TIMEOUT(log().filter("notification").size() >= 2, kWait);
        const qsizetype before = log().filter("notification").size();
        QVERIFY(QFile::remove(m_dir->filePath("offline")));
        s->refresh();
        QTRY_VERIFY_WITH_TIMEOUT(log().filter("notification").size() > before, kWait);
    }

    // ---- the pages' models

    // Rows move and change in place; nothing is rebuilt.
    void listKeepsItsRows()
    {
        const EsimProfile a{"1", {}, "A", {}, true}, b{"2", {}, "B", {}, false}, d{"3", {}, "C", {}, false};
        EsimModel m;
        m.setList({a, b});
        QSignalSpy reset(&m, &QAbstractItemModel::modelReset), inserted(&m, &QAbstractItemModel::rowsInserted),
            moved(&m, &QAbstractItemModel::rowsMoved), removed(&m, &QAbstractItemModel::rowsRemoved), data(&m, &QAbstractItemModel::dataChanged);
        m.setList({a, b});
        QCOMPARE(data.count() + inserted.count() + moved.count() + removed.count(), 0);
        m.setList({b, a, d});
        QCOMPARE(moved.count(), 1);
        QCOMPARE(inserted.count(), 1);
        EsimProfile named = b;
        named.nickname = "Work";
        m.setList({named, d});
        QCOMPARE(removed.count(), 1);
        QCOMPARE(data.count(), 1);
        QCOMPARE(m.data(m.index(0), EsimModel::TitleRole).toString(), QString("Work"));
        QCOMPARE(m.data(m.index(1), EsimModel::IccidRole).toString(), QString("3"));
        QCOMPARE(reset.count(), 0);
    }

    void formTakesCodesApart()
    {
        auto s = make();
        ready(*s);
        EsimForm f;
        f.setService(s.get());
        QVERIFY(!f.canAdd());
        f.setLink("LPA:1$smdp.example.com$ABC");
        QCOMPARE(f.server(), QString("smdp.example.com"));
        QCOMPARE(f.code(), QString("ABC"));
        QVERIFY(f.canAdd());
        QCOMPARE(s->busy(), QString());                    // a link starts nothing
        f.setServer("LPA:1$rsp.example.org$XYZ$$1");       // pasted into the wrong field
        QCOMPARE(f.server(), QString("rsp.example.org"));
        QCOMPARE(f.code(), QString("XYZ"));
        // This code says it needs a confirmation code: ask before the carrier is.
        QSignalSpy wanted(&f, &EsimForm::confirmationNeeded);
        f.add();
        QCOMPARE(wanted.count(), 1);
        QCOMPARE(s->busy(), QString());
        QVERIFY(!logged("profile download"));
        EsimForm bad;
        bad.setService(s.get());
        bad.setLink("LPA:nonsense");
        QVERIFY(!bad.error().isEmpty());
        QVERIFY(!bad.canAdd());
    }

    void switchFallsBackWhenTheChipRefuses()
    {
        put("profiles/" + kOld, "disabled|Vera Travel|Europe 10 GB|operational\n");
        auto s = make();
        ready(*s);
        EsimLine line;
        line.setService(s.get());
        line.setIccid(kOld);
        QCOMPARE(line.title(), QString("Vera Travel"));
        QVERIFY(!line.inUse());
        QVERIFY(QFile::remove(m_dir->filePath("profiles/" + kOld)));     // the chip no longer has it
        line.setInUse(true);
        QVERIFY(line.inUse());                             // follows the finger ...
        QTRY_VERIFY_WITH_TIMEOUT(!line.busy(), kWait);
        QVERIFY(!line.inUse());                            // ... until the chip says no
        QVERIFY(!line.error().isEmpty());
        QVERIFY(!s->switchError().isEmpty());
    }

    void leavingDuringTheQuestionInstallsNothing()
    {
        auto s = make();
        ready(*s);
        QSignalSpy preview(s.get(), &EsimService::previewReady);
        QVERIFY(s->download("smdp.example.com", "ABC", {}));
        QTRY_COMPARE_WITH_TIMEOUT(preview.count(), 1, kWait);
        s.reset();
        QVERIFY(!QFile::exists(m_dir->filePath("profiles/" + kNew)));
    }
};

QTEST_GUILESS_MAIN(TstEsim)
#include "tst_esimservice.moc"
