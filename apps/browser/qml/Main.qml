import QtQuick
import Tessera.Kit

// Root of the app: the browser fills the window; the compositor sizes it (393 x 807 pt).
//
// The process outlives its window (BrowserEnv.keepAlive, launcher/launcher.cpp): started with
// `--background` it builds everything and waits unmapped; closing the window only hides it.
// The next launch is then a window map with the page still there, not a process start.
AppWindow {
    id: win
    title: "Browser"
    visible: !BrowserEnv.startHidden

    onClosing: {
        if (BrowserEnv.keepAlive)
            browser.enterBackground()         // while the page is still on screen (its picture)
    }
    Connections {
        target: BrowserEnv
        function onActivateRequested() {
            browser.leaveBackground()
            win.show()
            win.requestActivate()
            BrowserEnv.trace("activated")
        }
        function onCloseRequested() { win.close() }
    }

    BrowserRoot {
        id: browser
        anchors.fill: parent
    }
}
