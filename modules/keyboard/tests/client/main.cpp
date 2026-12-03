// SPDX-License-Identifier: GPL-3.0-or-later
// tessera-keyboard-client - a minimal Qt Quick Wayland client with one focused
// TextInput. It is the other half of the keyboard end-to-end test: tessera
// serves the on-screen keyboard to this client through text-input, the test
// driver (Keyboard.qml, TESSERA_KEYBOARD_SELFTYPE) presses keys, and the client
// prints every text change as "keyboard-client: text=<value>" on stdout. While the
// field is empty the client asks for the input panel every 500 ms, as a user would
// tap the field again.
//
// Presentation timing (modules/keyboard/tools/kb-timing.sh):
//   --focus-after MS    do not focus at start: focus the field MS ms after the window is
//                       active, as a tap would, and print "keyboard-client: focus at <epoch ms>"
//   --unfocus-after MS  drop the focus again MS ms later ("keyboard-client: unfocus at ...")
//   --cycles N          focus and unfocus N times (default 1), MS ms apart
//   --slow-resize MS    stall MS ms before drawing at a new size (a slow app re-layout)
//   --slow-text MS      stall MS ms on every text change (a slow app: re-layout, saving)
// Every configured size is printed as "keyboard-client: size WxH at <epoch ms>" and the
// first frame drawn at that size as "keyboard-client: drawn WxH at <epoch ms>".
#include <QGuiApplication>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QByteArray>
#include <QStringList>
#include <cstdio>

int main(int argc, char **argv)
{
    // Headless nested runs have no GL: draw with the software renderer into shm buffers.
    if (qEnvironmentVariableIsEmpty("QT_QUICK_BACKEND"))
        qputenv("QT_QUICK_BACKEND", "software");
    QGuiApplication app(argc, argv);
    QGuiApplication::setDesktopFileName(QStringLiteral("org.tessera.KeyboardClient"));

    int focusAfter = -1;
    int unfocusAfter = -1;
    int cycles = 1;
    int slowResize = 0;
    int slowText = 0;
    const QStringList args = app.arguments();
    for (int i = 1; i + 1 < args.size(); ++i) {
        if (args.at(i) == QLatin1String("--focus-after"))
            focusAfter = args.at(i + 1).toInt();
        else if (args.at(i) == QLatin1String("--unfocus-after"))
            unfocusAfter = args.at(i + 1).toInt();
        else if (args.at(i) == QLatin1String("--cycles"))
            cycles = args.at(i + 1).toInt();
        else if (args.at(i) == QLatin1String("--slow-resize"))
            slowResize = args.at(i + 1).toInt();
        else if (args.at(i) == QLatin1String("--slow-text"))
            slowText = args.at(i + 1).toInt();
    }

    QQmlEngine engine;
    QQmlComponent component(&engine);
    component.setData(R"(
        import QtQuick
        Window {
            id: win
            width: 360; height: 640
            visible: true
            title: "Keyboard client"
            color: "#f2f2f7"
            property int focusAfter: -1
            property int unfocusAfter: -1
            property int cycles: 1
            property int slowResize: 0
            property int slowText: 0
            readonly property bool deferred: focusAfter >= 0
            property string _pending: ""
            onWidthChanged: _sized()
            onHeightChanged: _sized()
            function _sized() {
                console.info("keyboard-client: size " + width + "x" + height + " at " + Date.now())
                _pending = width + "x" + height
                for (const end = Date.now() + slowResize; Date.now() < end;) {}
            }
            onFrameSwapped: {
                if (_pending !== "") {
                    console.info("keyboard-client: drawn " + _pending + " at " + Date.now())
                    _pending = ""
                }
            }
            Rectangle {
                x: 16; y: 40; width: parent.width - 32; height: 44
                radius: 10; color: "white"
                TextInput {
                    id: field
                    objectName: "field"
                    anchors.fill: parent; anchors.margins: 10
                    font.pixelSize: 18
                    focus: !win.deferred
                    onTextChanged: {
                        console.info("keyboard-client: text=" + text)
                        for (const end = Date.now() + win.slowText; Date.now() < end;) {}
                    }
                    Component.onCompleted: if (!win.deferred) forceActiveFocus()
                }
            }
            // A bottom bar (like an app's tab bar) so the edge below the app is easy to judge.
            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width; height: 49
                color: "#fbfbfd"
                Rectangle { width: parent.width; height: 1; color: "#d1d1d6" }
            }
            // Like a user tapping the field until the keyboard comes up: the field asks for
            // the input panel before the window has the compositor's focus, and Qt's
            // compositor drops text-input requests from a client without text-input focus.
            Timer {
                interval: 500
                repeat: true
                running: win.active && field.text === "" && !win.deferred
                onTriggered: Qt.inputMethod.show()
            }
            Timer {
                id: focusTimer
                interval: Math.max(0, win.focusAfter)
                running: win.deferred && win.active
                onTriggered: {
                    console.info("keyboard-client: focus at " + Date.now())
                    field.forceActiveFocus()
                    Qt.inputMethod.show()
                    if (win.unfocusAfter >= 0)
                        unfocusTimer.start()
                }
            }
            Timer {
                id: unfocusTimer
                interval: Math.max(0, win.unfocusAfter)
                onTriggered: {
                    console.info("keyboard-client: unfocus at " + Date.now())
                    field.focus = false
                    Qt.inputMethod.hide()
                    if (--win.cycles > 0)
                        focusTimer.restart()
                }
            }
        }
    )", QUrl());
    if (component.isError()) {
        for (const auto &e : component.errors())
            fprintf(stderr, "%s\n", qPrintable(e.toString()));
        return 1;
    }
    QObject *root = component.createWithInitialProperties({
        {QStringLiteral("focusAfter"), focusAfter},
        {QStringLiteral("unfocusAfter"), unfocusAfter},
        {QStringLiteral("cycles"), cycles},
        {QStringLiteral("slowResize"), slowResize},
        {QStringLiteral("slowText"), slowText},
    });
    if (!root)
        return 1;
    return app.exec();
}
