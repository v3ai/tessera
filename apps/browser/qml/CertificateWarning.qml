// CertificateWarning - the interstitial shown in a tab instead of a page whose certificate the
// engine rejected. The engine hands over `error`:
//   { host, url, description, overridable, accept(), reject() }
// "Go Back" rejects (and leaves the page); "Show Details" reveals the reason and, when the error
// may be overridden, a "Visit this website" link that accepts the certificate once.
import QtQuick
import Tessera.Kit

Rectangle {
    id: root

    property var error: null
    property real bottomInset: 0
    readonly property bool shown: error !== null
    property bool detailsOpen: false

    signal goBackRequested()

    // Local tokens (spec 5.10; sizes est.).
    readonly property real glyphSize: 48
    readonly property real columnWidth: Math.min(width - 2 * KitTheme.margin, 420)

    visible: shown
    color: KitTheme.groupedBackground
    onErrorChanged: detailsOpen = false

    function goBack() {
        const e = error
        error = null
        if (e)
            e.reject()
        goBackRequested()
    }
    function visit() {
        const e = error
        error = null
        if (e)
            e.accept()
    }

    MouseArea { anchors.fill: parent }       // nothing behind it is reachable

    Flickable {
        anchors.fill: parent
        anchors.bottomMargin: root.bottomInset
        contentWidth: width
        contentHeight: Math.max(height, col.height + 2 * KitTheme.spacing.xxl)
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: col
            width: root.columnWidth
            x: (parent.width - width) / 2
            y: Math.max(KitTheme.spacing.xxl, (root.height - root.bottomInset - height) / 2 - KitTheme.spacing.xl)
            spacing: KitTheme.spacing.m

            KitIcon {
                anchors.horizontalCenter: parent.horizontalCenter
                name: "dialog-warning"
                size: root.glyphSize
                color: KitTheme.red
            }
            KitText {
                objectName: "certTitle"
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                elide: Text.ElideNone
                text: "This connection is not private"
                font: KitTheme.title2
            }
            KitText {
                objectName: "certMessage"
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                elide: Text.ElideNone
                maximumLineCount: 6
                text: root.error ? root.error.host + " may be pretending to be the site you want, to steal passwords or other information. The browser stopped loading it."
                                 : ""
                font: KitTheme.subheadline
                color: KitTheme.secondaryLabel
            }
            Item { width: 1; height: KitTheme.spacing.s }
            KitButton {
                objectName: "certGoBack"
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Go Back"
                style: "filled"
                onClicked: root.goBack()
            }
            KitButton {
                objectName: "certDetails"
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.detailsOpen ? "Hide Details" : "Show Details"
                style: "plain"
                onClicked: root.detailsOpen = !root.detailsOpen
            }
            Column {
                width: parent.width
                spacing: KitTheme.spacing.s
                visible: root.detailsOpen
                KitText {
                    objectName: "certDescription"
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    elide: Text.ElideNone
                    maximumLineCount: 8
                    text: root.error ? (root.error.description || "The certificate is not trusted.") : ""
                    font: KitTheme.footnote
                    color: KitTheme.secondaryLabel
                }
                KitButton {
                    objectName: "certVisit"
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: root.error ? root.error.overridable : false
                    text: "Visit this website"
                    style: "plain"
                    onClicked: root.visit()
                }
            }
        }
    }
}
