// Compositor — the Wayland server + the output window hosting the shell. OWNED BY CORE.
// Loaded by main.cpp. Not used by tessera-shot or tests (they load Main directly).
import QtQuick
import QtQuick.Window
import QtWayland.Compositor
import QtWayland.Compositor.XdgShell
import Tessera.Core

WaylandCompositor {
    id: compositor
    socketName: Session.socketName

    WaylandOutput {
        id: output
        sizeFollowsWindow: true
        // Clients render at an integer scale >= our fractional device scale and
        // are downsampled (FP4: 3x buffers shown at 2.75x).
        scaleFactor: Math.max(1, Math.ceil(win.dpr))
        window: Window {
            id: win
            objectName: "outputWindow"
            visible: true
            width: Theme.screenWidth
            height: Theme.screenHeight
            color: "black"
            title: "Tessera"
            readonly property real dpr: Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 1

            Main {
                anchors.fill: parent
            }
        }
    }

    XdgShell {
        onToplevelCreated: (toplevel, xdgSurface) => AppWindowModel.addXdgToplevel(xdgSurface, toplevel)
    }
    // Clients must not draw their own decorations; we draw none either.
    XdgDecorationManagerV1 {
        preferredMode: XdgToplevel.ServerSideDecoration
    }
    TextInputManager {}
    TextInputManagerV3 {}
    QtTextInputMethodManager {}
    IdleInhibitManagerV1 {}
}
