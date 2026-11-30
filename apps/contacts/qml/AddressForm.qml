import QtQuick
import Tessera.Kit
import "Util.js" as Util

// One postal address in the edit form: type button + remove, then five lines.
Item {
    id: root
    property string type: "home"
    property string street
    property string city
    property string region
    property string postcode
    property string country
    property bool isLast: false
    property bool isFirst: false
    property real cornerRadius: 0
    signal changed(string key, string value)
    signal typeClicked()
    signal removeClicked()

    width: parent ? parent.width : 320
    height: col.height

    Column {
        id: col
        width: parent.width
        FormField {
            objectName: "addrStreet"
            removable: true
            typeText: Util.typeLabel(root.type)
            placeholder: "Street"
            text: root.street
            onEdited: (t) => root.changed("street", t)
            onRemoveClicked: root.removeClicked()
            onTypeClicked: root.typeClicked()
        }
        FormField {
            placeholder: "City"
            text: root.city
            onEdited: (t) => root.changed("city", t)
        }
        FormField {
            placeholder: "State / region"
            text: root.region
            onEdited: (t) => root.changed("region", t)
        }
        FormField {
            placeholder: "Postcode"
            text: root.postcode
            onEdited: (t) => root.changed("postcode", t)
        }
        FormField {
            placeholder: "Country"
            text: root.country
            showSeparator: !root.isLast
            onEdited: (t) => root.changed("country", t)
        }
    }
}
