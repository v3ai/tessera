import QtQuick
import QtTest
import Tessera.Core
import Tessera.Wallpaper

Item {
    width: 393
    height: 851

    Wallpaper { id: home; anchors.fill: parent }
    Wallpaper { id: lock; anchors.fill: parent; variant: "lock" }
    // Untouched instance: dim/zoom keep their automatic ShellState bindings.
    Wallpaper { id: auto; anchors.fill: parent }

    Component { id: thumb; WallpaperThumbnail { width: 96; height: 208 } }
    SignalSpy { id: tiltSpy; target: Parallax; signalName: "changed" }

    TestCase {
        name: "Wallpaper"
        when: windowShown

        function init() { ShellState.reset(); WallpaperStore.reset(); Parallax.simulate(false) }
        function cleanup() { ShellState.reset(); WallpaperStore.reset(); Parallax.simulate(false) }

        // The Settings app writes wallpaper.home / wallpaper.lock into settings.json: the shell shows it at once.
        function test_settingsAppChangesWallpaperLive() {
            verify(ExternalSettings.begin())
            compare(WallpaperStore.homeId, "dusk")
            ExternalSettings.writeJson("wallpaper.home", "tides")
            tryCompare(WallpaperStore, "homeId", "tides", 3000 * Session.timeoutScale)
            tryCompare(home, "wallpaperId", "tides", 3000 * Session.timeoutScale)
            compare(WallpaperStore.lockId, "dusk")
            compare(lock.wallpaperId, "dusk")
            ExternalSettings.writeJson("wallpaper.lock", "glow")
            tryCompare(WallpaperStore, "lockId", "glow", 3000 * Session.timeoutScale)
            tryCompare(lock, "wallpaperId", "glow", 3000 * Session.timeoutScale)
            compare(WallpaperStore.homeId, "tides")
            // An id the shell does not know leaves the selection alone.
            ExternalSettings.writeJson("wallpaper.home", "no-such-wallpaper")
            wait(150)
            compare(WallpaperStore.homeId, "tides")
            ExternalSettings.end()
        }
        function test_api() {
            compare(home.variant, "home")
            compare(lock.variant, "lock")
            compare(home.dim, 0)
            compare(home.zoom, 1.0)
        }
        function test_dim() {
            home.dim = 0.5
            var veil = home.children[home.children.length - 1]
            verify(veil.visible)
            compare(veil.opacity, 0.5)
            home.dim = 0
            verify(!veil.visible)
        }
        function test_autoDimFollowsShellState() {
            compare(auto.dim, 0)
            ShellState.folderOpen = true
            tryVerify(() => Math.abs(auto.dim - 0.35) < 0.01, 3000)
            ShellState.folderOpen = false
            tryVerify(() => auto.dim < 0.01, 3000)
            // Finger-driven: follows searchProgress 1:1.
            ShellState.searchProgress = 0.5
            fuzzyCompare(auto.dim, 0.15, 0.001)
            ShellState.searchProgress = 0
            compare(lock.dim, 0) // the lock variant never auto-dims
        }
        function test_autoZoom() {
            compare(auto.zoom, 1.0)
            ShellState.locked = true
            ShellState.lockProgress = 0
            fuzzyCompare(auto.zoom, 1.1, 0.001)
            ShellState.lockProgress = 0.5
            fuzzyCompare(auto.zoom, 1.05, 0.001)
            ShellState.locked = false
            compare(auto.zoom, 1.0)
            AppWindowModel.addMockWindow("org.tessera.mock.notes")
            tryVerify(() => Math.abs(auto.zoom - 1.1) < 0.01, 3000)
            AppWindowModel.closeAll()
            tryVerify(() => Math.abs(auto.zoom - 1.0) < 0.01, 3000)
        }

        // --- catalog / selection ------------------------------------------
        function test_catalogModel() {
            var m = WallpaperStore.model
            verify(m.rowCount() >= 6)
            compare(WallpaperStore.count, m.rowCount())
            compare(m.data(m.index(0, 0), Qt.UserRole + 1), WallpaperStore.defaultId)
            for (var i = 0; i < m.rowCount(); ++i) {
                var e = WallpaperStore.entry(WallpaperStore.ids()[i])
                compare(e.light.length, 4)
                compare(e.dark.length, 4)
                verify(["mesh", "waves", "orbs"].indexOf(e.style) >= 0)
            }
        }
        function test_separateLockAndHome() {
            compare(WallpaperStore.homeId, "dusk")
            verify(WallpaperStore.setHome("tides"))
            compare(WallpaperStore.idFor("home"), "tides")
            compare(WallpaperStore.idFor("lock"), "dusk")
            verify(WallpaperStore.setLock("glow"))
            compare(WallpaperStore.idFor("lock"), "glow")
            compare(home.wallpaperId, "tides")      // bound to the store
            compare(lock.wallpaperId, "glow")
            compare(home.entry.style, "waves")
            compare(lock.entry.style, "orbs")
            verify(WallpaperStore.setBoth("dunes"))
            compare(home.wallpaperId, "dunes")
            compare(lock.wallpaperId, "dunes")
        }
        function test_unknownIdIgnored() {
            verify(!WallpaperStore.setHome("nope"))
            compare(WallpaperStore.homeId, "dusk")
            compare(WallpaperStore.entry("nope").id, "dusk") // falls back to default
        }
        function test_modelFlagsFollowSelection() {
            var m = WallpaperStore.model
            WallpaperStore.setHome("meadow")
            var row = WallpaperStore.ids().indexOf("meadow")
            compare(m.data(m.index(row, 0), Qt.UserRole + 8), false) // isLock
            compare(m.data(m.index(row, 0), Qt.UserRole + 7), true)          // isHome
        }
        function test_explicitWallpaperIdOverrides() {
            home.wallpaperId = "orchid"
            compare(home.entry.id, "orchid")
            home.wallpaperId = Qt.binding(() => WallpaperStore.homeId)
            compare(home.entry.id, WallpaperStore.homeId)
        }

        // --- light / dark ----------------------------------------------------
        function test_darkPalette() {
            var art = home.children[0]
            home.dark = false
            tryVerify(() => Math.abs(art.c0.r - home.entry.light[0].r) < 0.01, 3000)
            home.dark = true
            tryVerify(() => Math.abs(art.c0.r - home.entry.dark[0].r) < 0.01
                            && Math.abs(art.c0.b - home.entry.dark[0].b) < 0.01, 3000)
            home.dark = Qt.binding(() => ShellState.darkMode)
            ShellState.darkMode = true
            compare(home.dark, true)
            tryVerify(() => Math.abs(art.c0.b - home.entry.dark[0].b) < 0.01, 3000)
        }

        // --- parallax ----------------------------------------------------------
        function settleTilt(ax, ay, steps) {
            for (var i = 0; i < steps; ++i)
                Parallax.feed(ax, ay, 33)
        }
        function test_parallaxUnavailableIsInert() {
            verify(!Parallax.available)
            Parallax.feed(5, 5, 33)
            compare(Parallax.x, 0)
            compare(home.children[0].x, -home.range)
        }
        function test_parallaxTilt() {
            var art = home.children[0]
            Parallax.simulate(true)
            verify(Parallax.enabled) // retained by the visible home wallpapers
            Parallax.feed(0, 0, 33)  // rest pose
            settleTilt(3.5, 0, 12)
            verify(Parallax.x > 0.4, "x " + Parallax.x)
            verify(art.x < -home.range, "art moves against the tilt")
            verify(art.x >= -2 * home.range - 0.001, "never leaves the oversize margin")
            settleTilt(-4, 3, 30)
            verify(Parallax.x < 0)
        }
        // A phone lying still: the sensor jitters by a few hundredths of m/s^2. That must not move
        // the wallpaper (each move re-renders every blur of it); a real tilt still does.
        function test_parallaxIgnoresSensorNoise() {
            Parallax.simulate(true)
            Parallax.feed(0, 0, 33)
            tiltSpy.clear()
            for (var i = 0; i < 120; ++i)
                Parallax.feed(i % 2 ? 0.04 : -0.04, i % 3 ? 0.03 : -0.03, 50)
            compare(tiltSpy.count, 0)
            compare(Parallax.x, 0)
            settleTilt(1.0, 0, 6)
            verify(tiltSpy.count > 0)
            verify(Parallax.x > 0.05, "x " + Parallax.x)
        }
        function test_parallaxRestPoseAdapts() {
            Parallax.simulate(true)
            Parallax.feed(0, 0, 33)
            settleTilt(3, 3, 5)
            verify(Math.abs(Parallax.x) > 0.2)
            settleTilt(3, 3, 600) // ~20 s holding the new angle
            verify(Math.abs(Parallax.x) < 0.05, "x " + Parallax.x)
        }
        function test_parallaxOffUnderReduceMotion() {
            Parallax.simulate(true)
            Parallax.feed(0, 0, 33)
            settleTilt(3.5, 0, 12)
            verify(Parallax.x > 0.4)
            ShellState.reduceMotion = true
            tryVerify(() => Math.abs(home.tiltX) < 0.01, 3000)
            tryVerify(() => Math.abs(home.children[0].x + home.range) < 0.1, 3000)
            tryVerify(() => !Parallax.enabled, 1000) // sensor released
            ShellState.reduceMotion = false
        }
        function test_parallaxReleasedWhileAppInFront() {
            Parallax.simulate(true)
            verify(Parallax.enabled)
            ShellState.locked = false
            AppWindowModel.addMockWindow("org.tessera.mock.notes")
            tryVerify(() => ShellState.appVisible, 2000)
            tryVerify(() => !Parallax.enabled, 1000) // home hidden: no sensor; lock is not shown
            AppWindowModel.closeAll()
            tryVerify(() => Parallax.enabled, 2000)
        }
        function test_parallaxSpringsBackOnLaunch() {
            var art = home.children[0]
            Parallax.simulate(true)
            Parallax.feed(0, 0, 33)
            settleTilt(3.5, 0, 15)
            tryVerify(() => Math.abs(home.tiltX) > 0.4, 2000)
            ShellState.locked = false
            AppWindowModel.addMockWindow("org.tessera.mock.notes")
            tryVerify(() => ShellState.appVisible, 2000)
            wait(50)
            verify(Math.abs(home.tiltX) > 0.05, "no snap: " + home.tiltX)
            verify(art.x < -home.range - 0.5)
            tryVerify(() => Math.abs(home.tiltX) < 0.01, 3000)
            AppWindowModel.closeAll()
        }
        function test_selectionCrossfades() {
            home.wallpaperId = "tides"
            var prev = home.children[1]
            home.wallpaperId = "orchid"
            verify(prev.opacity > 0.5, "overlay starts opaque: " + prev.opacity)
            tryVerify(() => prev.opacity === 0, 2000)
            home.wallpaperId = Qt.binding(() => WallpaperStore.homeId)
        }
        function test_thumbnailIsStatic() {
            var t = createTemporaryObject(thumb, null)
            verify(t)
            t.wallpaperId = "tides"
            compare(t.children[0].entry.id, "tides")
            compare(t.children[0].parallaxWanted, false)
            compare(t.children[0].zoom, 1)
        }

        // --- blur (WP-1) -------------------------------------------------------
        function test_blurFollowsFolderAndLibrary() {
            tryVerify(() => auto.blur < 0.001, 3000)          // an earlier test's folder may still be settling
            compare(lock.blur, 0)
            ShellState.folderOpen = true
            verify(auto.blur < 1, "springs in, no jump: " + auto.blur)
            tryVerify(() => auto.blur > 5 && auto.blur < 25, 3000)   // seen in between
            tryVerify(() => Math.abs(auto.blur - 30) < 0.1, 3000)
            ShellState.folderOpen = false
            tryVerify(() => auto.blur < 0.05, 3000)
            ShellState.appLibraryOpen = true
            tryVerify(() => Math.abs(auto.blur - 30) < 0.1, 3000)
            ShellState.appLibraryOpen = false
            tryVerify(() => auto.blur < 0.05, 3000)
            compare(lock.blur, 0)                              // the lock variant never blurs on its own
        }
        function test_searchBlurIsOneToOne() {
            tryVerify(() => auto.blur < 0.001, 3000)
            ShellState.searchProgress = 0.25
            fuzzyCompare(auto.blur, 7.5, 0.001)
            ShellState.searchProgress = 0.8
            fuzzyCompare(auto.blur, 24, 0.001)
            ShellState.searchProgress = 0
            compare(auto.blur, 0)
            ShellState.searchOpen = true
            compare(auto.blur, 30)
            ShellState.searchOpen = false
            compare(auto.blur, 0)
        }
        function test_softwareRendererDimsInstead() {
            tryVerify(() => auto.blur < 0.001 && auto.dim < 0.001, 3000)
            // the test runner uses the software renderer: no GPU effects
            compare(auto.effectsAvailable, false)
            const veil = auto.children[auto.children.length - 1]
            const art = auto.children[0]
            ShellState.searchProgress = 1
            fuzzyCompare(auto.veilOpacity, 0.3 + 0.15, 0.001)   // search dim + blur fallback
            fuzzyCompare(veil.opacity, 0.45, 0.001)
            compare(art.layer.enabled, false)                  // no effect layer on the software path
            ShellState.searchProgress = 0.5
            fuzzyCompare(veil.opacity, 0.15 + 0.075, 0.001)
            // with effects the blur is a layer effect and the veil is the plain dim
            auto.effectsAvailable = true
            verify(art.layer.enabled)
            fuzzyCompare(veil.opacity, 0.15, 0.001)
            ShellState.searchProgress = 0
            verify(!art.layer.enabled)                         // sharp at rest: no layer
            compare(veil.opacity, 0)
            auto.effectsAvailable = Qt.binding(() => GraphicsInfo.api !== GraphicsInfo.Software
                                                      && GraphicsInfo.api !== GraphicsInfo.Unknown
                                                      && !LiveSettings.reduceTransparency)
        }
    }
}
