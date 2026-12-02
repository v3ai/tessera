// Presentation costs and what is behind the keyboard:
// - warm-up: right after it is created the Keyboard draws its panel for a few frames below
//   the screen edge (so the first real show finds its scene graph, glyphs and pipelines
//   built), then hides it again; a real show during the warm-up is not disturbed.
// - keyboard inset (core AppSurfaceView): the app layer's view of a top-level window draws
//   down to the screen edge under the keyboard while the keyboard shortens it, so the
//   keyboard never slides over (or rests on) the black backdrop behind the app layer.
// Kept apart from tst_keyboard.qml: the warm-up only happens once per Keyboard, right after
// it is created.
import QtQuick
import QtTest
import Tessera.Core
import Tessera.Keyboard

Item {
    id: root
    width: 393
    height: 851

    Component {
        id: keyboardComponent
        Keyboard { anchors.fill: parent }
    }
    Component {
        id: surfaceComponent
        AppSurfaceView {
            width: root.width
            height: root.height - 50
        }
    }

    TestCase {
        name: "KeyboardPresent"
        when: windowShown

        function init() {
            ShellState.reset()
        }
        function cleanup() {
            ShellState.reset()
        }

        function test_warmupDrawsOffScreenOnce() {
            const kb = createTemporaryObject(keyboardComponent, root)
            verify(kb)
            const view = kb.view
            let drawnOnScreen = false
            let drawnOffScreen = false
            const watch = function() {
                if (!view.visible)
                    return
                if (view.y >= root.height)
                    drawnOffScreen = true
                else
                    drawnOnScreen = true
            }
            view.visibleChanged.connect(watch)
            view.yChanged.connect(watch)
            watch()
            tryVerify(function() { return kb.warmedUp }, 3000 * Session.timeoutScale, "warm-up done")
            verify(drawnOffScreen, "the panel was drawn below the screen edge")
            verify(!drawnOnScreen, "nothing showed on screen")
            verify(!view.visible, "hidden again after the warm-up")
            compare(kb.presented, false)
            compare(ShellState.keyboardVisible, false)
            compare(ShellState.keyboardHeight, 0)
            // Nothing keeps drawing it afterwards.
            wait(100)
            verify(!view.visible)
        }

        function test_showDuringWarmup() {
            const kb = createTemporaryObject(keyboardComponent, root)
            verify(kb)
            kb.previewVisible = true            // a field wants the keyboard right away
            tryVerify(function() { return Math.abs(kb.view.y - (root.height - kb.view.height)) < 0.5 },
                      3000 * Session.timeoutScale, "slid in")
            tryVerify(function() { return kb.warmedUp }, 3000 * Session.timeoutScale)
            verify(kb.view.visible)
            verify(Math.abs(kb.view.y - (root.height - kb.view.height)) < 0.5, "on screen, not parked below it")
            kb.previewVisible = false
            tryVerify(function() { return !kb.view.visible }, 3000 * Session.timeoutScale, "slid away")
        }

        function test_insetReachesUnderTheKeyboard() {
            const v = createTemporaryObject(surfaceComponent, root, { window: { windowId: 7, appId: "org.tessera.mock.notes",
                                                                                name: "Notes", parentWindowId: -1 } })
            verify(v)
            compare(v.bottomOverhang, 0)
            const placeholder = function() {
                for (let i = 0; i < v.children.length; ++i)
                    if (v.children[i].clip)
                        return v.children[i]
                return null
            }
            const clipper = placeholder()
            verify(clipper)
            compare(clipper.height, v.height)

            ShellState.keyboardHeight = 323
            ShellState.keyboardVisible = true
            compare(v.bottomOverhang, 323)
            compare(clipper.height, v.height + 323, "draws down under the keyboard")

            ShellState.locked = true             // the app is not shortened while locked
            compare(v.bottomOverhang, 0)
            ShellState.locked = false
            v.interactive = false                // switcher cards and the launch zoom: never
            compare(v.bottomOverhang, 0)
            v.interactive = true
            v.window = { windowId: 8, appId: "org.tessera.mock.notes", name: "Dialog", parentWindowId: 7 }
            compare(v.bottomOverhang, 0, "dialogs keep their own size")
            v.window = { windowId: 7, appId: "org.tessera.mock.notes", name: "Notes", parentWindowId: -1 }
            compare(v.bottomOverhang, 323)

            ShellState.keyboardVisible = false
            ShellState.keyboardHeight = 0
            compare(v.bottomOverhang, 0)
            compare(clipper.height, v.height)
        }
    }
}
