// ProgressRing - circular determinate progress (20 / 28 / 44 pt).
//   ProgressRing { size: 28; progress: download.fraction; cancellable: true; onCancelled: download.stop() }
//   ProgressRing { indeterminate: true }        // a Spinner of the same size until the total is known
//
// Track `fill`, progress `tint`, round caps, from 12 o'clock clockwise; stroke max(2.5, size / 10).
// cancellable adds a centre stop square (size / 4); tapping anywhere on the ring (44 pt hit area)
// emits cancelled(). Switching from indeterminate to a value cross-fades over 150 ms.
import QtQuick
import QtQuick.Shapes

Item {
    id: root
    property real size: 28
    property real progress: 0
    property bool indeterminate: false
    property bool cancellable: false
    property color tint: KitTheme.accent
    readonly property real displayedProgress: KitMotion.clamp(fill.value, 0, 1)
    signal cancelled()

    implicitWidth: size
    implicitHeight: size
    Accessible.role: Accessible.ProgressBar
    Accessible.name: qsTr("Progress")

    KitSpring { id: fill; epsilon: 0.0005; preset: KitMotion.progress }
    property bool _ready: false
    Component.onCompleted: {
        fill.snapTo(KitMotion.clamp(progress, 0, 1))
        _ready = true
    }
    onProgressChanged: {
        const p = KitMotion.clamp(progress, 0, 1)
        if (!_ready)
            return
        if (p < fill.value || KitMotion.reduced)
            fill.snapTo(p)
        else
            fill.animateTo(p, fill.velocity)
    }

    readonly property real _stroke: Math.max(2.5, size / 10)

    Spinner {
        objectName: "ringSpinner"
        anchors.centerIn: parent
        size: root.size
        running: root.indeterminate
    }
    Item {
        id: ring
        objectName: "ringProgress"
        anchors.fill: parent
        opacity: root.indeterminate ? 0 : 1
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 150 } }
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: KitTheme.fill
                strokeWidth: root._stroke
                fillColor: "transparent"
                PathAngleArc {
                    centerX: root.size / 2
                    centerY: root.size / 2
                    radiusX: (root.size - root._stroke) / 2
                    radiusY: radiusX
                    startAngle: 0
                    sweepAngle: 360
                }
            }
            ShapePath {
                strokeColor: root.displayedProgress > 0 ? root.tint : "transparent"
                strokeWidth: root._stroke
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                PathAngleArc {
                    centerX: root.size / 2
                    centerY: root.size / 2
                    radiusX: (root.size - root._stroke) / 2
                    radiusY: radiusX
                    startAngle: -90
                    sweepAngle: 360 * root.displayedProgress
                }
            }
        }
        Rectangle {
            objectName: "ringStop"
            visible: root.cancellable
            anchors.centerIn: parent
            width: root.size / 4
            height: width
            radius: width / 6
            color: root.tint
        }
    }
    MouseArea {
        objectName: "ringHitArea"
        enabled: root.cancellable
        anchors.centerIn: parent
        width: Math.max(44, root.size)
        height: width
        onClicked: root.cancelled()
    }
}
