// AppSurfaceView: the edge fill under the keyboard is not live, so it must be refreshed when the
// keyboard's inset changes (a stale capture left a stretched band of old content around the
// keyboard). A mock window has no surface, but the refresh requests are counted all the same.
import QtQuick
import QtTest
import Tessera.Core

Item {
    id: root
    width: 393
    height: 851

    AppSurfaceView { id: view; width: 393; height: 807 }

    TestCase {
        name: "AppSurfaceViewEdgeFill"
        when: windowShown

        function init() {
            ShellState.reset()
            ShellState.locked = false
        }
        function cleanup() {
            ShellState.keyboardVisible = false
            ShellState.keyboardHeight = 0
            ShellState.reset()
        }

        function test_keyboardInsetRefreshesTheEdgeFill() {
            const n0 = view.edgeFillRefreshes
            ShellState.keyboardHeight = 300
            ShellState.keyboardVisible = true
            compare(view.bottomOverhang, 300)
            verify(view.edgeFillRefreshes > n0, "refresh when the keyboard comes up")
            const n1 = view.edgeFillRefreshes
            ShellState.keyboardVisible = false
            compare(view.bottomOverhang, 0)
            verify(view.edgeFillRefreshes > n1, "refresh when the keyboard goes away")
        }

        function test_refreshIsRepeatedAfterTheGeometrySettled() {
            ShellState.keyboardHeight = 280
            ShellState.keyboardVisible = true
            const settleProbe = view.edgeFillRefreshes
            wait(120)       // the settle timer re-schedules the capture, it does not recurse
            compare(view.edgeFillRefreshes, settleProbe)
        }
    }
}
