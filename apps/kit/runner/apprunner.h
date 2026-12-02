// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QString>

namespace tessera {

struct AppInfo {
    QString desktopId; // Wayland app_id, e.g. "org.tessera.Notes" (== .desktop file name)
    QString title;     // human readable name
    QString module;    // QML module URI holding Main.qml, e.g. "TesseraApp.Notes"
    QString type = QStringLiteral("Main");
};

// Starts a Kit app: QGuiApplication + QQmlApplicationEngine loading
// <module>/Main. Also implements the headless screenshot mode:
//
//   TESSERA_APP_SHOT=out.png            render, grab, write PNG, exit
//   TESSERA_APP_SHOT_SCRIPT='[...]'     JSON steps (or @file.json) run before the final grab
//   TESSERA_APP_SHOT_SIZE=393x807       window size in points (default: app area)
//   TESSERA_APP_SHOT_SCALE=2            device pixel ratio of the PNG (default 2)
//   TESSERA_APP_SHOT_DELAY=700          ms to let the UI settle first
//   TESSERA_KIT_DARK=1                  dark appearance
//
// Script steps: {"wait":ms} {"tap":[x,y]} {"longpress":[x,y],"ms":700}
// {"drag":{"from":[x,y],"to":[x,y],"ms":300,"release":true}} {"release":[x,y]}
// {"scroll":{"at":[x,y],"dy":-300}} {"type":"text"} {"key":"Return"}
// {"set":{"objectName":"n","property":"p","value":v}} {"call":{"objectName":"n","method":"m","args":[a,b]}} (QML function, <= 2 args)
// {"expect":{"objectName":"n","property":"p","value":v}} (exit status 6 on mismatch;
// "min"/"max" for numbers, "contains" for strings) {"shot":"name.png"}
// {"flick":{"objectName":"n","vx":0,"vy":-4000}} (Flickable.flick)
// {"perf":"begin"} ... {"perf":"end","label":"x"} (frame statistics, TESSERA_APP_PERF=1).
//
// TESSERA_APP_PERF=1 (also outside the screenshot mode, e.g. on the phone): prints
// "tessera-perf: {json}" lines to stderr: startup (exec -> main, main -> QML loaded, main ->
// first frame swapped, RSS) and the frame statistics of perf sections. Forces the basic render
// loop. TESSERA_APP_PERF_EXIT=1 exits right after the first frame (startup timing loops).
// apps/tools/app-perf.sh wraps it.
int runApp(int argc, char **argv, const AppInfo &info);

} // namespace tessera
