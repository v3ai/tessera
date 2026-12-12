import QtQuick
import QtTest
import Tessera.Kit
import TesseraApp.Settings

// The eSIM pages against the mock chip (one eSIM, off) and the mock modem (physical SIM in slot 1).
TestCase {
    id: tc
    name: "SettingsEsim"
    width: 393
    height: 807
    visible: true
    when: windowShown

    Component {
        id: stackComp
        NavigationStack {
            width: 393
            height: 807
            initialItem: Component { RootPage { } }
        }
    }

    property var nav: null

    function findChild(item, name) {
        if (!item)
            return null
        if (item.objectName === name)
            return item
        for (let i = 0; i < item.children.length; ++i) {
            const r = findChild(item.children[i], name)
            if (r)
                return r
        }
        return null
    }
    function open(panel) {
        nav = createTemporaryObject(stackComp, tc)
        verify(nav)
        wait(250)
        verify(findChild(nav, "rootPage").open(panel))
        tryCompare(nav, "progress", 1, 3000)
        wait(150)
        return nav.currentPage
    }
    function settle(depth) {
        tryCompare(nav, "depth", depth, 3000)
        tryCompare(nav, "progress", 1, 3000)
        wait(150)
        return nav.currentPage
    }
    function type(item, text) {
        item.forceActiveFocus()
        for (let i = 0; i < text.length; ++i)
            keyClick(text[i])
    }
    function value(page, row) { return findChild(findChild(page, row), "rowValue").text }

    // In order: the mock chip keeps its profiles between the tests.
    function test_1_mobileDataLeadsToEsim() {
        const p = open("mobile")
        tryCompare(EsimService, "status", "ready", 3000)
        compare(value(p, "esimRow"), "Off")
        mouseClick(findChild(p, "esimRow"))
        const e = settle(3)
        compare(e.objectName, "esimPage")
        compare(value(e, "physicalSimRow"), "In Use")
        compare(value(e, "esim-8931000000000000011"), "Off")
        const eid = findChild(e, "eidRow")
        compare(eid.subtitle, "89049032000000000000000000012345")
        mouseClick(eid)
        compare(eid.value, "Copied")
    }

    function test_2_addFromLink() {
        DeepLink.request("LPA:1$smdp.example.com$ABC-123")
        const p = open("addesim")
        compare(nav.depth, 4)                                  // Mobile Data > eSIM > Add eSIM
        compare(p.form.server, "smdp.example.com")
        compare(p.form.code, "ABC-123")
        compare(EsimService.busy, "")                          // nothing starts on its own
        tryCompare(EsimService, "status", "ready", 3000)
        const add = findChild(p, "addEsimButton")
        compare(add.enabled, true)
        add.clicked()
        const ask = findChild(p, "esimPreviewAlert")
        tryVerify(() => ask.presented, 3000)
        compare(ask.title, "Add “Harbor Mobile”?")
        ask.triggered(1)
        ask.dismiss()
        const done = findChild(p, "esimDoneAlert")
        tryVerify(() => done.presented, 3000)
        done.dismiss()
        done.triggered(1)                                      // Use Now
        const e = settle(3)
        tryCompare(EsimService, "activeTitle", "Harbor Mobile", 3000)
        tryVerify(() => value(e, "esim-8931000000000000029") === "In Use", 3000)
        compare(value(e, "physicalSimRow"), "Use")
    }

    function test_3_typedDetails() {
        const p = open("addesim")
        const add = findChild(p, "addEsimButton")
        compare(add.enabled, false)
        type(findChild(findChild(p, "esimServer"), "fieldInput"), "smdp.example.com")
        tryCompare(add, "enabled", true, 3000)
        type(findChild(findChild(p, "esimCode"), "fieldInput"), "USED")
        add.clicked()
        tryVerify(() => p.form.error !== "", 3000)
        verify(findChild(p, "addEsimError").visible)
        // the carrier wants a confirmation code
        p.form.code = "CONFIRM"
        add.clicked()
        const code = findChild(p, "esimCodeAlert")
        tryVerify(() => code.presented, 3000)
        code.dismiss()
        p.form.addWithConfirmation("1234")
        const ask = findChild(p, "esimPreviewAlert")
        tryVerify(() => ask.presented, 3000)
        ask.dismiss()
        ask.triggered(0)                                       // Cancel
        tryCompare(EsimService, "busy", "", 3000)
        compare(p.form.error, "")
        // a whole code in one field fills both
        p.form.code = "LPA:1$rsp.example.org$XYZ"
        compare(findChild(p, "esimServer").text, "rsp.example.org")
        compare(findChild(p, "esimCode").text, "XYZ")
        compare(p.form.server, "rsp.example.org")
        compare(p.form.code, "XYZ")
    }

    function test_4_physicalSimAgain() {
        const e = open("esim")
        tryCompare(EsimService, "status", "ready", 3000)
        mouseClick(findChild(e, "physicalSimRow"))
        tryCompare(EsimService, "physicalActive", true, 3000)
        compare(value(e, "physicalSimRow"), "In Use")
    }

    function test_5_nameAndDelete() {
        const e = open("esim")
        mouseClick(findChild(e, "esim-8931000000000000029"))
        const p = settle(4)
        compare(p.objectName, "esimProfilePage")
        compare(p.title, "Harbor Mobile")
        const name = findChild(p, "esimName")
        type(findChild(name, "fieldInput"), "Work")
        name.accepted()
        tryCompare(p, "title", "Work", 3000)
        tryCompare(EsimService, "busy", "", 3000)
        const confirm = findChild(p, "deleteEsimConfirm")
        findChild(p, "deleteEsimRow").clicked()
        tryVerify(() => confirm.presented, 3000)
        confirm.dismiss()
        confirm.triggered(1)
        settle(3)
        compare(EsimService.count, 1)
    }

    function test_6_searchFindsIt() {
        open("wifi")
        nav.popToRoot()
        tryCompare(nav, "depth", 1, 3000)
        const root = findChild(nav, "rootPage")
        root.query = "esim"
        verify(root.results.find(x => x.panel === "esim"))
        verify(root.results.find(x => x.panel === "addesim"))
        root.query = ""
    }
}
