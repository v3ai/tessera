import QtQuick
import QtTest
import Tessera.Core
import Tessera.AppLibrary

// The scroll hint: a shade at the bottom edge only while cards are cut off there.
Item {
    id: top
    width: 393
    height: 640

    AppLibrary { id: library; width: top.width; height: top.height }

    function find(item, name) {
        if (item.objectName === name)
            return item
        for (let i = 0; i < item.children.length; ++i) {
            const r = find(item.children[i], name)
            if (r)
                return r
        }
        return null
    }

    TestCase {
        name: "AppLibraryScrollHint"
        when: windowShown

        function init() {
            ShellState.reset()
            library.height = 640
            find(library, "cardsFlick").contentY = 0
            wait(50)
        }
        function cleanup() { library.height = 640 }

        function test_hintShowsOnAShortScreen() {
            var hint = find(library, "scrollHint")
            var flick = find(library, "cardsFlick")
            verify(flick.contentHeight > flick.height, "the content overflows at 640 pt")
            verify(hint.visible)
            compare(hint.opacity, 1)
            compare(hint.y + hint.height, flick.y + flick.height)
        }
        // Capacity, not overflow: the 851 pt reference area shows three full rows, so
        // no hint even though the fourth row is cut off.
        function test_noHintWhenThreeRowsFit() {
            var hint = find(library, "scrollHint")
            var flick = find(library, "cardsFlick")
            library.height = 851
            tryVerify(function () { return flick.height > 700 })
            verify(flick.contentHeight > flick.height, "still overflows")
            compare(hint.opacity, 0)
            verify(!hint.visible)
        }
        function test_hintGoesAtTheEnd() {
            var hint = find(library, "scrollHint")
            var flick = find(library, "cardsFlick")
            flick.contentY = flick.contentHeight - flick.height
            tryVerify(function () { return !hint.visible })
        }
        function test_noHintWhenEverythingFits() {
            var hint = find(library, "scrollHint")
            var flick = find(library, "cardsFlick")
            library.height = 4000
            tryVerify(function () { return flick.contentHeight <= flick.height })
            verify(!hint.visible)
            compare(hint.opacity, 0)
        }
    }
}
