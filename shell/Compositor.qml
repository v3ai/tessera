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
        // are downsampled (FP4: 3x buffers shown at 2.75x). Rule for every profile, auto included:
        // outputScale = ceil(dpr), the epsilon keeps 2.0000001 at 2 (Session.deriveAutoProfile
        // stores the same value as device.outputScale).
        scaleFactor: Math.max(1, Math.ceil(win.dpr - 0.001))
        // Output pixels apps may cover (status bar excluded). ShellSurfaceItem's
        // built-in maximize handling configures clients to this / scaleFactor,
        // which then equals AppWindowModel's own configure size.
        readonly property int appTop: Math.min(geometry.height, Math.round(Theme.appArea.y * win.dpr))
        availableGeometry: Qt.rect(0, appTop, geometry.width,
                                   Math.min(geometry.height - appTop, Math.round(Theme.appArea.height * win.dpr)))
        window: Window {
            id: win
            objectName: "outputWindow"
            visible: true
            width: Theme.screenWidth
            height: Theme.screenHeight
            color: "black"
            title: Session.productName
            readonly property real dpr: Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 1

            Main {
                anchors.fill: parent
            }

            // Item units per client surface unit (QWaylandQuickItem draws a surface
            // unit as output.scaleFactor / dpr points). AppWindowModel divides its
            // configure sizes by this, so FP4 clients get 360x740 surface units and
            // render 1080 px wide buffers that map 1:1 to the panel.
            Binding {
                target: AppWindowModel
                property: "surfaceScale"
                value: output.scaleFactor / win.dpr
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
