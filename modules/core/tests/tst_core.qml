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
    Glass {
        id: glass
        x: 150
        y: 520
        width: 56
        height: 56
        source: backdrop
    }
    Glass {
        id: glassBar
        x: 20
        y: 600
        width: 300
        height: 64
        source: backdrop
        variant: "clear"
    }
    ScrollPhysics {
        id: scroller
        maximum: 5000
        viewportSize: 807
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
    AppIcon {
        id: calendarIcon
        x: 300
        appId: "org.tessera.mock.calendar"
    }
    // Pressed app icon over white (F-19).
    Rectangle {
        id: pressHost
        x: 200
        y: 300
        width: 60
        height: 60
        color: "white"
        AppIcon {
            id: pressIcon
            anchors.fill: parent
            size: 60
            appId: "org.tessera.mock.phone"
        }
    }
    // Continuous corners (F-12).
    Rectangle {
        id: shapeHost
        x: 20
        y: 400
        width: 100
        height: 100
        color: "white"
        ContinuousRect {
            id: contRect
            anchors.fill: parent
            radius: 24
            color: "black"
        }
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

        // Theme.onAccent: white on every accent fill except the light-mode yellow (it read #000000
        // for blue while its initializer was dropped as a signal handler).
        function test_onAccent() {
            ShellState.darkMode = false
            compare(Theme.accentName, "blue")
            compare(Theme.onAccent, "#ffffff")
            SettingsStore.setValue("appearance.accent", "yellow")
            tryCompare(Theme, "accentName", "yellow")
            compare(Theme.onAccent, "#000000")
            ShellState.darkMode = true
            compare(Theme.onAccent, "#ffffff")
            ShellState.darkMode = false
            SettingsStore.remove("appearance.accent")
            tryCompare(Theme, "accentName", "blue")
            compare(Theme.onAccent, "#ffffff")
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

        // A Material with a MaterialBackdrop blurs what the backdrop blurs; it samples the
        // backdrop only when that is ready (GL) and serves its blur, else it blurs on its own.
        // A source that offers its own backdropSource and backdropDim (a wallpaper) is blurred once
        // for all Materials over it; the underlay and plain items are not.
        function test_materialSharesWallpaperLikeSources() {
            const wall = createTemporaryQmlObject(
                "import QtQuick; Item { width: 200; height: 200; property Item backdropSource: inner; property real backdropDim: 0.25; Item { id: inner; anchors.fill: parent } }",
                root)
            const plain = createTemporaryQmlObject("import QtQuick; Item { width: 200; height: 200 }", root)
            const m = createTemporaryQmlObject(
                "import QtQuick; import Tessera.Core; Material { width: 80; height: 40; kind: 'regular' }", root)
            verify(!m.shared)                       // the underlay
            m.source = plain
            verify(!m.shared)
            m.source = wall
            verify(m.shared)
            compare(m._sourceDim, 0.25)
            wall.backdropDim = 0.5
            compare(m._sourceDim, 0.5)              // a dim ramp is a uniform, not a new blur
            if (GraphicsInfo.api === GraphicsInfo.Software) {
                compare(findChild(m, "sharedPatch"), null)
                compare(m._sharedBlur, null)
            } else {
                tryVerify(() => findChild(m, "sharedPatch") !== null)
                verify(m._sharedBlur !== null)
            }
            verify(!m._usesUnderlay)                // a shared Material never captures the underlay
            m.live = false
            m.refresh()                             // harmless without a capture of its own
        }
        // A full-screen veil at full strength puts an opaque quad under its blur (what it covers
        // is then rejected by the depth test); never while it fades, has round corners or draws
        // the flat fallback.
        function test_materialOccludesAtFullStrength() {
            const m = createTemporaryQmlObject(
                "import QtQuick; import Tessera.Core; Material { width: 200; height: 200; kind: 'overlay'; occlude: true }", root)
            const quad = findChild(m, "materialOccluder")
            verify(quad)
            if (!m.effectsAvailable) {
                verify(!m.occluding)
                verify(!quad.visible)
                return
            }
            tryVerify(() => m.occluding)
            verify(quad.visible)
            compare(quad.color.a, 1)
            m.strength = 0.5
            verify(!m.occluding)
            m.strength = 1
            verify(m.occluding)
            m.radius = 20
            verify(!m.occluding)
            m.radius = 0
            m.occlude = false
            verify(!m.occluding)
            verify(!quad.visible)
        }
        // A veil that covers its whole source is drawn from a cached texture; shaped or partial
        // Materials keep their full-resolution mask edge.
        function test_materialCachesFullSourceVeils() {
            const full = createTemporaryQmlObject(
                "import QtQuick; import Tessera.Core; Material { kind: 'overlay' }", root)
            full.source = backdrop
            full.width = backdrop.width
            full.height = backdrop.height
            const part = createTemporaryQmlObject(
                "import QtQuick; import Tessera.Core; Material { x: 20; y: 20; width: 60; height: 40; kind: 'overlay' }", root)
            part.source = backdrop
            if (!full.effectsAvailable) {
                verify(!full.cached)
                verify(!part.cached)
                return
            }
            tryVerify(() => full.cached)
            verify(!part.cached)
            full.radius = 12
            verify(!full.cached)
        }
        // Backdrops.underlayUsers counts what captures the underlay right now; without effects
        // (software renderer, Reduce Transparency) nothing does.
        function test_underlayUsersCount() {
            const before = Backdrops.underlayUsers
            const m = createTemporaryQmlObject(
                "import QtQuick; import Tessera.Core; Material { width: 80; height: 40; kind: 'regular' }", root)
            const b = createTemporaryQmlObject("import QtQuick; import Tessera.Core; MaterialBackdrop { }", root)
            const live = m.effectsAvailable && m.source === Backdrops.underlay ? 1 : 0
            compare(m._usesUnderlay, live === 1)
            compare(Backdrops.underlayUsers, before + live + (b.ready && b.source === Backdrops.underlay ? 1 : 0))
            m.visible = false
            b.active = false
            compare(Backdrops.underlayUsers, before)
            m.visible = true
            compare(Backdrops.underlayUsers, before + live)
            m.destroy()
            b.destroy()
            tryCompare(Backdrops, "underlayUsers", before)
        }
        function test_materialBackdropWiring() {
            const shared = createTemporaryQmlObject(
                "import QtQuick; import Tessera.Core; MaterialBackdrop { blur: Theme.materials.regular.blur }",
                root)
            shared.source = backdrop
            const m = createTemporaryQmlObject(
                "import QtQuick; import Tessera.Core; Material { width: 80; height: 40; kind: 'regular' }", root)
            compare(m.source, Backdrops.underlay)
            m.backdrop = shared
            compare(m.source, backdrop)
            compare(m.usesBackdrop, shared.ready)
            if (GraphicsInfo.api === GraphicsInfo.Software) {
                verify(!shared.ready)
                compare(findChild(m, "backdropPatch"), null)
            } else {
                verify(m.usesBackdrop)
                verify(findChild(m, "backdropPatch") !== null)
            }
            m.kind = "chrome"           // a blur the backdrop does not serve
            if (Theme.materials.chrome.blur !== shared.blur && Theme.materials.chrome.blur !== shared.secondBlur)
                verify(!m.usesBackdrop)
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

        // Icon pack setting -> pack in the requested URL; names that could leave the folder are ignored.
        function test_appIconPack() {
            SettingsStore.remove("homescreen.iconPack")
            tryCompare(LiveSettings, "iconPack", "")
            compare(icon.effectiveSource, icon.source)
            SettingsStore.setValue("homescreen.iconPack", "line-icons-1")
            tryCompare(icon, "pack", "line-icons-1")
            verify(icon.effectiveSource.endsWith("&pack=line-icons-1"), icon.effectiveSource)
            SettingsStore.setValue("homescreen.iconPack", "../secrets")
            tryCompare(icon, "pack", "")
            SettingsStore.remove("homescreen.iconPack")
        }

        // Icon style setting -> appearance in the requested URL; the calendar asks for Clock's day.
        function test_appIconAppearance() {
            SettingsStore.remove("homescreen.iconStyle")
            SettingsStore.remove("homescreen.iconTint")
            tryCompare(LiveSettings, "iconStyle", "default")
            compare(icon.appearance, "default")
            compare(icon.effectiveSource, icon.source)
            verify(calendarIcon.effectiveSource.indexOf("dynamic=date") > 0)
            verify(calendarIcon.effectiveSource.indexOf("date=2026-06-01") > 0, calendarIcon.effectiveSource)

            SettingsStore.setValue("homescreen.iconStyle", "dark")
            tryCompare(icon, "appearance", "dark")
            verify(icon.effectiveSource.indexOf("appearance=dark") > 0)
            verify(icon.effectiveSource.indexOf("tint=") < 0)

            SettingsStore.setValue("homescreen.iconStyle", "tinted")
            SettingsStore.setValue("homescreen.iconTint", 120)
            tryCompare(icon, "appearance", "tinted")
            verify(icon.effectiveSource.indexOf("appearance=tinted&tint=") > 0, icon.effectiveSource)
            const tint = icon.effectiveSource.split("tint=")[1].substring(0, 6)
            verify(parseInt(tint.substring(2, 4), 16) > parseInt(tint.substring(0, 2), 16), tint) // green hue

            SettingsStore.setValue("homescreen.iconStyle", "auto")
            tryCompare(icon, "appearance", "default")
            ShellState.darkMode = true
            compare(icon.appearance, "dark")
            ShellState.darkMode = false
            compare(icon.appearance, "default")
            SettingsStore.setValue("homescreen.iconStyle", "light") // the Settings app's word for default
            tryCompare(LiveSettings, "iconStyle", "default")

            // Every appearance renders.
            for (const look of ["dark", "tinted", "default"]) {
                SettingsStore.setValue("homescreen.iconStyle", look)
                tryCompare(calendarIcon, "appearance", look)
                const img = calendarIcon.children[0]
                tryCompare(img, "status", Image.Ready)
            }
            SettingsStore.remove("homescreen.iconStyle")
            SettingsStore.remove("homescreen.iconTint")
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

        // F-12: continuous corner on the software renderer. The corner starts curving 1.528 r from
        // the corner, so (30, 0) is only partly covered (a circular r = 24 arc is straight there).
        function test_continuousRect() {
            // black shape on white: covered = 0, uncovered = 1 (red channel)
            var img = grabImage(shapeHost)
            var s = img.width / 100
            function at(x, y) { return img.pixel(Math.floor(x * s), Math.floor(y * s)).r }
            compare(at(50, 1), 0)
            compare(at(50, 50), 0)
            compare(at(1, 1), 1)
            verify(at(30, 0.2) > 0.02, "(30,0) " + at(30, 0.2))
            verify(at(0.2, 30) > 0.02)
            verify(contRect.contains(Qt.point(50, 1)))
            verify(!contRect.contains(Qt.point(2, 2)))
            // Material uses it from 12 pt.
            compare(material.continuous, true)
            var tint = null
            for (var i = 0; i < material.children.length; ++i)
                if (material.children[i].objectName === "materialTint")
                    tint = material.children[i]
            verify(tint && tint.smoothing !== undefined)
            material.radius = 8
            compare(material.continuous, false)
            tint = null
            for (i = 0; i < material.children.length; ++i)
                if (material.children[i].objectName === "materialTint")
                    tint = material.children[i]
            verify(tint && tint.smoothing === undefined)
            material.radius = 20
        }

        // F-19: pressed darkens (masked black veil), never fades to the backdrop.
        function test_appIconPressedDarkens() {
            tryCompare(pressIcon.children[0], "status", Image.Ready)
            var before = grabImage(pressHost)
            var cx = Math.floor(before.width / 2), cy = Math.floor(before.height / 2)
            var c0 = before.pixel(cx, cy)
            pressIcon.pressed = true
            var shade = findChild(pressIcon, "appIconPressedShade")
            compare(shade.opacity, 1)              // on at once
            var after = grabImage(pressHost)
            var c1 = after.pixel(cx, cy)
            compare(c1.a, 1)
            verify(c1.r + c1.g + c1.b < (c0.r + c0.g + c0.b) * 0.8, c0 + " -> " + c1)
            // corner of the host: outside the tile, stays white (masked to the tile)
            var corner = after.pixel(1, 1)
            verify(corner.r > 0.95 && corner.g > 0.95 && corner.b > 0.95, "corner " + corner)
            pressIcon.pressed = false
            verify(shade.opacity > 0)              // fades out
            tryCompare(shade, "opacity", 0, 1000)
        }

        // C3: the scroll engine runs on the animation driver; instantAnimations finishes at once.
        function test_scrollPhysicsDriven() {
            scroller.position = 0
            scroller.release(1000)
            verify(scroller.moving)
            tryVerify(() => !scroller.moving, 5000)
            verify(Math.abs(scroller.position - 499) < 5, scroller.position)
            Session.instantAnimations = true
            scroller.scrollTo(0)
            compare(scroller.position, 0)
            scroller.release(2000)
            compare(scroller.moving, false)
            verify(Math.abs(scroller.position - 998) < 2)
            Session.instantAnimations = false
        }

        // F-16: Glass software fallback colours and the press spring.
        function test_glass() {
            compare(glass.scale, 1)
            compare(glass.effectsAvailable, false)          // software renderer
            compare(glass.fillColor, Theme.glass.lightFallback)
            compare(glass.contentColor, Theme.glass.lightContent)
            compare(glassBar.fillColor, Theme.glass.clearFallback)
            compare(glassBar.contentColor, Theme.glass.darkContent)
            ShellState.darkMode = true
            compare(glass.fillColor, Theme.glass.darkFallback)
            compare(glass.contentColor, Theme.glass.darkContent)
            ShellState.darkMode = false
            glass.tint = Theme.accent
            compare(glass.contentColor, Theme.glass.darkContent)
            glass.tint = "transparent"
            // press: springs up to 1.06 (small element), bars only to 1.02
            compare(glass.pressScale, 1.06)
            compare(glassBar.pressScale, 1.02)
            glass.pressed = true
            verify(glass.scale < 1.06)                       // a spring, not a jump
            tryVerify(() => Math.abs(glass.scale - 1.06) < 0.002, 2000)
            verify(findChild(glass, "glassGlow").opacity > 0)
            glass.pressed = false
            tryVerify(() => Math.abs(glass.scale - 1) < 0.002, 3000)
            tryCompare(findChild(glass, "glassGlow"), "opacity", 0, 2000)
            // Reduce Transparency: opaque, no rim
            SettingsStore.setValue("accessibility.reduceTransparency", true)
            compare(glass.fillColor.a, 1)
            compare(findChild(glass, "glassRim").visible, false)
            SettingsStore.setValue("accessibility.reduceTransparency", false)
        }

        function test_clockIsFrozenInTests() {
            verify(Clock.frozen)
            compare(Clock.time, "10:30")
        }

        // The system time zone changed: refresh() re-reads the time and reformats at once, frozen or not.
        function test_clockRefreshAfterTimeZoneChange() {
            const fake = Session.fakeTime
            const rev = Clock.tzRevision
            Clock.refresh()
            compare(Clock.tzRevision, rev + 1)
            compare(Clock.time, "10:30")               // frozen: the fake local time stays
            Session.fakeTime = ""
            try {
                Clock.now = new Date(2001, 0, 1, 12, 0)
                Clock.refresh()
                verify(Clock.now.getFullYear() > 2001, "re-read the current time")
                const t = Qt.formatTime(Clock.now, Clock.use24h ? "H:mm" : "h:mm")
                compare(Clock.time, t)
            } finally {
                Session.fakeTime = fake
            }
            compare(Clock.time, "10:30")
        }

        // The 1 s tick stops while the screen is off (each tick renders a frame of the
        // dark panel) and `now` is brought up to date as soon as it is back on.
        function test_clockSleepsWithTheScreen() {
            const fake = Session.fakeTime
            Session.fakeTime = ""
            try {
                verify(!Clock.frozen)
                verify(Clock._timer.running)
                ShellState.screenOn = false
                verify(!Clock._timer.running)
                Clock.now = new Date(2001, 0, 1, 12, 0)
                ShellState.screenOn = true
                verify(Clock._timer.running)
                verify(Clock.now.getFullYear() > 2001, "refreshed on wake")
            } finally {
                ShellState.screenOn = true
                Session.fakeTime = fake
            }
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
