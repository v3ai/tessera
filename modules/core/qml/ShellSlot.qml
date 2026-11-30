// ShellSlot — one layer of the shell composition (see shell/Main.qml). OWNED BY CORE.
//
//   ShellSlot { name: "controlcenter"; z: 70; sourceComponent: Component { ControlCenter {} } }
//
// Every slot fills the screen, can be disabled with TESSERA_DISABLE_SLOTS=a,b
// (or Session.disabledSlots) to isolate a module, and registers its item in
// the Registry as "slot.<name>" so tools and other modules can find it.
import QtQuick

Loader {
    id: slot
    required property string name
    anchors.fill: parent
    active: Session.disabledSlots.indexOf(name) < 0
    asynchronous: false
    objectName: "slot." + name

    onLoaded: Registry.registerObject("slot." + name, item)
    onStatusChanged: if (status === Loader.Error) console.error("ShellSlot", name, "failed to load")
}
