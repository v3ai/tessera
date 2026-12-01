import QtQuick
import Tessera.Kit

// The enrolment progress ring (docs/specs/biometrics.md 8.3): 72 marks, one per 5 degrees, each 3 x 18 pt
// with its inner end at `innerRadius`. A mark that lights pops to 24 pt and springs back (bouncy).
//   FaceRing { ticks: AuthClient.enrolTicks; litColor: KitTheme.green }
Item {
    id: ring
    property var ticks: []               // 72 bools
    property bool allLit: false          // done: the whole ring green
    property real innerRadius: 128
    property color litColor: KitTheme.green
    property color unlitColor: Qt.rgba(1, 1, 1, 0.3)   // the enrolment sheet is always dark
    readonly property int lit: {
        let n = 0
        for (let i = 0; i < ticks.length; ++i)
            if (ticks[i]) ++n
        return allLit ? 72 : n
    }

    width: 2 * (innerRadius + 26)
    height: width

    Repeater {
        model: 72
        delegate: Item {
            id: mark
            required property int index
            readonly property bool on: ring.allLit || (ring.ticks.length > index && ring.ticks[index] === true)
            objectName: "faceMark" + index
            x: ring.width / 2
            y: ring.height / 2
            rotation: index * 5
            transformOrigin: Item.TopLeft
            KitSpring { id: len; value: 18; preset: KitMotion.bouncy; epsilon: 0.05 }
            onOnChanged: if (on) { len.snapTo(24); len.animateTo(18) }
            Rectangle {
                x: -1.5
                y: -(ring.innerRadius + len.value)
                width: 3
                height: len.value
                radius: 1.5
                color: mark.on ? ring.litColor : ring.unlitColor
            }
        }
    }
}
