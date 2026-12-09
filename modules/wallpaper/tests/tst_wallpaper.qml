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
    SignalSpy { id: idleSpy; target: Parallax; signalName: "idleChanged" }

    TestCase {
        name: "Wallpaper"
        when: windowShown

        function init() { ShellState.reset(); WallpaperStore.reset(); Parallax.simulate(false); tryVerify(() => !home.tiltMoving, 3000) }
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
                verify(["mesh", "waves", "orbs", "solid"].indexOf(e.style) >= 0)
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
            tryVerify(() => art.x < -home.range, 3000, "art moves against the tilt")
            verify(art.x >= -2 * home.range - 0.001, "never leaves the oversize margin")
            settleTilt(-4, 3, 30)
            verify(Parallax.x < 0)
        }
        // A phone lying still: the sensor jitters by a few hundredths of m/s^2. That must not move
        // the wallpaper (each move re-renders every blur of it); a real tilt still does.
        // Published at most 20 times a second (one per active sample); the art glides between targets.
        function test_parallaxRateCapped() {
            Parallax.simulate(true)
            Parallax.feed(0, 0, 33)
            tiltSpy.clear()
            for (let i = 0; i < 90; ++i)            // ~3 s of 30 Hz samples
                Parallax.feed(i < 45 ? 3 : -3, 0, 33)
            verify(tiltSpy.count > 3, "tilt published: " + tiltSpy.count)
            verify(tiltSpy.count <= 62, "at most ~20 Hz: " + tiltSpy.count)
        }
        // Between two published targets the art moves over several frames (a spring, not a jump),
        // monotonically, and at rest it sits on a whole physical pixel and requests no frames.
        function test_parallaxGlidesAndSettlesOnPixel() {
            const art = home.children[0]
            Parallax.simulate(true)
            Parallax.feed(0, 0, 33)
            tryVerify(() => !home.tiltMoving, 2000)
            const x0 = art.x
            settleTilt(3.5, 0, 6)
            const target = home.tiltTargetX
            verify(target < -0.05, "target " + target)
            const seen = []
            let last = art.x
            for (let i = 0; i < 400 && home.tiltMoving; ++i) {
                wait(16)
                verify(art.x <= last + 1e-6, "monotone")
                last = art.x
                if (seen.length === 0 || Math.abs(seen[seen.length - 1] - art.x) > 1e-6)
                    seen.push(art.x)
            }
            // Several distinct intermediate positions, i.e. interpolated over frames.
            verify(seen.length >= 4, "distinct positions while moving: " + seen.length)
            verify(!home.tiltMoving, "stops")
            const frozen = art.x
            wait(100)
            compare(art.x, frozen)                  // no more movement, no more frames
            const px = (art.x + home.range) * home._dpr
            verify(Math.abs(px - Math.round(px)) < 1e-3, "rest on a whole pixel: " + px)
            verify(art.x < x0)
        }
        // The blur captures never depend on the art's position: tilt does not touch what they source.
        function test_tiltDoesNotMoveBackdropSource() {
            const src = home.backdropSource
            Parallax.simulate(true)
            Parallax.feed(0, 0, 33)
            settleTilt(3.5, 0, 10)
            tryVerify(() => !home.tiltMoving, 3000)
            compare(src.x, 0)
            compare(src.y, 0)
        }
        function test_parallaxIgnoresSensorNoise() {
            Parallax.simulate(true)
            Parallax.feed(0, 0, 33)
            tiltSpy.clear()
            for (var i = 0; i < 120; ++i)
                Parallax.feed(i % 2 ? 0.04 : -0.04, i % 3 ? 0.03 : -0.03, 50)
            compare(tiltSpy.count, 0)
            compare(Parallax.x, 0)
            verify(!home.tiltMoving, "dead band: no animation requested")
            settleTilt(1.0, 0, 6)
            verify(tiltSpy.count > 0)
            verify(Parallax.x > 0.05, "x " + Parallax.x)
        }
        // Hand tremor: 8-10 Hz, about a degree of tilt, on a phone held in a hand. The dead band and
        // the low-pass swallow it: nothing published, no spring started, no frame requested.
        function test_parallaxIgnoresHandTremor() {
            Parallax.simulate(true)
            Parallax.feed(0, 0, 33)
            tiltSpy.clear()
            for (var i = 0; i < 400; ++i) {          // ~13 s at 30 Hz
                var ph = i * 33 / 1000 * 2 * Math.PI * 9
                Parallax.feed(0.17 * Math.sin(ph), 0.17 * Math.cos(ph * 0.8), 33)
            }
            compare(tiltSpy.count, 0)
            compare(Parallax.x, 0)
            compare(Parallax.y, 0)
            verify(!home.tiltMoving, "tremor starts no animation")
            verify(Parallax.idle, "sensor drops to the idle rate")
        }
        // The same tremor sampled at the idle rate (4 Hz, 250 ms): aliased, but still inside the dead
        // band, so the sensor stays at the idle rate and nothing is published (no idle/active flapping).
        function test_parallaxIdleRateTremorStaysIdle() {
            Parallax.simulate(true)
            Parallax.feed(0, 0, 33)
            for (var w = 0; w < 100; ++w)
                Parallax.feed(0.15 * Math.sin(w), 0, 33)
            verify(Parallax.idle)
            tiltSpy.clear()
            idleSpy.clear()
            for (var i = 0; i < 160; ++i) {          // ~40 s at 4 Hz
                var ph = i * 250 / 1000 * 2 * Math.PI * 9
                Parallax.feed(0.17 * Math.sin(ph), 0.17 * Math.cos(ph * 0.8), 250)
            }
            compare(tiltSpy.count, 0)
            compare(idleSpy.count, 0, "idle/active did not flap")
            verify(Parallax.idle)
            verify(!home.tiltMoving)
        }
        // A deliberate tilt on top of the same tremor still moves the art smoothly, and wakes the sensor.
        function test_parallaxTiltThroughTremor() {
            Parallax.simulate(true)
            Parallax.feed(0, 0, 33)
            for (var i = 0; i < 100; ++i)
                Parallax.feed(0.15 * Math.sin(i), 0, 33)
            verify(Parallax.idle)
            var count0 = tiltSpy.count
            var xs = []
            for (var j = 0; j < 40; ++j) {
                Parallax.feed(2.5 + 0.15 * Math.sin(j), 0, 33)
                xs.push(Parallax.x)
            }
            verify(!Parallax.idle, "a tilt wakes the sensor")
            verify(tiltSpy.count - count0 > 3, "published steps: " + (tiltSpy.count - count0))
            verify(Parallax.x > 0.4, "x " + Parallax.x)
            for (var k = 1; k < 12; ++k)   // later the rest pose adapts and eases it back
                verify(xs[k] >= xs[k - 1] - 0.04, "follows the tilt without jumping back " + xs.join(","))
            tryVerify(() => !home.tiltMoving, 3000)
            verify(home.children[0].x < -home.range)
        }
        function test_parallaxPausedWhileScreenOff() {
            Parallax.simulate(true)
            verify(Parallax.enabled)
            ShellState.screenOn = false
            tryVerify(() => !Parallax.enabled, 1000)
            ShellState.screenOn = true
            tryVerify(() => Parallax.enabled, 1000)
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
        function findNamed(item, name) {
            if (item.objectName === name)
                return item
            for (const c of item.children) {
                const r = findNamed(c, name)
                if (r)
                    return r
            }
            return null
        }
        // The blur is a cached copy that fades in over the sharp art: the art itself has no
        // layer effect, so zoom, tilt and the blur amount never re-run a blur.
        function test_blurIsACrossfadeOfACachedCopy() {
            const art = auto.children[0]
            const blurred = findNamed(auto, "wallpaperBlurred")
            verify(blurred)
            compare(art.layer.effect, null)
            auto.effectsAvailable = true
            auto.blur = 0
            verify(blurred.opacity < 0.01)
            // Resident but not drawn full-screen: clipped to one point while nothing is blurred.
            const clip = findNamed(auto, "wallpaperBlurredClip")
            verify(clip.clip)
            compare(clip.width, 1)
            compare(clip.height, 1)
            verify(blurred.visible === (Backdrops.wallpaper === auto))
            auto.blur = 15
            compare(clip.width, auto.width)
            compare(clip.height, auto.height)
            fuzzyCompare(blurred.opacity, 0.5, 0.001)
            auto.blur = 30
            compare(blurred.opacity, 1)
            auto.blur = 40                                     // beyond the fixed radius: clamps
            compare(blurred.opacity, 1)
            auto.zoom = 1.1
            compare(blurred.scale, 1.1)                        // follows the zoom as a transform
            compare(art.layer.effect, null)
            auto.blur = Qt.binding(() => auto.autoBlur)
            auto.zoom = Qt.binding(() => auto.autoZoom)
            auto.effectsAvailable = Qt.binding(() => GraphicsInfo.api !== GraphicsInfo.Software
                                                      && GraphicsInfo.api !== GraphicsInfo.Unknown
                                                      && !LiveSettings.reduceTransparency)
        }
        // Materials' shared blurs capture the wallpaper's own backdropSource (no zoom, tilt or
        // animated blur), one capture for all blurs of the wallpaper.
        function test_sharedBlursCaptureTheBackdropSource() {
            const saved = Backdrops.wallpaper
            Backdrops.wallpaper = auto
            const src = auto.backdropSource
            verify(src)
            compare(src.width, auto.width)
            compare(src.height, auto.height)
            const a = Backdrops.acquireBlur(auto, 1.0, 0, 64)
            const b = Backdrops.acquireBlur(auto, 0.5, 0, 64)
            verify(a && b)
            const caps = auto.parent.children.filter(it => it.objectName === "materialSharedCapture")
            compare(caps.length, 1)
            compare(caps[0].sourceItem, src)
            Backdrops.releaseBlur(a)
            Backdrops.releaseBlur(b)
            compare(Backdrops.sharedBlurCount, 0)
            Backdrops.wallpaper = saved
        }
        // The dim is not part of what the shared blurs capture (a dim ramp must not re-blur):
        // the wallpaper reports it and Materials darken their sample by it.
        function test_backdropDimIsReportedNotBlurred() {
            compare(findNamed(auto, "wallpaperBackdropSource").children.length, 1)   // the art only
            auto.dim = 0.2
            compare(auto.backdropDim, auto.veilOpacity)
            verify(Math.abs(auto.backdropDim - 0.2) < 0.001 || !auto.effectsAvailable)
            auto.dim = Qt.binding(() => auto.autoDim)
        }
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
        // The App Library as the home pager shows it (ShellState.appLibraryShown): blur and dim follow
        // the strip 1:1 both ways, with no spring started or held by appLibraryOpen.
        function test_libraryBlurFollowsThePager() {
            tryVerify(() => auto.blur < 0.001 && auto.dim < 0.001, 3000)
            ShellState.appLibraryShown = 0.5
            fuzzyCompare(auto.blur, 15, 0.001)
            fuzzyCompare(auto.dim, 0.175, 0.001)
            ShellState.appLibraryOpen = true                   // released into the library
            ShellState.appLibraryShown = 1
            fuzzyCompare(auto.blur, 30, 0.001)
            fuzzyCompare(auto.dim, 0.35, 0.001)
            ShellState.appLibraryOpen = false                  // swiped back out
            ShellState.appLibraryShown = 0.2
            fuzzyCompare(auto.blur, 6, 0.001)                  // with the strip, not a spring
            fuzzyCompare(auto.dim, 0.07, 0.001)
            ShellState.appLibraryShown = 0
            compare(auto.blur, 0)
            compare(auto.dim, 0)
        }
        function test_softwareRendererDimsInstead() {
            tryVerify(() => auto.blur < 0.001 && auto.dim < 0.001, 3000)
            // the test runner uses the software renderer: no GPU effects
            compare(auto.effectsAvailable, false)
            const veil = auto.children[auto.children.length - 1]
            const blurred = findNamed(auto, "wallpaperBlurred")
            ShellState.searchProgress = 1
            fuzzyCompare(auto.veilOpacity, 0.3 + 0.15, 0.001)   // search dim + blur fallback
            fuzzyCompare(veil.opacity, 0.45, 0.001)
            compare(blurred.visible, false)                    // no blurred copy on the software path
            ShellState.searchProgress = 0.5
            fuzzyCompare(veil.opacity, 0.15 + 0.075, 0.001)
            // with effects the blur is the blurred copy fading in and the veil is the plain dim
            auto.effectsAvailable = true
            fuzzyCompare(blurred.opacity, 0.5, 0.001)
            fuzzyCompare(veil.opacity, 0.15, 0.001)
            ShellState.searchProgress = 0
            verify(blurred.opacity < 0.01)                     // sharp at rest: copy only kept warm
            compare(veil.opacity, 0)
            auto.effectsAvailable = Qt.binding(() => GraphicsInfo.api !== GraphicsInfo.Software
                                                      && GraphicsInfo.api !== GraphicsInfo.Unknown
                                                      && !LiveSettings.reduceTransparency)
        }

        // ---- plain colours
        function test_solidCatalog() {
            verify(WallpaperStore.has("black"))
            verify(WallpaperStore.isSolid("black"))
            verify(WallpaperStore.isSolid("white"))
            verify(!WallpaperStore.isSolid("dusk"))
            compare(WallpaperStore.entry("black").light[0].toString(), "#000000")   // true black
            compare(WallpaperStore.entry("black").dark[0].toString(), "#000000")
            for (const id of ["graphite", "navy", "forest", "plum", "sand", "blush", "mint", "sky", "lavender"])
                verify(WallpaperStore.isSolid(id), id)
            verify(WallpaperStore.has("aurora") && !WallpaperStore.isSolid("aurora"))
        }
        function test_selectSolidColour() {
            compare(WallpaperStore.setBoth("black"), true)
            compare(home.wallpaperId, "black")
            compare(lock.wallpaperId, "black")
            verify(home.solid)
            var solid = findChild(home, "wallpaperSolid")
            verify(solid.visible)
            compare(solid.color.toString(), "#000000")
        }
        function test_customColour() {
            compare(WallpaperStore.customId("#336699"), "color:#336699")
            compare(WallpaperStore.customId("not a colour"), "")
            verify(WallpaperStore.has("color:#A1B2C3"))
            verify(!WallpaperStore.has("color:#12345"))
            compare(WallpaperStore.setHome("color:#336699"), true)
            compare(home.wallpaperId, "color:#336699")
            compare(findChild(home, "wallpaperSolid").color.toString(), "#336699")
            compare(WallpaperStore.setHome("color:zzzzzz"), false)
            compare(WallpaperStore.homeId, "color:#336699")
        }
        // A solid colour has no blur to do and no extra dim in place of it.
        function test_solidSkipsBlur() {
            WallpaperStore.setHome("black")
            auto.effectsAvailable = true
            auto.blur = 30
            verify(!findChild(auto, "wallpaperBlurred").visible)
            compare(auto._blurFrac, 0)
            auto.effectsAvailable = false
            auto.blur = 30
            compare(auto.veilOpacity, 0)               // gradients would add 0.15 here
            auto.effectsAvailable = Qt.binding(() => GraphicsInfo.api !== GraphicsInfo.Software
                                                      && GraphicsInfo.api !== GraphicsInfo.Unknown
                                                      && !LiveSettings.reduceTransparency)
            auto.blur = Qt.binding(() => auto.autoBlur)
        }
        // Status bar contrast: light content over dark colours, dark content over light ones.
        function test_statusBarContrast() {
            WallpaperStore.setHome("black")
            verify(home.artLuminance < 0.01)
            verify(!home.lightArt)
            WallpaperStore.setHome("sand")
            verify(home.lightArt)
            WallpaperStore.setHome("white")
            verify(home.lightArt)
            verify(home.legibilityVeil > 0.15)         // faint veil under the white shell text
            WallpaperStore.setHome("navy")
            verify(!home.lightArt)
            compare(home.legibilityVeil, 0)
            WallpaperStore.setHome("blush")
            verify(home.lightArt)
            home.dark = true
            tryVerify(() => !home.lightArt, 3000)       // the dark appearance dims the pastels
            home.dark = Qt.binding(() => ShellState.darkMode)
            verify(WallpaperStore.luminance("white", false) > 0.99)
            verify(WallpaperStore.luminance("black", false) === 0)
            verify(WallpaperStore.luminance("color:#ffffff", false) > 0.99)
        }
    }
}
