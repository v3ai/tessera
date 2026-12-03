import QtQuick
import Tessera.Kit
import "Glyphs.js" as Glyphs

// Settings > Android Apps. Out of the box Android is ready (its system, without Google, comes with the
// phone) and on: the page says so and offers turning Android apps off, stopping Android now, adding
// Google Play (a download), setting the system up again, and removing apps. Without the bundled system
// it offers the setup with a download as before. Everything goes through AndroidService
// (org.tessera.Android1 in the shell; a mock in TESSERA_MOCK=1). Without the service the page says so.
Page {
    id: page
    objectName: "androidPage"
    title: "Android Apps"

    readonly property string st: AndroidService.state
    readonly property bool running: st === "running" || st === "starting"
    property string chosen: "vanilla"            // variant picked in the setup sheet
    property var removing: ({})                 // the app the remove sheet is about

    function variantName(v) {
        return v === "gapps" ? "With Google Play" : (v === "vanilla" ? "Without Google" : "")
    }
    function stateText(s) {
        if (!AndroidService.enabled)
            return "Off"
        switch (s) {
        case "running": return "Running"
        case "starting": return "Starting…"
        case "stopped": return "Ready"
        case "error": return "Not Working"
        default: return ""
        }
    }
    // The setup sheet, with `variant` picked ("" = without Google).
    function beginSetup(variant) {
        page.chosen = variant === "gapps" ? "gapps" : "vanilla"
        setupSheet.present("large")
    }
    function confirmRemove(app) {
        page.removing = app
        removeSheet.title = "Remove “" + app.label + "”?"
        removeSheet.present()
    }

    Connections {
        target: AndroidService
        function onFinished(op, ok, message) {
            if (ok) {
                if (op === "remove" || op === "setup")
                    KitHaptics.notification(KitHaptics.Success)
                return
            }
            KitHaptics.notification(KitHaptics.Error)
            failure.title = op === "setup" ? "Couldn’t Set Up Android Apps"
                          : op === "enable" ? "Couldn’t Change Android Apps"
                          : op === "remove" ? "Couldn’t Remove the App"
                          : op === "start" ? "Couldn’t Start Android" : "Something Went Wrong"
            failure.message = message
            failure.present()
        }
    }

    InsetGroupedList {
        id: list
        anchors.fill: parent

        // ------------------------------------------------ header: what this is
        Item {
            objectName: "androidIntro"
            width: parent.width
            height: introCol.implicitHeight + KitTheme.spacing.xl
            Column {
                id: introCol
                x: KitTheme.margin * 2
                width: parent.width - 4 * KitTheme.margin
                spacing: KitTheme.spacing.m
                topPadding: KitTheme.spacing.s
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 64
                    height: 64
                    radius: 15
                    color: KitTheme.green
                    KitIcon { anchors.centerIn: parent; path: Glyphs.path("package"); size: 38; strokeWidth: 2; color: "#FFFFFF" }
                }
                KitText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    font: KitTheme.subheadline
                    color: KitTheme.secondaryLabel
                    text: "Run apps made for Android next to your other apps. They run in a separate Android system with its own storage."
                }
            }
        }

        // ------------------------------------------------ no service
        EmptyState {
            objectName: "androidUnavailable"
            visible: !AndroidService.available
            width: parent.width
            height: visible ? 220 : 0
            iconName: "info"
            title: "Android apps unavailable"
            message: "Android support is not installed on this phone, or its service is not running."
        }

        // ------------------------------------------------ unsupported hardware / kernel
        ListSection {
            visible: AndroidService.available && page.st === "unsupported"
            ListRow {
                objectName: "androidUnsupported"
                title: "Not Supported on This Phone"
                selectable: false
            }
        }
        Hint {
            visible: AndroidService.available && page.st === "unsupported"
            mode: "footer"
            text: AndroidService.available && page.st === "unsupported" ? "The system kernel lacks what the Android container needs (binder)." : ""
        }

        // ------------------------------------------------ not set up yet
        ListSection {
            visible: AndroidService.available && page.st === "not-installed"
            ButtonRow {
                objectName: "androidSetup"
                text: "Set Up Android Apps"
                enabled: AndroidService.busy === ""
                onClicked: page.beginSetup()
            }
        }
        Hint {
            visible: AndroidService.available && page.st === "not-installed"
            mode: "footer"
            text: !(AndroidService.available && page.st === "not-installed") ? ""
                  : AndroidService.bundled ? "The Android system is part of this phone’s software. Setting it up takes a moment and needs no download."
                  : "Setup downloads the Android system (several hundred megabytes). Connect to Wi-Fi first."
        }

        // ------------------------------------------------ setup failed: why, and again
        ListSection {
            visible: AndroidService.available && AndroidService.setupFailed
            ListRow {
                objectName: "androidSetupFailed"
                title: "Setup Didn’t Finish"
                subtitle: AndroidService.lastError
                selectable: false
            }
            ButtonRow {
                objectName: "androidSetupRetry"
                text: "Try Again"
                enabled: AndroidService.busy === ""
                onClicked: page.beginSetup()
            }
        }
        Hint {
            visible: AndroidService.available && AndroidService.setupFailed
            mode: "footer"
            text: AndroidService.available && AndroidService.setupFailed
                  ? "What was already downloaded is kept; trying again continues from there." : ""
        }

        // ------------------------------------------------ installing
        ListSection {
            visible: page.st === "installing"
            Item {
                objectName: "androidInstalling"
                width: parent.width
                height: 76
                ProgressBar {
                    objectName: "androidProgress"
                    x: KitTheme.margin
                    width: parent.width - 2 * KitTheme.margin
                    anchors.verticalCenter: parent.verticalCenter
                    progress: AndroidService.progress / 100
                    label: AndroidService.progressMessage !== "" ? AndroidService.progressMessage : "Preparing…"
                    valueText: AndroidService.progress + "%"
                }
            }
        }
        Hint {
            visible: page.st === "installing"
            mode: "footer"
            text: page.st === "installing" ? "You can leave this screen; setup continues in the background." : ""
        }

        // ------------------------------------------------ installed: on/off and the system
        ListSection {
            visible: AndroidService.installed
            ListRow {
                objectName: "androidEnabled"
                title: "Android Apps"
                subtitle: page.stateText(page.st)
                showSwitch: true
                checked: AndroidService.enabled
                enabled: AndroidService.busy === ""
                onToggled: (on) => { KitHaptics.selection(); AndroidService.setEnabled(on) }
            }
            ListRow {
                objectName: "androidVariant"
                title: "System"
                value: page.variantName(AndroidService.variant)
                selectable: false
            }
            ButtonRow {
                objectName: "androidStop"
                visible: page.running
                text: "Stop Android Now"
                enabled: AndroidService.busy === ""
                onClicked: { KitHaptics.selection(); AndroidService.stop() }
            }
        }
        Hint {
            objectName: "androidStateHint"
            visible: AndroidService.installed
            mode: "footer"
            text: !AndroidService.installed ? ""
                  : !AndroidService.enabled ? "Android apps are off: Android does not run and its apps do not open. The apps and their data are kept."
                  : page.st === "error" ? "Android stopped working. Open an Android app to try again, or set the system up again below."
                  : "Android starts when you open one of its apps and stops by itself a few minutes after the last one is closed. In between it uses no memory."
        }

        // ------------------------------------------------ the system: Google Play, set up again
        ListSection {
            visible: AndroidService.installed
            ButtonRow {
                objectName: "androidChange"
                text: AndroidService.variant === "gapps" ? "Change Android System…" : "Add Google Play…"
                enabled: AndroidService.busy === "" && !page.running && AndroidService.enabled
                onClicked: page.beginSetup(AndroidService.variant === "gapps" ? "vanilla" : "gapps")
            }
            ButtonRow {
                objectName: "androidReset"
                text: "Set Up Android Again…"
                enabled: AndroidService.busy === "" && !page.running && AndroidService.enabled
                onClicked: resetSheet.present()
            }
        }
        Hint {
            objectName: "androidSystemHint"
            visible: AndroidService.installed
            mode: "footer"
            text: !AndroidService.installed ? ""
                  : page.running ? "Stop Android to change its system."
                  : AndroidService.variant === "gapps" ? "Google Play was downloaded to this phone. The system without Google "
                    + (AndroidService.bundled ? "is still here; going back to it needs no download." : "can be downloaded instead.")
                  : AndroidService.bundled ? "The Android system without Google is part of this phone’s software and is updated with it. Google Play is an extra download of about 1 GB."
                  : "Google Play is a separate download of about 1 GB."
        }

        Hint { visible: AndroidService.installed; mode: "header"; text: "Installed Apps" }
        ListSection {
            objectName: "androidApps"
            visible: AndroidService.installed
            Repeater {
                model: AndroidService.installed ? AndroidService.apps : []
                delegate: ListRow {
                    required property var modelData
                    objectName: "androidApp-" + modelData.package
                    title: modelData.label
                    subtitle: modelData.package
                    chevron: false
                    onClicked: page.confirmRemove(modelData)
                    KitText {
                        objectName: "removeLabel"
                        text: AndroidService.busy === "remove" && page.removing.package === modelData.package ? "Removing…" : "Remove"
                        color: KitTheme.red
                        font: KitTheme.body
                    }
                }
            }
            ListRow {
                objectName: "androidNoApps"
                visible: AndroidService.apps.length === 0
                title: "No Android Apps"
                selectable: false
            }
        }
        Hint {
            visible: AndroidService.installed
            mode: "footer"
            text: !AndroidService.installed ? ""
                  : AndroidService.variant === "gapps" ? "Install apps from the Play Store. They show up in the App Library like any other app."
                  : "F-Droid, a store of free and open-source apps, is installed for you. Apps from it or from APK files show up in the App Library like any other app."
        }
    }

    // ---------------------------------------------------------------- setup: choose the variant
    Sheet {
        id: setupSheet
        objectName: "androidSetupSheet"
        anchors.fill: parent
        title: "Set Up Android Apps"
        detents: ["large"]
        leading: NavButton { objectName: "androidSetupCancel"; text: "Cancel"; onClicked: setupSheet.dismiss() }
        trailing: NavButton {
            objectName: "androidSetupStart"
            text: "Set Up"
            bold: true
            enabled: AndroidService.busy === ""
            onClicked: { AndroidService.setup(page.chosen); setupSheet.dismiss() }
        }
        InsetGroupedList {
            anchors.fill: parent
            Hint { text: "Choose the Android system to use. You can switch again later; your Android apps are kept." }
            ListSection {
                ListRow {
                    objectName: "variant-vanilla"
                    title: "Without Google"
                    subtitle: AndroidService.bundled ? "Open-source Android, already on this phone: no download. Get apps from F-Droid or APK files."
                                                     : "Open-source Android. Get apps from F-Droid or APK files."
                    checkmark: page.chosen === "vanilla"
                    onClicked: { page.chosen = "vanilla"; KitHaptics.selection() }
                }
                ListRow {
                    objectName: "variant-gapps"
                    title: "With Google Play"
                    subtitle: "Adds Google Play services and the Play Store. A download of about 1 GB; needs a Google account."
                    checkmark: page.chosen === "gapps"
                    onClicked: { page.chosen = "gapps"; KitHaptics.selection() }
                }
            }
            Hint {
                objectName: "variantWarning"
                mode: "footer"
                text: "Some apps check that they run on a certified phone. Banking and payment apps, and streaming apps that protect their videos (DRM), may refuse to start or to play here, with either choice. Google Play does not make this phone certified."
            }
        }
    }

    ActionSheet {
        id: resetSheet
        objectName: "androidResetSheet"
        anchors.fill: parent
        title: "Set Up Android Again?"
        message: AndroidService.bundled && AndroidService.variant !== "gapps"
                 ? "The Android system is set up again from this phone’s software. Nothing is downloaded; your Android apps and their data are kept."
                 : "The Android system is downloaded and set up again. Your Android apps and their data are kept."
        actions: [{ text: "Set Up Again" }]
        onTriggered: (i) => { if (i === 0) AndroidService.setup(AndroidService.variant === "gapps" ? "gapps" : "vanilla") }
    }

    ActionSheet {
        id: removeSheet
        objectName: "androidRemoveSheet"
        anchors.fill: parent
        message: "The app and its data are deleted from the Android system."
        actions: [{ text: "Remove App", destructive: true }]
        onTriggered: (i) => { if (i === 0) AndroidService.removeApp(page.removing.package) }
    }

    Alert {
        id: failure
        objectName: "androidFailure"
        anchors.fill: parent
        actions: [{ text: "OK", bold: true }]
    }
}
