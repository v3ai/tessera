// SPDX-License-Identifier: GPL-3.0-or-later
// tessera-keyboard-client - a minimal Qt Quick Wayland client with one focused
// TextInput. It is the other half of the keyboard end-to-end test: tessera
// serves the on-screen keyboard to this client through text-input, the test
// driver (Keyboard.qml, TESSERA_KEYBOARD_SELFTYPE) presses keys, and the client
// prints every text change as "keyboard-client: text=<value>" on stdout. While the
// field is empty the client asks for the input panel every 500 ms, as a user would
// tap the field again.
#include <QGuiApplication>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QByteArray>
#include <cstdio>

int main(int argc, char **argv)
{
    // Headless nested runs have no GL: draw with the software renderer into shm buffers.
    if (qEnvironmentVariableIsEmpty("QT_QUICK_BACKEND"))
        qputenv("QT_QUICK_BACKEND", "software");
    QGuiApplication app(argc, argv);
    QGuiApplication::setDesktopFileName(QStringLiteral("org.tessera.KeyboardClient"));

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
            Rectangle {
                x: 16; y: 40; width: parent.width - 32; height: 44
                radius: 10; color: "white"
                TextInput {
                    id: field
                    objectName: "field"
                    anchors.fill: parent; anchors.margins: 10
                    font.pixelSize: 18
                    focus: true
                    onTextChanged: console.info("keyboard-client: text=" + text)
                    Component.onCompleted: forceActiveFocus()
                }
            }
            // Like a user tapping the field until the keyboard comes up: the field asks for
            // the input panel before the window has the compositor's focus, and Qt's
            // compositor drops text-input requests from a client without text-input focus.
            Timer {
                interval: 500
                repeat: true
                running: win.active && field.text === ""
                onTriggered: Qt.inputMethod.show()
            }
        }
    )", QUrl());
    if (component.isError()) {
        for (const auto &e : component.errors())
            fprintf(stderr, "%s\n", qPrintable(e.toString()));
        return 1;
    }
    QObject *root = component.create();
    if (!root)
        return 1;
    return app.exec();
}
