import QtQuick
import QtTest
import Tessera.Core

Item {
    id: root
    width: 393
    height: 851

    Rectangle {
        id: backdrop
        anchors.fill: parent
        color: "red"
    }
    Material {
        id: material
        x: 20
        y: 30
        width: 200
        height: 100
        radius: 20
        source: backdrop
    }
    SpringValue {
        id: spring
        preset: Motion.snappy
    }
    Rectangle {
        id: behaved
        width: 10
        height: 10
        Behavior on x { SpringBehavior { preset: Motion.snappy } }
    }
    Item {
        id: slotHost
        anchors.fill: parent
        ShellSlot {
            id: slot
            name: "test-slot"
            sourceComponent: Component { Item { objectName: "slotted" } }
        }
    }
    AppIcon {
        id: icon
        appId: "org.tessera.mock.phone"
    }
    Icon {
        id: glyph
        name: "call-start-symbolic"
        color: "white"
    }
    Rectangle {
        id: resourceIconHost
        x: 100
        y: 300
        width: 48
        height: 48
        color: "black"
        Icon {
            id: resourceGlyph
            anchors.fill: parent
            size: 48
            name: ":/qt/qml/Tessera/Core/assets/glyphs/dot.svg"
            color: "white"
        }
    }

    TestCase {
        name: "Core"
        when: windowShown

        function init() { ShellState.reset() }

        function test_themeFollowsDarkMode() {
            ShellState.darkMode = false
            compare(Theme.label, "#000000")
            ShellState.darkMode = true
            compare(Theme.label, "#ffffff")
            verify(Theme.background !== undefined)
            ShellState.darkMode = false
        }

        function test_themeDevice() {
            compare(Theme.screenWidth, 393)
            compare(Theme.screenHeight, 851)
            compare(Theme.safeArea.top, Theme.statusBarHeight)
            verify(Theme.cutout.width > 0)
            compare(Theme.appArea.y, Theme.statusBarHeight)
            compare(Theme.body.pixelSize, 17)
            compare(Theme.fontFamily, Qt.fontFamilies().indexOf("Inter") >= 0 ? "Inter" : "sans-serif")
            fuzzyCompare(Theme.radius.icon(60), 13.5, 0.01)
        }

        function test_requestedThemeTokens() {
            verify(Theme.grid.rowHeight > Theme.iconSize.app)
            verify(Theme.grid.top >= Theme.safeArea.top)
            verify(Theme.grid.dockHeight > Theme.iconSize.dock)
            verify(Theme.grid.dockInset > 0)
            verify(Theme.grid.edgeZone > 0 && Theme.grid.edgeZone < Theme.grid.cellWidth)
            compare(Theme.grid.cellGap, Theme.spacing.l)
            compare(Theme.folder.columns, 3)
            verify(Theme.folder.cellHeight > Theme.folder.cellWidth * 0.8)
            verify(Theme.folder.padding > 0)
            verify(Theme.badge.height > 0 && Theme.badge.fontSize > 0)
            compare(Theme.veil.card.a, 0.16)
            verify(Theme.veil.appTile > 0 && Theme.veil.thumbnail > Theme.veil.appTile)
            verify(Theme.call.buttonSize > 0 && Theme.call.avatarSize > Theme.call.buttonSize)
            verify(Theme.nightShiftTint.a > 0)
        }

        function test_clockFollowsSessionLocale() {
            var old = Session.locale
            Session.locale = "en-US"
            compare(Clock.use24h, false)
            Session.locale = "de-DE"
            compare(Clock.use24h, true)
            Session.locale = old
        }

        function test_settingsStoreFromQml() {
            SettingsStore.setValue("qmltest.answer", 42)
            compare(SettingsStore.value("qmltest.answer"), 42)
            SettingsStore.remove("qmltest.answer")
            compare(SettingsStore.value("qmltest.answer", "none"), "none")
        }

        function test_badgesAndLinksFromQml() {
            Badges.set("org.example.chat", 5)
            compare(Badges.counts["org.example.chat"], 5)
            Badges.clear()
            verify(SettingsLinks.open("bluetooth"))
            compare(SettingsLinks.lastPanel, "bluetooth")
            verify(!SettingsLinks.open("nope"))
        }

        function test_motionHelpers() {
            compare(Motion.clamp(5, 0, 1), 1)
            compare(Motion.mix(0, 10, 0.5), 5)
            compare(Motion.map(15, 10, 20, 0, 100), 50)
            verify(Motion.project(0, 1000) > 100)
            var rb = Motion.rubberBand(1000, 100)
            verify(rb > 0 && rb < 100)
            var q = Motion.qtSpring(Motion.standard)
            verify(q.spring > 0.5 && q.spring < 5)
            verify(q.damping > 0 && q.damping < 1)
        }

        function test_springValueFromQml() {
            compare(spring.response, Motion.snappy.response)
            compare(spring.dampingFraction, Motion.snappy.dampingFraction)
            spring.snapTo(0)
            spring.animateTo(100)
            verify(spring.running)
            tryCompare(spring, "value", 100, 3000)
            verify(!spring.running)
        }

        function test_springBehavior() {
            behaved.x = 100
            tryCompare(behaved, "x", 100, 3000)
        }

        // Motion spec 2.3 presets (C5) and 7.1 reduce motion / instant switch (C1).
        function test_motionPresets() {
            var expect = { push: [0.42, 1.0], page: [0.35, 1.0], bounceBack: [0.50, 1.0], momentum: [0.45, 0.80],
                           fade: [0.30, 1.0], keyboard: [0.38, 1.0], ccExpand: [0.40, 0.86], ccPress: [0.25, 0.75],
                           sliderRelease: [0.30, 0.60], press: [0.22, 0.75], thumb: [0.35, 0.72], lens: [0.30, 0.65],
                           popIn: [0.38, 0.80], popOut: [0.28, 1.0], smooth: [0.50, 1.0], bouncy: [0.50, 0.70] }
            for (var k in expect) {
                compare(Motion[k].response, expect[k][0], k)
                compare(Motion[k].dampingFraction, expect[k][1], k)
            }
            compare(Motion.reducedPreset(Motion.bouncy).dampingFraction, 1.0)
            compare(Motion.reducedPreset(Motion.bouncy).response, 0.5)
            compare(Motion.reducedPreset({ response: 0.3, dampingFraction: 1.2 }).dampingFraction, 1.2)
        }

        function test_reduceMotionKeepsDurations() {
            compare(Motion.normal, 250)
            ShellState.reduceMotion = true
            compare(Motion.normal, 250)          // fades are the reduced form: not shortened
            compare(Motion.effective(Motion.bouncy).dampingFraction, 1.0)
            compare(spring.effectiveDampingFraction, 1.0)
            ShellState.reduceMotion = false
            compare(Motion.effective(Motion.bouncy).dampingFraction, 0.7)
            Session.instantAnimations = true
            compare(Motion.normal, 0)
            compare(Motion.timeScale, 0)
            spring.snapTo(0)
            spring.animateTo(40)
            compare(spring.value, 40)
            behaved.x = 0
            tryCompare(behaved, "x", 0, 200)
            behaved.x = 70
            tryCompare(behaved, "x", 70, 200)     // first tick
            Session.instantAnimations = false
            compare(Motion.normal, 250)
        }

        function test_materialFallsBackInSoftware() {
            // ctest runs on the software renderer: no shaders, opaque-ish fallback tint.
            if (GraphicsInfo.api !== GraphicsInfo.Software)
                skip("GL renderer: Material uses real blur here")
            compare(material.effectsAvailable, false)
            verify(material.visible)
        }

        function test_shellSlot() {
            verify(slot.item !== null)
            compare(slot.item.objectName, "slotted")
            compare(slot.item.width, root.width)
            compare(Registry.object("slot.test-slot"), slot.item)
            Session.disabledSlots = ["test-slot"]
            compare(slot.item, null)
            Session.disabledSlots = []
            verify(slot.item !== null)
        }

        function test_icons() {
            verify(icon.source.indexOf("image://tessera/appicon/org.tessera.mock.phone") === 0)
            compare(icon.width, Theme.iconSize.app)
            var img = icon.children[0]
            tryCompare(img, "status", Image.Ready)
            var g = glyph.children[0]
            tryCompare(g, "status", Image.Ready)
        }

        // Module asset SVGs (Qt resource paths) render through Icon (foundations F-1).
        function test_resourceIcon() {
            var img = resourceGlyph.children[0]
            tryCompare(img, "status", Image.Ready)
            verify(img.implicitWidth > 0)
            var grabbed = grabImage(resourceIconHost)
            // White dot in the centre of a black square: not transparent / not the backdrop.
            var c = grabbed.pixel(Math.floor(grabbed.width / 2), Math.floor(grabbed.height / 2))
            verify(c.r > 0.9 && c.g > 0.9 && c.b > 0.9, "centre pixel " + c)
        }

        function test_clockIsFrozenInTests() {
            verify(Clock.frozen)
            compare(Clock.time, "10:30")
        }

        function test_haptics() {
            var before = Haptics.eventCount
            Haptics.impact(Haptics.Light)
            compare(Haptics.eventCount, before + 1)
            compare(Haptics.lastEvent, "impact-light")
        }

        function test_backdropsSingleton() {
            Backdrops.underlay = backdrop
            compare(Backdrops.underlay, backdrop)
            Backdrops.underlay = null
        }
    }
}
